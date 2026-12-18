@echo off
rem Fully stops the normal Claude Desktop window (also the copy left running in the tray).
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\stop_claude.ps1" -Target normal
echo.
pause
