@echo off
rem Opens a second Claude Desktop window with its own sign-in. Optional: pass a name for another account.
set "NAME=%~1"
if "%NAME%"=="" set "NAME=account2"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Launch-Claude.ps1" -Name "%NAME%"
if errorlevel 1 (
  echo.
  echo Could not open Claude Desktop.
  pause
)
