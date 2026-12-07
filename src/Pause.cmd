@echo off
setlocal
set "FLAG=%LOCALAPPDATA%\KdeScreenshotSync\pause.flag"
> "%FLAG%" echo paused
echo Screenshot sync paused.
echo Flag: %FLAG%
timeout /t 2 >nul 2>&1
exit /b 0
