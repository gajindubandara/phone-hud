# Steps shared by the installer (HUD-Setup-<version>.exe, scripts\hud-setup.iss) and the zip's install-agent.ps1 /
# uninstall-agent.ps1 (SETUP §4), so the firewall rules (SECURITY §9) are written in one place.
#   -Action Stop            stop HUD.exe and its adb server running from -App (before files are replaced)
#   -Action FirewallCheck   exit 0 when HUD's four rules are in place and nothing else covers -App's programs
#   -Action FirewallAdd     (needs admin) replace the rules
#   -Action FirewallRemove  (needs admin) remove them
#   -Action AdbFromZip -Zip <platform-tools zip>   put adb.exe, its two DLLs and NOTICE.txt in -App\tools\adb
param(
    [Parameter(Mandatory)][ValidateSet('Stop', 'FirewallCheck', 'FirewallAdd', 'FirewallRemove', 'AdbFromZip')][string]$Action,
    [Parameter(Mandatory)][string]$App,
    [string]$Zip
)
$ErrorActionPreference = 'Stop'
$App = $App.TrimEnd('\')
$exe = Join-Path $App 'HUD.exe'
$adb = Join-Path $App 'tools\adb\adb.exe'

function Get-MyRules {
    @(Get-NetFirewallApplicationFilter | Where-Object { $_.Program -like "$App\*" } | Get-NetFirewallRule)
}

function Remove-MyRules {
    Remove-NetFirewallRule -Group 'HUD' -ErrorAction SilentlyContinue
    # Rules Windows' "Allow access?" prompt made for HUD's programs would open Public networks: remove them too.
    Get-MyRules | Remove-NetFirewallRule
}

switch ($Action) {
    'Stop' {
        if (Test-Path $adb) { try { & $adb kill-server 2>$null | Out-Null } catch {} }
        Get-Process HUD, adb -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$App\*" } | Stop-Process -Force
        Start-Sleep -Milliseconds 500
    }
    'FirewallCheck' {
        # An update keeps the same paths, so the last install's rules still fit: no admin prompt then.
        $mine = Get-MyRules
        $hud = @($mine | Where-Object { $_.Group -eq 'HUD' })
        if ($hud.Count -eq 4 -and $mine.Count -eq 4) { exit 0 } else { exit 1 }
    }
    'FirewallAdd' {
        # Phones reach HUD.exe on Private networks only (TCP 47801 HTTPS, UDP 47802 discovery); HUD.exe is blocked on
        # Public and Domain networks and HUD's adb on all (the USB tunnel needs no network). A rule for every network
        # type also stops Windows' "Allow access?" prompt.
        Remove-MyRules
        New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (phone, TCP 47801)' -Direction Inbound -Action Allow -Profile Private -Program $exe -Protocol TCP -LocalPort 47801 | Out-Null
        New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (discovery, UDP 47802)' -Direction Inbound -Action Allow -Profile Private -Program $exe -Protocol UDP -LocalPort 47802 | Out-Null
        New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD (not on Public or Domain networks)' -Direction Inbound -Action Block -Profile Public, Domain -Program $exe | Out-Null
        New-NetFirewallRule -Group 'HUD' -DisplayName 'HUD adb (no network)' -Direction Inbound -Action Block -Profile Any -Program $adb | Out-Null
    }
    'FirewallRemove' { Remove-MyRules }
    'AdbFromZip' {
        # The zip's SHA-256 was checked by the installer before this runs.
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $dir = New-Item -ItemType Directory -Force (Join-Path $App 'tools\adb')
        $z = [IO.Compression.ZipFile]::OpenRead($Zip)
        try {
            foreach ($name in 'adb.exe', 'AdbWinApi.dll', 'AdbWinUsbApi.dll', 'NOTICE.txt') {
                $e = $z.GetEntry("platform-tools/$name")
                if ($e) { [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dir $name), $true) }
                elseif ($name -ne 'NOTICE.txt') { exit 1 }
            }
        } finally { $z.Dispose() }
    }
}
exit 0
