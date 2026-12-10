# Installs (or updates) the HUD agent for this Windows user (SETUP §4). Run from the unzipped folder:
#   right-click > Run with PowerShell,  or  powershell -ExecutionPolicy Bypass -File install-agent.ps1
# Copies HUD\ to %LOCALAPPDATA%\HUD\app, adds two firewall rules for Private networks (one admin prompt), puts a
# shortcut in the Startup folder and the Start menu, and starts HUD.exe. Settings, layout and paired phones (%APPDATA%\HUD) are kept.
$ErrorActionPreference = 'Stop'
function Stop-AdbFrom($folder) {
    # HUD's adb starts an adb server that runs from HUD's folder and keeps its files in use: stop it.
    $adb = Join-Path $folder 'tools\adb\adb.exe'
    if (Test-Path $adb) { try { & $adb kill-server 2>$null | Out-Null } catch {} }
    Get-Process adb -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$folder\*" } | Stop-Process -Force
}
$src = Join-Path $PSScriptRoot 'HUD'
$dest = Join-Path $env:LOCALAPPDATA 'HUD\app'
$exe = Join-Path $dest 'HUD.exe'
if (-not (Test-Path (Join-Path $src 'HUD.exe'))) { throw "HUD.exe not found next to this script ($src)" }

# 1. Stop a running copy, then copy the new one in.
Get-Process HUD -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
Stop-AdbFrom $dest
Start-Sleep -Milliseconds 500
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
Copy-Item $src $dest -Recurse
Get-ChildItem $dest -Recurse -File | Unblock-File  # the "downloaded from the internet" mark
Write-Host "Copied to $dest"

# 2. Firewall (SECURITY §9): phones reach HUD.exe on Private networks only (TCP 47801 HTTPS, UDP 47802 discovery).
# HUD.exe is blocked on Public and Domain networks, and HUD's adb on all (the USB tunnel needs no network). Having a
# rule for every network type also stops Windows' "Allow access?" prompt, whose answer would open Public networks;
# rules that prompt made earlier for HUD's programs are removed.
$adb = Join-Path $dest 'tools\adb\adb.exe'
$rules = @"
Remove-NetFirewallRule -Group 'HUD' -ErrorAction SilentlyContinue
Get-NetFirewallApplicationFilter | Where-Object { `$_.Program -like '$dest\*' } | Get-NetFirewallRule | Remove-NetFirewallRule
New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (phone, TCP 47801)' -Direction Inbound -Action Allow -Profile Private -Program '$exe' -Protocol TCP -LocalPort 47801 | Out-Null
New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (discovery, UDP 47802)' -Direction Inbound -Action Allow -Profile Private -Program '$exe' -Protocol UDP -LocalPort 47802 | Out-Null
New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (not on Public or Domain networks)' -Direction Inbound -Action Block -Profile Public,Domain -Program '$exe' | Out-Null
New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD adb (no network)' -Direction Inbound -Action Block -Profile Any -Program '$adb' | Out-Null
"@
# An update keeps the same paths, so the rules from the last install still fit: no admin prompt then.
$mine = @(Get-NetFirewallApplicationFilter | Where-Object { $_.Program -like "$dest\*" } | Get-NetFirewallRule)
$hud = @($mine | Where-Object { $_.Group -eq 'HUD' })
if ($hud.Count -eq 4 -and $mine.Count -eq 4) {
    Write-Host 'Firewall rules already in place.'
} else {
    Write-Host 'Adding the firewall rules (Windows asks for permission)...'
    $p = Start-Process powershell -Verb RunAs -Wait -PassThru -WindowStyle Hidden `
        -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $rules
    if ($p.ExitCode -ne 0) { Write-Warning 'The firewall rules were not added: phones can still connect by USB.' }
}

# 3. Start with Windows, and a Start menu entry (so Windows search finds HUD).
foreach ($folder in [Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('Programs')) {
    $sh = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $folder 'HUD.lnk'))
    $sh.TargetPath = $exe
    $sh.WorkingDirectory = $dest
    $sh.Description = 'HUD: desk panel agent for the phone'
    $sh.Save()
}

# 4. Start it now.
Start-Process $exe -WorkingDirectory $dest
Write-Host 'HUD is running: look for its icon in the tray. Set this network to Private in Windows if phones should connect over Wi-Fi.'
