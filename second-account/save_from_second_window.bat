@echo off
rem Saves the chat list of the second Claude Desktop window (profile account2, or the name you pass).
set "NAME=%~1"
if "%NAME%"=="" set "NAME=account2"
call "%~dp0..\save_sessions.bat" %NAME%
