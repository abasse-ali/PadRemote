# Installe ou supprime le service PadRemoteLock (clavier/souris sur l'ecran de verrouillage).
# Doit etre lance en administrateur (Installer_deverrouillage.bat s'en charge).
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$name = 'PadRemoteLock'
$dir = Join-Path $env:ProgramFiles 'PadRemote'
$exe = Join-Path $dir 'PadRemoteLock.exe'

function Stop-LockService {
    if (Get-Service $name -ErrorAction SilentlyContinue) {
        sc.exe stop $name | Out-Null
        for ($i = 0; $i -lt 20 -and (Get-Service $name).Status -ne 'Stopped'; $i++) { Start-Sleep -Milliseconds 300 }
    }
}

if ($Uninstall) {
    Stop-LockService
    if (Get-Service $name -ErrorAction SilentlyContinue) { sc.exe delete $name | Out-Null }
    Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'Service de deverrouillage PadRemote supprime.'
    exit 0
}

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { Write-Host 'Compilateur .NET Framework introuvable.'; exit 1 }
$src = Join-Path (Split-Path $PSScriptRoot) 'server\lock\PadRemoteLock.cs'

Stop-LockService
New-Item -ItemType Directory -Force $dir | Out-Null
& $csc /nologo /target:exe /platform:x64 /optimize+ "/out:$exe" /r:System.ServiceProcess.dll /r:System.Core.dll $src
if ($LASTEXITCODE -ne 0) { Write-Host 'Echec de la compilation du service.'; exit 1 }

if (-not (Get-Service $name -ErrorAction SilentlyContinue)) {
    sc.exe create $name binPath= "`"$exe`"" start= auto DisplayName= 'PadRemote - deverrouillage' | Out-Null
    sc.exe description $name 'Permet a PadRemote (iPhone) de taper le code PIN sur l ecran de verrouillage. N agit que lorsque la session est verrouillee.' | Out-Null
    sc.exe failure $name reset= 60 actions= restart/5000 | Out-Null
}
sc.exe start $name | Out-Null
Start-Sleep -Seconds 3
$svc = Get-Service $name
Write-Host "Service $name : $($svc.Status)"
$helper = Get-CimInstance Win32_Process -Filter "Name='PadRemoteLock.exe'" | Where-Object { $_.CommandLine -match 'helper' }
if ($helper) { Write-Host "Assistant actif dans la session $($helper.SessionId)." } else { Write-Host 'Assistant pas encore demarre.' }
