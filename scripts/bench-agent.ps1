# Load test: every topic subscribed for 5 minutes (or -Seconds N); fails above the PERFORMANCE §1.1 budgets.
# Runs its own agent on ports 47831/47833 in a throwaway data folder: an installed HUD can keep running.
#   .\scripts\bench-agent.ps1                         the source agent
#   .\scripts\bench-agent.ps1 -Exe dist\agent\HUD\HUD.exe   a built HUD.exe
param([int]$Seconds = 300, [string]$Exe = '')
$ErrorActionPreference = 'Stop'
$py = Join-Path $PSScriptRoot '..\agent\.venv\Scripts\python.exe'
$extra = if ($Exe) { @('--exe', (Resolve-Path $Exe).Path) } else { @() }
& $py (Join-Path $PSScriptRoot 'bench_agent.py') $Seconds @extra
exit $LASTEXITCODE
