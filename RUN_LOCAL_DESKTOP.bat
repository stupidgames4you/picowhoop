@echo off
setlocal
title PicoWhoop - local desktop app
cd /d "%~dp0"

echo.
echo Starting PicoWhoop as a native Windows app.
echo Its SQLite ledger lives in Windows application data, not in Chrome.
echo Keep this window open while using the app.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0flutter-local.ps1" run -d windows
set "PICO_EXIT=%ERRORLEVEL%"

echo.
if not "%PICO_EXIT%"=="0" (
  echo PicoWhoop stopped with error code %PICO_EXIT%.
) else (
  echo PicoWhoop closed.
)
pause
exit /b %PICO_EXIT%
