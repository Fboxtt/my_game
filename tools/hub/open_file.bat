@echo off
REM Open a file with the best available viewer.
REM .md and .html have no file association on this machine, so double-click
REM would pop up "choose an app". This picks one automatically.
REM
REM Usage: open_file.bat <path>
REM   .md   -> VS Code if installed, else Notepad
REM   .html -> default browser
REM   other -> shell default
if "%~1"=="" (
  echo Usage: open_file.bat ^<path^>
  pause
  exit /b 1
)

set "TARGET=%~1"
set "EXT=%~x1"

if /i "%EXT%"==".html" (
  start "" "%TARGET%"
  exit /b 0
)

if /i "%EXT%"==".md" (
  where code >nul 2>&1
  if %errorlevel%==0 (
    code "%TARGET%"
  ) else (
    start "" notepad "%TARGET%"
  )
  exit /b 0
)

start "" "%TARGET%"
