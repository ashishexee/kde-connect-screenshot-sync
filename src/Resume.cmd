@echo off
setlocal
set "FLAG=%LOCALAPPDATA%\KdeScreenshotSync\pause.flag"
if exist "%FLAG%" del /q "%FLAG%"
echo Screenshot sync resumed.
timeout /t 2 >nul 2>&1
exit /b 0
