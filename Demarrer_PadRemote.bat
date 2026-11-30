@echo off
REM Lance PadRemote en arrière-plan (icône près de l'horloge, aucune fenêtre à garder ouverte).
cd /d "%~dp0"

set "PYW="
for /f "delims=" %%P in ('where pythonw 2^>nul ^| findstr /v /i "WindowsApps"') do if not defined PYW set "PYW=%%P"
if not defined PYW (
    where pyw >nul 2>nul && set "PYW=pyw"
)
if not defined PYW (
    echo Python est introuvable. Installez-le depuis https://www.python.org/downloads/
    pause
    exit /b 1
)

start "" "%PYW%" "%~dp0server\padremote.py" %*
