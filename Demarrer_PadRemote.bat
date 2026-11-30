@echo off
REM Lance PadRemote en arrière-plan puis se ferme aussitôt (aucune fenêtre ne reste ouverte).
REM Encore plus simple : double-cliquez sur PadRemote.pyw (aucune fenêtre du tout).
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
exit
