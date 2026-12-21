<#
.SYNOPSIS
    Health check Updates (pc-updates): what is waiting to be updated, and is a restart due?

.DESCRIPTION
    Checks only; installs nothing. Everything waiting is a [warn]; [failed] only when Windows
    has had no update for too long. Exit code 1 if any line is [failed].

      - Windows: a restart pending; days since the last update; what Windows Update offers
        (asks Microsoft, about 15 seconds)
      - apps: what winget would upgrade
      - Ubuntu: packages apt would upgrade, as of Ubuntu's last 'apt update' (only when
        Ubuntu already runs)

    Dell BIOS and drivers are step Firmware's scan, which needs admin: pc-drift, or
    .\scripts\Invoke-Rebuild.ps1 -Step Firmware. Defender signatures are in pc-security.
    How to install each kind: docs/runbooks/updates.md.

    Config:  config/health/settings.json (updateMaxAgeDays)
    Needs:   nothing; the network
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md, docs/runbooks/updates.md

.EXAMPLE
    pc-updates
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$cfg = Get-RbHealthSettings

# --- Windows ----------------------------------------------------------------------------------
$restart = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
Write-RbCheck (-not $restart) 'No restart pending for Windows updates' -Else 'warn' -Now 'restart Windows'

$last = Get-HotFix | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
if ($last) {
    $age = [int]((Get-Date) - $last.InstalledOn).TotalDays
    Write-RbCheck ($age -le $cfg.updateMaxAgeDays) "Last Windows update at most $($cfg.updateMaxAgeDays) days ago ($($last.HotFixID), $age days)"
}
else { Write-RbItem 'warn' 'Windows lists no installed updates' }

try {
    $offered = @((New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0').Updates | ForEach-Object { $_.Title })
    Write-RbCheck ($offered.Count -eq 0) 'Windows Update offers nothing' -Else 'warn' -Now "$($offered.Count) waiting"
    foreach ($t in $offered) { Write-RbItem 'info' "Windows Update: $t" }
}
catch { Write-RbItem 'warn' "Could not ask Windows Update: $($_.Exception.Message.Trim())" }

# --- Apps (winget) ----------------------------------------------------------------------------
$w = Get-RbWingetUpgrades
if ($w.ExitCode -ne 0) { Write-RbItem 'warn' "Could not ask winget (exit code $($w.ExitCode))" }
else { Write-RbCheck ($w.Rows.Count -eq 0) 'winget has no app updates' -Else 'warn' -Now "$($w.Rows.Count) waiting; pc-upgrade shows and installs them" }
foreach ($row in $w.Rows) { Write-RbItem 'info' "winget: $row" }

# --- Ubuntu (apt) -----------------------------------------------------------------------------
if (Test-RbDistroRunning) {
    $apt = @((Invoke-RbNative 'wsl.exe' @('-d', $RbDistro, '--exec', 'apt', 'list', '--upgradable')).Output | Where-Object { $_ -match '/' })
    $sec = @($apt | Where-Object { $_ -match '-security' }).Count
    Write-RbCheck ($apt.Count -eq 0) 'Ubuntu has no package updates' -Else 'warn' -Now "$($apt.Count) waiting, $sec of them security; in Ubuntu: sudo apt update && sudo apt full-upgrade"
}
else { Write-RbItem 'skipped' 'Ubuntu package updates (Ubuntu is not running)' }

if (Get-RbFailedCount) { exit 1 }
