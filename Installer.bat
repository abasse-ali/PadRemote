@echo off
chcp 65001 >nul
title PadRemote - installation
cd /d "%~dp0"

set "PY="
where py >nul 2>nul && set "PY=py -3"
if not defined PY (
    where python >nul 2>nul && set "PY=python"
)
if not defined PY (
    echo Python est introuvable. Installez-le depuis https://www.python.org/downloads/
    pause
    exit /b 1
)

echo Installation du module Bluetooth (bleak)...
%PY% -m pip install --disable-pip-version-check -r "%~dp0server\requirements.txt"
if errorlevel 1 (
    echo.
    echo L'installation a échoué. Vérifiez la connexion Internet.
    pause
    exit /b 1
)

echo.
powershell -NoProfile -Command "if (Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'Virtual Gamepad Emulation' }) { 'Manette Xbox : pilote ViGEmBus présent.' } else { 'Manette Xbox : installez le pilote ViGEmBus (https://github.com/nefarius/ViGEmBus/releases) pour utiliser la manette.' }"
echo.
echo Installation terminée. Lancez Demarrer_PadRemote.bat.
pause
