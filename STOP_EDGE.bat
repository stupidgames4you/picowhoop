@echo off
setlocal
title Stop PicoWhoop preview
echo Stopping Flutter on port 65429 (if running)...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$p=65429; Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }; Write-Host 'Done. Run RUN_EDGE.bat to deploy the latest source.'"
echo.
pause
