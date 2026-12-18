@echo off
rem Changes the model of chats in Claude Desktop. Example (preview only):
rem   set_model.bat -Title Edge -Model claude-sonnet-5-5 -Limit 1
rem Add -Apply to do it. See the README for all options.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\set_model.ps1" %*
echo.
pause
