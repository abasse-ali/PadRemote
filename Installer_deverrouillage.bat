@echo off
chcp 65001 >nul
REM Installe le service qui permet de taper le code PIN Windows depuis l'iPhone sur l'écran de verrouillage.
net session >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\lockservice.ps1"
echo.
pause
