# Builds the phone app's release APK (64-bit ARM, the Huawei's ABI) and checks its size (PERFORMANCE §1.2).
#   .\scripts\build-app.ps1             build
#   .\scripts\build-app.ps1 -Install    build and install on the phone over USB
param([switch]$Install)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$app = Join-Path $root 'app'

# The registry is shared with the agent and the editor; the app carries a copy.
Copy-Item (Join-Path $root 'shared\widgets.json') (Join-Path $app 'assets\widgets.json') -Force

Push-Location $app
try {
    $ErrorActionPreference = 'Continue'  # flutter writes warnings to stderr; the exit code decides
    flutter build apk --release --split-per-abi --target-platform android-arm64 `
        --obfuscate --split-debug-info=build/symbols
    if ($LASTEXITCODE -ne 0) { throw 'flutter build failed' }
} finally { Pop-Location; $ErrorActionPreference = 'Stop' }

$apk = Join-Path $app 'build\app\outputs\flutter-apk\app-arm64-v8a-release.apk'
$mb = [math]::Round((Get-Item $apk).Length / 1MB, 1)
Write-Host "APK: $apk ($mb MB; target 16 MB, ceiling 18 MB)"
if ($mb -gt 18) { throw "APK is $mb MB, over the 18 MB ceiling" }

if ($Install) {
    adb install -r $apk
    if ($LASTEXITCODE -ne 0) { throw 'adb install failed' }
}
