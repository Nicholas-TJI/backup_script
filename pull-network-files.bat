@echo off
REM Launcher for pull-network-files.ps1
REM Place a copy (or shortcut to this file) in your Startup folder:
REM    Win+R -> shell:startup
REM
REM This .bat must live next to pull-network-files.ps1 and .env

set "SCRIPT_DIR=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%pull-network-files.ps1"
if errorlevel 1 (
    echo.
    echo Script exited with error code %errorlevel%.
    pause
)
