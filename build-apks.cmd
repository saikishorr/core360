@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\build-apks.ps1" %*
exit /b %errorlevel%
