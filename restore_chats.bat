@echo off
cd /d "%~dp0"
echo Adding your saved chats to the Claude account that is signed in.
echo If Claude Desktop is open, quit it (also from the system tray) - this continues once it closes.
echo.
python restore_chats.py --apply
echo.
pause
