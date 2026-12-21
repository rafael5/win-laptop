<#
.SYNOPSIS
    Health check, all of it (pc-health): runs every check and ends with one summary line.

.DESCRIPTION
    Checks only; changes nothing. Runs, in order:

      Remote     scripts/health/Remote.ps1      pc-remote
      Security   scripts/health/Security.ps1    pc-security
      Exposure   scripts/health/Exposure.ps1    pc-exposure
      Updates    scripts/health/Updates.ps1     pc-updates
      Events     scripts/health/Events.ps1      pc-events
      Disk       scripts/health/Disk.ps1        pc-disk
      Perf       scripts/health/Perf.ps1        pc-perf
      Drift      scripts/Invoke-Rebuild.ps1 -Step All   pc-drift (administrator only: its
                 Firmware and Ssh checks need it; skipped in a normal window)

    Lines: [ok]; [warn] look at it; [failed] fix it; [change] the laptop differs from the
    repo (re-apply that step, docs/runbooks/README.md); [info]; [skipped] needs an
    administrator window. Exit code 1 if any line is [failed], so
    'ssh dell-win11 pc-health' can be used from another machine.

    Not run here: pc-integrity (slow; monthly), and pc-upgrade and pc-clean (they change
    the laptop with -Apply).

    Run it in an administrator window for the whole picture. About a minute; longer as
    administrator (Dell's update scan).

    Config:  config/health/settings.json
    Needs:   nothing; administrator for Drift and a few Security, Disk and Perf lines
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-health
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force

$isAdmin = Test-RbAdmin   # asked now: each check re-imports the module
$count = @{ ok = 0; warn = 0; failed = 0; change = 0; skipped = 0 }
function Show-Line([string]$Line) {
    # Passes a check's line through and counts its [state].
    if ($Line -match '^\s+\[([a-z ]+)\]') { $count[$Matches[1]] = 1 + [int]$count[$Matches[1]] }
    Write-Output $Line
}

foreach ($name in 'Remote', 'Security', 'Exposure', 'Updates', 'Events', 'Disk', 'Perf') {
    Write-Output $name
    try { & (Join-Path $PSScriptRoot "$name.ps1") | ForEach-Object { Show-Line ([string]$_) } }
    catch { Show-Line "  [failed] could not finish this check: $($_.Exception.Message)" }
}

Write-Output 'Drift'
if ($isAdmin) {
    try { & (Join-Path (Split-Path -Parent $PSScriptRoot) 'Invoke-Rebuild.ps1') -Step All | ForEach-Object { Show-Line ([string]$_) } }
    catch { Show-Line "  [failed] $($_.Exception.Message)" }
}
else { Show-Line '  [skipped] the laptop against the repo (needs administrator: sudo pc-drift, or sudo pc-health for everything)' }

Write-Output ''
Write-Output "Summary: $($count.failed) failed, $($count.warn) warn, $($count.change) drifted, $($count.skipped) skipped, $($count.ok) ok"
if ($count.failed) { exit 1 }
