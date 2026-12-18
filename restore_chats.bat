@echo off
rem Adds the saved chats to the normal Claude Desktop window's account. For a second window: restore_chats.bat account2
cd /d "%~dp0"
set "EXTRA="
if not "%~1"=="" set "EXTRA=-Profile %~1"
echo Adding your saved chats to the Claude account that is signed in.
echo If that Claude Desktop window is open, quit it (also from the system tray) - this continues once it closes.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\restore_chats.ps1" -Apply %EXTRA%
echo.
pause
