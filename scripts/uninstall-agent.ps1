# Removes the HUD agent installed from the zip, for this Windows user (SETUP §4): stops it, removes the Startup and
# Start menu shortcuts, the firewall rules (one admin prompt) and %LOCALAPPDATA%\HUD\app. Asks before deleting
# settings, layout and paired phones (%APPDATA%\HUD). (Installed with HUD-Setup? Use Windows' Apps list instead.)
$ErrorActionPreference = 'Stop'
$tools = Join-Path $PSScriptRoot 'hud-tools.ps1'
$dest = Join-Path $env:LOCALAPPDATA 'HUD\app'

& $tools -Action Stop -App $dest
foreach ($folder in [Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('Programs')) {
    Remove-Item (Join-Path $folder 'HUD.lnk') -ErrorAction SilentlyContinue
}

Write-Host 'Removing the firewall rules (Windows asks for permission)...'
Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden `
    -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$tools`"", '-Action', 'FirewallRemove', '-App', "`"$dest`""

if (Test-Path $dest) { Remove-Item (Split-Path $dest) -Recurse -Force }
Write-Host 'HUD removed.'

$data = Join-Path $env:APPDATA 'HUD'
if ((Test-Path $data) -and (Read-Host "Also delete settings, screens and paired phones in $data? (y/N)") -eq 'y') {
    Remove-Item $data -Recurse -Force
    Write-Host 'Deleted. Forget this computer on the phone too (Settings > Computers).'
}
