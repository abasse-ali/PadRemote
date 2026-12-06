# Autorise le reveil du PC par le paquet magique (Wake-on-LAN) sur les cartes Wi-Fi et Ethernet.
# Le reveil sur "motif reseau" est desactive : seul le paquet magique de PadRemote reveille le PC.
# Doit etre lance en administrateur (Activer_reveil_wifi.bat s'en charge).

$ErrorActionPreference = 'Continue'
$adapters = Get-NetAdapter -Physical | Where-Object {
    $_.PhysicalMediaType -match '802\.11|802\.3' -and $_.InterfaceDescription -notmatch 'Apple|NDIS|Bluetooth|Virtual'
}

foreach ($a in $adapters) {
    Write-Host "== $($a.Name) ($($a.InterfaceDescription))"
    $props = Get-NetAdapterAdvancedProperty -Name $a.Name -ErrorAction SilentlyContinue
    if ($props | Where-Object RegistryKeyword -eq '*WakeOnMagicPacket') {
        Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword '*WakeOnMagicPacket' -RegistryValue 1 -NoRestart -ErrorAction SilentlyContinue
        Write-Host '   paquet magique : autorise'
    }
    if ($props | Where-Object RegistryKeyword -eq '*WakeOnPattern') {
        Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword '*WakeOnPattern' -RegistryValue 0 -NoRestart -ErrorAction SilentlyContinue
        Write-Host '   reveil sur motif reseau : desactive (evite les reveils intempestifs)'
    }
    powercfg /deviceenablewake "$($a.InterfaceDescription)" 2>&1 | Out-Null
    Write-Host '   autorise a reveiller le PC'
}

# Garder le Wi-Fi connecte pendant la veille (sinon, sur batterie, Windows le coupe et le PC ne peut plus etre reveille)
powercfg /setdcvalueindex SCHEME_CURRENT SUB_NONE CONNECTIVITYINSTANDBY 1
powercfg /setacvalueindex SCHEME_CURRENT SUB_NONE CONNECTIVITYINSTANDBY 1
powercfg /setactive SCHEME_CURRENT
Write-Host 'Connectivite reseau en veille : activee (secteur et batterie).'

# Ecran de verrouillage allume 3 min (au lieu de 30 s) : sinon le PC se met en veille et l'iPhone ne peut plus le deverrouiller
powercfg /setacvalueindex SCHEME_CURRENT SUB_VIDEO VIDEOCONLOCK 180
powercfg /setdcvalueindex SCHEME_CURRENT SUB_VIDEO VIDEOCONLOCK 180
powercfg /setactive SCHEME_CURRENT
Write-Host 'Ecran de verrouillage : extinction apres 3 minutes.'

Write-Host ''
Write-Host 'Note : le reglage du pilote (motif reseau) est pris en compte au prochain redemarrage du PC.'
Write-Host ''
Write-Host 'Appareils autorises a reveiller le PC :'
powercfg /devicequery wake_armed
