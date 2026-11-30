@echo off
chcp 65001 >nul
REM Autorise l'iPhone à réveiller le PC en veille par le Wi-Fi (bouton « Allumer le PC »).
net session >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\wakeconfig.ps1"
echo.
pause
