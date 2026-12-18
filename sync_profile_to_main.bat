@echo off
rem Carries a second window's new chats and deletions over to the main Claude Desktop window.
rem Usage: sync_profile_to_main.bat [name] [-PreviewOnly] [-NoDelete]   (name defaults to account2)
rem Double-click it from Explorer (not from inside Claude): the main window has to be closed while it writes.
cd /d "%~dp0"
set "NAME=%~1"
if "%NAME%"=="" set "NAME=account2"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\sync_profile_to_main.ps1" -From "%NAME%" %2 %3
echo.
pause
