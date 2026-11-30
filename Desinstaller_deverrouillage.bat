@echo off
chcp 65001 >nul
REM Supprime le service de déverrouillage PadRemote.
net session >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\lockservice.ps1" -Uninstall
echo.
pause
