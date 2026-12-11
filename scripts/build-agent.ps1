# Builds HUD.exe (PyInstaller, onedir), zips it with adb and the install scripts, and makes the installer (SETUP §3).
#   .\scripts\build-agent.ps1   ->  dist\HUD-Setup-<version>.exe, dist\HUD-<version>.zip  (and the folder dist\agent\HUD)
# The installer needs Inno Setup 6 (winget install JRSoftware.InnoSetup); without it only the zip is made.
$ErrorActionPreference = 'Stop'
function Stop-AdbFrom($folder) {
    # HUD's adb starts an adb server that runs from HUD's folder and keeps its files in use: stop it.
    $adb = Join-Path $folder 'tools\adb\adb.exe'
    if (Test-Path $adb) { try { & $adb kill-server 2>$null | Out-Null } catch {} }
    Get-Process adb -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$folder\*" } | Stop-Process -Force
}
$root = Split-Path $PSScriptRoot -Parent
$agent = Join-Path $root 'agent'
$py = Join-Path $agent '.venv\Scripts\python.exe'
$dist = Join-Path $root 'dist'
$out = Join-Path $dist 'agent'
Stop-AdbFrom (Join-Path $out 'HUD')

$version = (& $py -c "import sys; sys.path.insert(0, r'$agent'); import hud; print(hud.__version__)").Trim()
Write-Host "Building HUD $version"

$ErrorActionPreference = 'Continue'  # PyInstaller logs to stderr; the exit code decides
& $py -m PyInstaller --noconfirm --clean --log-level WARN `
    --distpath $out --workpath (Join-Path $root 'build\agent\work') (Join-Path $agent 'hud.spec')
if ($LASTEXITCODE -ne 0) { throw 'PyInstaller failed' }
$ErrorActionPreference = 'Stop'
$hud = Join-Path $out 'HUD'

# The zip (for your own computers only, not published): HUD\ with adb, install-agent.ps1, uninstall-agent.ps1,
# hud-tools.ps1. The installer, which is published, carries no adb: it downloads Google's platform-tools at install
# time when the user picks USB (hud-setup.iss), as Google's SDK licence doesn't clearly allow passing adb on.
$stage = Join-Path $out 'zip'
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory $stage | Out-Null
Copy-Item $hud $stage -Recurse
# adb for the USB cable (usb.py looks in tools\adb next to HUD.exe first).
$pt = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools'
$adbDir = New-Item -ItemType Directory -Force (Join-Path $stage 'HUD\tools\adb')
foreach ($f in 'adb.exe', 'AdbWinApi.dll', 'AdbWinUsbApi.dll', 'NOTICE.txt') {
    $src = Join-Path $pt $f
    if (Test-Path $src) { Copy-Item $src $adbDir -Force }
    elseif ($f -ne 'NOTICE.txt') { throw "$src not found: install platform-tools (Android Studio's SDK Manager)" }
}
Copy-Item (Join-Path $PSScriptRoot 'install-agent.ps1'), (Join-Path $PSScriptRoot 'uninstall-agent.ps1'), (Join-Path $PSScriptRoot 'hud-tools.ps1') $stage
$zip = Join-Path $dist "HUD-$version.zip"
Remove-Item $zip -Force -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [IO.Compression.CompressionLevel]::Optimal, $false)
Remove-Item $stage -Recurse -Force

$folderMB = [math]::Round(((Get-ChildItem $hud -Recurse -File | Measure-Object Length -Sum).Sum) / 1MB, 1)
$zipMB = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host "HUD folder: $folderMB MB; zip: $zip ($zipMB MB)"

# The installer (scripts\hud-setup.iss).
$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if ($iscc) {
    $ErrorActionPreference = 'Continue'
    & $iscc /Q "/DAppVersion=$version" "/DHudDir=$hud" "/DIcon=$(Join-Path $root 'build\agent\hud.ico')" "/DOutDir=$dist" `
        (Join-Path $PSScriptRoot 'hud-setup.iss')
    if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed' }
    $ErrorActionPreference = 'Stop'
    $setup = Join-Path $dist "HUD-Setup-$version.exe"
    Write-Host "Installer: $setup ($([math]::Round((Get-Item $setup).Length / 1MB, 1)) MB)"
} else {
    Write-Warning 'Inno Setup 6 not found: no installer made (winget install JRSoftware.InnoSetup).'
}
