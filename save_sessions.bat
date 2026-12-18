@echo off
rem Saves the chat list of the normal Claude Desktop window. For a second window: save_sessions.bat account2
cd /d "%~dp0"
set "EXTRA="
if not "%~1"=="" set "EXTRA=-Profile %~1"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\save_sessions.ps1" %EXTRA%
echo.
pause
