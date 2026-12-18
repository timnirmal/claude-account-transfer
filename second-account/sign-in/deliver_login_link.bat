@echo off
rem Finishes signing in a second Claude Desktop window when the browser sends you back to the main window.
rem Usage: deliver_login_link.bat [name]   (name defaults to account2)
set "NAME=%~1"
if "%NAME%"=="" set "NAME=account2"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0deliver_login_link.ps1" -Name "%NAME%"
echo.
pause
