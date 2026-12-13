<#
.SYNOPSIS
    Step Firmware: Dell BIOS, firmware and driver updates with Dell Command | Update.

.DESCRIPTION
    Without -Apply, dcu-cli scans and lists the updates it would install.
    With -Apply, it installs them without restarting; BitLocker, if on, is suspended for one
    restart so a BIOS update doesn't ask for the recovery key. Restart Windows afterwards
    when it says so.

    Config: none (Dell Command | Update itself comes from step Apps)
    Needs:  administrator, also for the scan
    Spec:   docs/specs/rebuild-module.md
    Runbook: docs/runbooks/updates.md

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Firmware
    .\scripts\Invoke-Rebuild.ps1 -Step Firmware -Apply
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
Assert-RbAdmin

# The winget package (classic build) installs under Program Files (x86); the Universal build under Program Files.
$dcu = @('C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe', 'C:\Program Files\Dell\CommandUpdate\dcu-cli.exe') |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $dcu) { throw 'Dell Command | Update is not installed: run step Apps with -Apply first.' }

if ($Apply) {
    $r = Invoke-RbNative $dcu @('/applyUpdates', '-reboot=disable', '-autoSuspendBitLocker=enable') -Interactive
    # dcu-cli exit codes 1 and 5: updates installed, a restart is needed.
    if ($r.ExitCode -in @(1, 5)) { Write-Output 'Restart Windows to finish the updates.' }
}
else { $null = Invoke-RbNative $dcu @('/scan') -Interactive }
