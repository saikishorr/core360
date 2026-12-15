"""Local-only APK build UI. Python standard library; no installed packages needed."""
from __future__ import annotations

import argparse
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import secrets
import shutil
import subprocess
import threading
from urllib.parse import unquote, urlsplit
import webbrowser

ROOT = Path(__file__).resolve().parents[2]
ASSETS = Path(__file__).parent


class BuildManager:
    def __init__(self, root=ROOT):
        self.root = root
        self.lock = threading.Lock()
        self.status = 'idle'
        self.step = 'Ready to build'
        self.lines = deque(maxlen=1500)
        self.artifacts = []
        self.checksums = None
        self.process = None
        self.worker = None

    def snapshot(self):
        with self.lock:
            return dict(status=self.status, step=self.step, log='\n'.join(self.lines),
                        artifacts=list(self.artifacts), checksums=self.checksums)

    def start(self, flavor, package):
        if flavor not in ('full', 'lite', 'both') or package not in ('universal', 'all'):
            raise ValueError('Choose a supported flavor and package.')
        with self.lock:
            if self.status == 'running':
                return False
            self.status, self.step = 'running', 'Starting build...'
            self.lines.clear()
            self.artifacts, self.checksums = [], None
            self.worker = threading.Thread(target=self._run, args=(flavor, package), daemon=True)
            self.worker.start()
        return True

    def _run(self, flavor, package):
        try:
            # Fixed script and allowlisted parameters; browser input is never shell code.
            command = ['powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
                       str(self.root / 'scripts/build-apks.ps1'), '-Flavor', flavor, '-Package', package]
            process = subprocess.Popen(command, cwd=self.root, stdout=subprocess.PIPE,
                                       stderr=subprocess.STDOUT, text=True, encoding='utf-8',
                                       errors='replace', creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
            with self.lock:
                self.process = process
            for line in process.stdout:
                line = line.rstrip()
                with self.lock:
                    self.lines.append(line)
                    if line.startswith('BUILD_STEP: '):
                        self.step = line.removeprefix('BUILD_STEP: ')
            code = process.wait()
            if code != 0:
                raise RuntimeError(f'Build exited with code {code}. Expand the build log for details, then retry.')
            result = json.loads((self.root / 'mobile/build/apk-builder-result.json').read_text(encoding='utf-8-sig'))
            # Only publish files from this successful run, never stale APKs from dist.
            artifacts = result['artifacts']
            if not isinstance(artifacts, list) or not artifacts:
                raise ValueError('The build did not report any APK files.')
            for artifact in artifacts:
                self._file(artifact['name'])
            self._file(result['checksums'])
            with self.lock:
                self.artifacts, self.checksums = artifacts, result['checksums']
                self.status, self.step = 'succeeded', 'Your APKs are ready'
        except Exception as error:
            with self.lock:
                self.status, self.step = 'failed', str(error)
                self.lines.append(str(error))
        finally:
            with self.lock:
                self.process = None

    def _file(self, name):
        base = (self.root / 'dist').resolve()
        path = (base / name).resolve()
        if path.parent != base or path.name != name or not path.is_file():
            raise ValueError('Build output is missing or invalid.')
        return path

    def download(self, name):
        with self.lock:
            allowed = {a['name'] for a in self.artifacts}
            if self.checksums:
                allowed.add(self.checksums)
            if self.status != 'succeeded' or name not in allowed:
                return None
            return self._file(name)


class BuildServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, address, manager):
        super().__init__(address, Handler)
        self.manager = manager
        self.token = secrets.token_urlsafe(32)
        self.authority = f'127.0.0.1:{self.server_port}'
        self.origin = f'http://{self.authority}'


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass  # Do not put browser session tokens or build output into access logs.

    def reply(self, code, body, content_type='application/json'):
        if not isinstance(body, bytes):
            body = json.dumps(body).encode()
        self.send_response(code)
        self.headers_for(content_type, len(body))
        self.end_headers()
        self.wfile.write(body)

    def headers_for(self, content_type, size):
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(size))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Referrer-Policy', 'no-referrer')
        self.send_header('Content-Security-Policy', "default-src 'self'; script-src 'self'; style-src 'self'; frame-ancestors 'none'; base-uri 'none'")

    def local_request(self):
        if self.headers.get('Host') != self.server.authority:
            self.reply(403, {'error': 'Open the local address printed in Command Prompt.'})
            return False
        origin = self.headers.get('Origin')
        if origin is not None and origin != self.server.origin:
            self.reply(403, {'error': 'Only the local build page can access this service.'})
            return False
        if self.headers.get('Sec-Fetch-Site') == 'cross-site':
            self.reply(403, {'error': 'Cross-site requests are not allowed.'})
            return False
        return True

    def do_GET(self):
        if not self.local_request():
            return
        path = urlsplit(self.path).path
        if path == '/':
            html = (ASSETS / 'index.html').read_text(encoding='utf-8').replace('__SESSION_TOKEN__', self.server.token)
            return self.reply(200, html.encode(), 'text/html; charset=utf-8')
        if path in ('/app.js', '/style.css'):
            content_type = 'text/javascript' if path.endswith('.js') else 'text/css'
            return self.reply(200, (ASSETS / path[1:]).read_bytes(), content_type + '; charset=utf-8')
        if path == '/api/status':
            return self.reply(200, self.server.manager.snapshot())
        if path.startswith('/download/'):
            try:
                file = self.server.manager.download(unquote(path[len('/download/'):]))
                if file:
                    with file.open('rb') as stream:
                        self.send_response(200)
                        self.headers_for('application/octet-stream', file.stat().st_size)
                        self.send_header('Content-Disposition', f'attachment; filename="{file.name}"')
                        self.end_headers()
                        shutil.copyfileobj(stream, self.wfile)
                    return
            except (ValueError, OSError):
                pass
        self.reply(404, {'error': 'Not found.'})

    def do_POST(self):
        if not self.local_request():
            return
        if self.path != '/api/build':
            return self.reply(404, {'error': 'Not found.'})
        if not secrets.compare_digest(self.headers.get('X-Build-Token', ''), self.server.token):
            return self.reply(403, {'error': 'Refresh the build page and try again.'})
        try:
            size = int(self.headers.get('Content-Length', '0'))
            if size < 1 or size > 1024:
                raise ValueError('Invalid request size.')
            payload = json.loads(self.rfile.read(size))
            if not isinstance(payload, dict) or set(payload) != {'flavor', 'package'}:
                raise ValueError('Invalid build options.')
            started = self.server.manager.start(payload['flavor'], payload['package'])
            self.reply(202 if started else 409, {'message': 'Build started.' if started else 'A build is already running.'})
        except (ValueError, TypeError):
            self.reply(400, {'error': 'Choose a supported flavor and package.'})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-browser', action='store_true')
    parser.add_argument('--port', type=int, default=0, help='Optional local port; default chooses a free port.')
    args = parser.parse_args()
    manager = BuildManager()
    with BuildServer(('127.0.0.1', args.port), manager) as server:
        print(f'Core360 APK Builder: {server.origin}', flush=True)
        print('Keep this Command Prompt open. Press Ctrl+C when builds are finished to close.', flush=True)
        if not args.no_browser:
            webbrowser.open(server.origin)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            # Let the fixed build finish instead of abandoning Gradle children.
            if manager.worker and manager.worker.is_alive():
                print('Waiting for the active build to finish before closing...', flush=True)
                manager.worker.join()


if __name__ == '__main__':
    main()
