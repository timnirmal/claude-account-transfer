@echo off
rem Signs in a second Claude Desktop window when the browser sends you back to the main window.
rem Usage: redirect_login.bat [name]   (name defaults to account2). Open the window first with open_second_claude.bat.
set "NAME=%~1"
if "%NAME%"=="" set "NAME=account2"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0redirect_login.ps1" -Name "%NAME%"
echo.
pause
