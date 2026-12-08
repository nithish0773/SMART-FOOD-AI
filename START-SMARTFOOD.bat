@echo off
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start_smartfood.ps1"
if errorlevel 1 (
    echo.
    echo [FAILED] SmartFood AI startup encountered an error.
)
echo.
pause
