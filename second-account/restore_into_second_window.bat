@echo off
rem Adds the saved chats to the second Claude Desktop window's account (profile account2, or the name you pass).
rem Chats can come from the normal window's folder or any other window's.
set "NAME=%~1"
if "%NAME%"=="" set "NAME=account2"
call "%~dp0..\restore_chats.bat" %NAME%
