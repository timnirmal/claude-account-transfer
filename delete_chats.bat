@echo off
rem Deletes many chats from one Claude Desktop window's account (preview first; add -Apply to do it). Example:
rem   delete_chats.bat -Profile work -Folder C:\code\my-project -Keep "Title one|Title two"
rem See the README for all options. Everything removed is backed up and can be undone with -Undo.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\delete_chats.ps1" %*
echo.
pause
