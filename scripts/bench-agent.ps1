# Load test: every topic subscribed for 5 minutes (or -Seconds N); fails above the PERFORMANCE §1.1 budgets.
# Stop any running HUD agent first (port 47801).
param([int]$Seconds = 300)
$ErrorActionPreference = 'Stop'
$py = Join-Path $PSScriptRoot '..\agent\.venv\Scripts\python.exe'
& $py (Join-Path $PSScriptRoot 'bench_agent.py') $Seconds
exit $LASTEXITCODE
