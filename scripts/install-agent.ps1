# Installs (or updates) the HUD agent for this Windows user from the zip (SETUP §4). Run from the unzipped folder:
#   right-click > Run with PowerShell,  or  powershell -ExecutionPolicy Bypass -File install-agent.ps1
# (HUD-Setup-<version>.exe does the same with a wizard.) Copies HUD\ to %LOCALAPPDATA%\HUD\app, adds the firewall
# rules for Private networks (one admin prompt), puts a shortcut in the Startup folder and the Start menu, and starts
# HUD.exe. Settings, layout and paired phones (%APPDATA%\HUD) are kept.
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'HUD'
$tools = Join-Path $PSScriptRoot 'hud-tools.ps1'
$dest = Join-Path $env:LOCALAPPDATA 'HUD\app'
$exe = Join-Path $dest 'HUD.exe'
if (-not (Test-Path (Join-Path $src 'HUD.exe'))) { throw "HUD.exe not found next to this script ($src)" }

# 1. Stop a running copy, then copy the new one in.
& $tools -Action Stop -App $dest
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
Copy-Item $src $dest -Recurse
Get-ChildItem $dest -Recurse -File | Unblock-File  # the "downloaded from the internet" mark
Write-Host "Copied to $dest"

# 2. Firewall (SECURITY §9, hud-tools.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -File $tools -Action FirewallCheck -App $dest
if ($LASTEXITCODE -eq 0) {
    Write-Host 'Firewall rules already in place.'
} else {
    Write-Host 'Adding the firewall rules (Windows asks for permission)...'
    $p = Start-Process powershell -Verb RunAs -Wait -PassThru -WindowStyle Hidden `
        -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$tools`"", '-Action', 'FirewallAdd', '-App', "`"$dest`""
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
