import http.client
import io
import json
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch

from server import BuildManager, BuildServer


class BuilderTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        (self.root / 'dist').mkdir()
        (self.root / 'mobile/build').mkdir(parents=True)
        self.manager = BuildManager(self.root)
        self.server = BuildServer(('127.0.0.1', 0), self.manager)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.temp.cleanup()

    def request(self, method, path, body=None, headers=None):
        connection = http.client.HTTPConnection('127.0.0.1', self.server.server_port, timeout=5)
        connection.request(method, path, body=body, headers=headers or {})
        response = connection.getresponse()
        result = response.status, dict(response.getheaders()), response.read()
        connection.close()
        return result

    def post(self, payload, **headers):
        return self.request('POST', '/api/build', json.dumps(payload), {
            'X-Build-Token': self.server.token,
            'Origin': self.server.origin,
            **headers,
        })

    def test_page_and_assets_are_served_without_exposing_workspace(self):
        code, headers, body = self.request('GET', '/')
        self.assertEqual(code, 200)
        self.assertIn(b'Build APKs', self.request('GET', '/app.js')[2])
        self.assertIn(self.server.token.encode(), body)
        self.assertIn("frame-ancestors 'none'", headers['Content-Security-Policy'])
        self.assertEqual(self.request('GET', '/../../AGENTS.md')[0], 404)

    def test_foreign_hosts_origins_and_missing_tokens_cannot_build(self):
        data = {'flavor': 'full', 'package': 'universal'}
        self.assertEqual(self.post(data, Host='attacker.example')[0], 403)
        self.assertEqual(self.post(data, Origin='https://attacker.example')[0], 403)
        self.assertEqual(self.post(data, **{'X-Build-Token': ''})[0], 403)
        self.assertEqual(self.post(data, **{'Sec-Fetch-Site': 'cross-site'})[0], 403)
        self.assertEqual(self.manager.status, 'idle')

    def test_only_supported_options_are_accepted(self):
        for payload in ({'flavor': 'full & whoami', 'package': 'all'}, {}, [],
                        {'flavor': 'full', 'package': 'all', 'command': 'whoami'}):
            self.assertEqual(self.post(payload)[0], 400)
        self.assertEqual(self.manager.status, 'idle')

    def test_duplicate_click_does_not_start_second_build(self):
        with patch.object(threading.Thread, 'start'):
            self.assertTrue(self.manager.start('full', 'universal'))
            self.assertFalse(self.manager.start('lite', 'all'))
        self.assertEqual(self.post({'flavor': 'full', 'package': 'universal'})[0], 409)

    def result(self):
        (self.root / 'dist/app.apk').write_bytes(b'example-apk')
        (self.root / 'dist/checksums.txt').write_text('example')
        (self.root / 'mobile/build/apk-builder-result.json').write_text(json.dumps({
            'artifacts': [{'name': 'app.apk', 'bytes': 11, 'sha256': 'synthetic'}],
            'checksums': 'checksums.txt',
        }))

    def test_success_publishes_only_result_files_and_uses_fixed_command(self):
        self.result()
        with patch('server.subprocess.Popen') as popen:
            popen.return_value.stdout = io.StringIO('BUILD_STEP: Compiling\nFinished\n')
            popen.return_value.wait.return_value = 0
            self.manager._run('full', 'universal')
            self.assertEqual(popen.call_args.args[0][-4:], ['-Flavor', 'full', '-Package', 'universal'])
            self.assertFalse(popen.call_args.kwargs.get('shell', False))
        self.assertEqual(self.manager.status, 'succeeded')
        self.assertEqual(self.request('GET', '/download/app.apk')[2], b'example-apk')
        self.assertEqual(self.request('GET', '/download/old.apk')[0], 404)
        self.assertEqual(self.request('GET', '/download/..%2FAGENTS.md')[0], 404)

    def test_failure_never_publishes_stale_result_and_can_retry(self):
        self.result()
        with patch('server.subprocess.Popen') as popen:
            popen.return_value.stdout = io.StringIO('Gradle failed\n')
            popen.return_value.wait.return_value = 1
            self.manager._run('full', 'universal')
        self.assertEqual(self.manager.status, 'failed')
        self.assertEqual(self.request('GET', '/download/app.apk')[0], 404)
        with patch.object(threading.Thread, 'start'):
            self.assertTrue(self.manager.start('full', 'universal'))

    def test_invalid_result_paths_are_rejected(self):
        with self.assertRaises(ValueError):
            self.manager._file('../outside.apk')

    def test_polling_is_read_only(self):
        code, _, body = self.request('GET', '/api/status')
        self.assertEqual(code, 200)
        self.assertEqual(json.loads(body)['status'], 'idle')
        self.assertIsNone(self.manager.worker)


if __name__ == '__main__':
    unittest.main()
