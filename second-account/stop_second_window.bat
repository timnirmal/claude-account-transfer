@echo off
rem Fully stops the second Claude Desktop window (profile account2, or the name you pass).
rem Closing it with the X leaves it running in the tray; this stops it for real. The normal window is not touched.
set "NAME=%~1"
if "%NAME%"=="" set "NAME=account2"
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%CD%\scripts\stop_claude.ps1" -Target "%NAME%"
echo.
pause
