# Build APKs from a local HTML page

From **Windows Command Prompt**:

```cmd
cd /d D:\Saikishor\App
apk-builder.cmd
```

Your browser opens the build page automatically. Choose **Full**, **Lite**, or both, then click **Build APKs**. The default is one Full universal APK. Select **Universal + ARM64 + ARM32** to create the three distributable packages per flavor.

The page shows the current build step, an expandable log, retry after failure, and download links with SHA-256 hashes after success. Files are also saved directly to `dist`. Same-version filenames are overwritten. Keep the Command Prompt window open while building. Refreshing or closing the browser does not cancel a build. After the build finishes, press **Ctrl+C** in Command Prompt to close the local server. Ctrl+C during a build waits for that build to finish; forcibly closing the console can interrupt it.

An HTML file cannot execute system commands by itself. Open this page through `apk-builder.cmd`, rather than double-clicking `index.html`. The launcher runs a Python standard-library server on `127.0.0.1` using an available port. It is not a hosted website and does not accept connections from your phone or other computers.

## Command Prompt only

To build directly without the page:

```cmd
build-apks.cmd -Flavor full -Package universal
build-apks.cmd -Flavor lite -Package universal
build-apks.cmd
```

With no options, `build-apks.cmd` produces all six Full/Lite universal/ARM64/ARM32 APKs, like the existing shell script. Neither Windows launcher requires Git Bash. The original `scripts/build-apks.sh` remains available.

## Requirements and behavior

- Python 3 (the launcher tries `py -3`, then `python`), Windows PowerShell, and the existing Flutter/Android setup described in `AGENTS.md`. No Python packages or JavaScript packages to install.
- Flutter: `D:\Saikishor\tools\flutter`; Java: Android Studio's `jbr`. The build script retains the IPv4 setting needed on this machine.
- Signing uses the existing Android configuration, including the debug-key fallback if no release keystore is configured. The builder never changes signing keys, application versions or project source.
- Build outputs are in `dist/Core360-<version>-<flavor>-<architecture>.apk`. A selection-specific checksum file avoids claiming older APKs were part of the latest build.
- Only fixed build options are accepted. The page cannot send arbitrary commands or access arbitrary workspace files. Loopback binding, Host/Origin checks and a per-session request token protect the build endpoint.
- Builds started through these Windows tools share an exclusive file lock. Avoid running the original shell script or a separate Flutter build at the same time.
- The page's log and downloads describe its current session. Restarting the server resets the page; existing files remain in `dist`.

## Tool verification

```cmd
python -B -m unittest discover -s scripts/apk_builder -p test_server.py -v
node --check scripts/apk_builder/app.js
```

Node is only used for developer syntax verification; it is not required to launch the page.

For a chosen port or to print the address without opening a browser:

```cmd
apk-builder.cmd --no-browser --port 8767
```
