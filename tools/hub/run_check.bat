@echo off
REM Run full check (guard + core + modules + integration + smoke).
REM Usage: double click, or run from cmd.
cd /d H:\game_self\integration
bash tools/check.sh
echo.
pause
