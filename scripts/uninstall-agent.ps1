# Removes the HUD agent for this Windows user (SETUP §4): stops it, removes the Startup and Start menu shortcuts, the firewall rules
# (one admin prompt) and %LOCALAPPDATA%\HUD\app. Asks before deleting settings, layout and paired phones (%APPDATA%\HUD).
$ErrorActionPreference = 'Stop'
function Stop-AdbFrom($folder) {
    # HUD's adb starts an adb server that runs from HUD's folder and keeps its files in use: stop it.
    $adb = Join-Path $folder 'tools\adb\adb.exe'
    if (Test-Path $adb) { try { & $adb kill-server 2>$null | Out-Null } catch {} }
    Get-Process adb -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$folder\*" } | Stop-Process -Force
}
$dest = Join-Path $env:LOCALAPPDATA 'HUD\app'
$exe = Join-Path $dest 'HUD.exe'

Get-Process HUD -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
Stop-AdbFrom $dest
Start-Sleep -Milliseconds 500
foreach ($folder in [Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('Programs')) {
    Remove-Item (Join-Path $folder 'HUD.lnk') -ErrorAction SilentlyContinue
}

Write-Host 'Removing the firewall rules (Windows asks for permission)...'
$rules = @"
Remove-NetFirewallRule -Group 'HUD' -ErrorAction SilentlyContinue
Get-NetFirewallApplicationFilter | Where-Object { `$_.Program -like '$dest\*' } | Get-NetFirewallRule | Remove-NetFirewallRule
"@
Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden `
    -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $rules

if (Test-Path $dest) { Remove-Item (Split-Path $dest) -Recurse -Force }
Write-Host 'HUD removed.'

$data = Join-Path $env:APPDATA 'HUD'
if ((Test-Path $data) -and (Read-Host "Also delete settings, screens and paired phones in $data? (y/N)") -eq 'y') {
    Remove-Item $data -Recurse -Force
    Write-Host 'Deleted. Forget this computer on the phone too (Settings > Computers).'
}
