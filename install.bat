@echo off
chcp 65001 >nul
title Tri Uika Sakiko Torpedo Alarm Mod - Install
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set "RC=%ERRORLEVEL%"
echo.
pause
exit /b %RC%
