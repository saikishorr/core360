@echo off
setlocal
where py >nul 2>nul
if not errorlevel 1 (
  py -3 "%~dp0scripts\apk_builder\server.py" %*
  exit /b
)
where python >nul 2>nul
if errorlevel 1 (
  echo Python 3 is required. Install Python and reopen Command Prompt.
  exit /b 1
)
python "%~dp0scripts\apk_builder\server.py" %*
exit /b %errorlevel%
