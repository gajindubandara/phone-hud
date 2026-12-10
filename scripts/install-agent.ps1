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

# 2. Firewall: phones reach HUD.exe on Private networks only (TCP 47801 HTTPS, UDP 47802 discovery).
$rules = @"
Remove-NetFirewallRule -Group 'HUD' -ErrorAction SilentlyContinue
New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (phone, TCP 47801)' -Direction Inbound -Action Allow -Profile Private -Program '$exe' -Protocol TCP -LocalPort 47801 | Out-Null
New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (discovery, UDP 47802)' -Direction Inbound -Action Allow -Profile Private -Program '$exe' -Protocol UDP -LocalPort 47802 | Out-Null
"@
# An update keeps the same path, so the rules from the last install still fit: no admin prompt then.
$have = @(Get-NetFirewallRule -Group 'HUD' -ErrorAction SilentlyContinue | Where-Object {
        ($_ | Get-NetFirewallApplicationFilter).Program -eq $exe -and $_.Profile -eq 'Private' })
if ($have.Count -eq 2) {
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
