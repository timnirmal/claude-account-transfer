@echo off
rem Fully stops every Claude Desktop window: the normal one and any second windows.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\stop_claude.ps1" -Target all
echo.
pause
