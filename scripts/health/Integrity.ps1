<#
.SYNOPSIS
    Health check Integrity (pc-integrity): are Windows' own files intact?

.DESCRIPTION
    Checks only; repairs nothing. Slow (5 to 15 minutes), so pc-health leaves it out: run it
    monthly, or when Windows misbehaves. Exit code 1 if any line is [failed].

      - system files:     sfc /verifyonly
      - component store:  DISM /Online /Cleanup-Image /ScanHealth (the store sfc repairs from)

    If either finds damage, the repair is by hand, in this order (docs/runbooks/health.md):
    DISM /Online /Cleanup-Image /RestoreHealth, then sfc /scannow, then restart.

    Config:  none
    Needs:   administrator
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-integrity
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
Assert-RbAdmin

Write-Output 'Checking the system files (sfc, several minutes)...'
# sfc writes UTF-16: every other character arrives as NUL, taken out before matching.
$sfc = ((Invoke-RbNative 'sfc.exe' @('/verifyonly')).Output -join ' ') -replace "`0", ''
if ($sfc -match 'did not find any integrity violations') { Write-RbCheck $true 'System files intact (sfc)' }
elseif ($sfc -match 'found integrity violations') { Write-RbCheck $false 'System files intact (sfc)' -Now 'damaged files found; details in C:\Windows\Logs\CBS\CBS.log' }
else { Write-RbCheck $false 'System files checked (sfc)' -Else 'warn' -Now 'sfc could not finish; run sfc /verifyonly by hand to see why' }

Write-Output 'Checking the component store (DISM, several minutes)...'
$dism = Invoke-RbNative 'dism.exe' @('/Online', '/Cleanup-Image', '/ScanHealth')
$text = $dism.Output -join ' '
if ($text -match 'No component store corruption detected') { Write-RbCheck $true 'Component store intact (DISM)' }
elseif ($text -match 'repairable') { Write-RbCheck $false 'Component store intact (DISM)' -Now 'damaged but repairable: DISM /Online /Cleanup-Image /RestoreHealth' }
else { Write-RbCheck $false 'Component store checked (DISM)' -Else 'warn' -Now "DISM exit code $($dism.ExitCode); details in C:\Windows\Logs\DISM\dism.log" }

if (Get-RbFailedCount) { exit 1 }
