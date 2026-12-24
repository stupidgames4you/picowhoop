@echo off
setlocal
title PicoWhoop - Windows preview
cd /d "%~dp0"

echo.
echo   PicoWhoop is starting in Chrome...
echo   The first launch can take a few minutes while Flutter compiles.
echo   Web preview runs in release mode (no Chrome debugger) for stability.
echo   Keep this window open while using the app.
echo   After you change Dart code, run this again (or STOP_EDGE.bat first).
echo   Edits in this folder are copied to a temp build - not live until rebuild.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run-web-preview.ps1"
set "EDGE_EXIT=%ERRORLEVEL%"

echo.
if not "%EDGE_EXIT%"=="0" (
  echo Edge stopped with error code %EDGE_EXIT%.
  echo Copy the text above and send it to Codex so I can fix it.
) else (
  echo PicoWhoop is open in Chrome. You can close this window.
)
echo.
pause
exit /b %EDGE_EXIT%
