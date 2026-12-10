@echo off
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\run_mobile.ps1"
if errorlevel 1 (
    echo.
    echo [FAILED] Could not launch SmartFood AI mobile app.
)
echo.
pause
