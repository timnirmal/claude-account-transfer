@echo off
rem Puts the claude:// link handler back to normal if redirect_login was interrupted.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0redirect_login.ps1" -Restore
echo.
pause
