# Laptop development set-up: creates agent\.venv and installs the pinned, hash-checked packages.
# Run from anywhere:  powershell -ExecutionPolicy Bypass -File scripts\setup-dev.ps1
$ErrorActionPreference = 'Stop'
$agent = Join-Path $PSScriptRoot '..\agent' | Resolve-Path
$venv = Join-Path $agent '.venv'

if (-not (Test-Path (Join-Path $venv 'Scripts\python.exe'))) {
    py -3.13 -m venv $venv
}
$py = Join-Path $venv 'Scripts\python.exe'
& $py -m pip install --quiet --upgrade pip
& $py -m pip install --quiet --require-hashes -r (Join-Path $agent 'requirements.txt')
& $py -m pip install --quiet --require-hashes -r (Join-Path $agent 'requirements-dev.txt')
Write-Host "Ready. Run the agent:  cd agent; .venv\Scripts\python -m hud --dev --no-tray   (then open http://127.0.0.1:47801/dev)"
Write-Host "Tests:                 cd agent; .venv\Scripts\python -m pytest -q"
