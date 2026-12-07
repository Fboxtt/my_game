@echo off
setlocal enabledelayedexpansion
title Yongye Asset Hub
cd /d "H:\game_self\integration"

REM find a free port (delayed expansion so the loop sees updates)
set PORT=8765
:TRY
netstat -ano | findstr /C:"127.0.0.1:!PORT!" | findstr LISTENING >nul
if not errorlevel 1 (
  set /a PORT+=1
  if !PORT! GTR 8790 (
    echo no free port
    pause
    exit /b 1
  )
  goto TRY
)

echo collecting repo data...
python tools\hub_build.py
if errorlevel 1 (
  echo collect failed
  pause
  exit /b 1
)

echo.
echo hub running at http://127.0.0.1:!PORT!
start "" "http://127.0.0.1:!PORT!"
python tools\hub_server.py --port !PORT!
pause
