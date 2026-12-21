<#
.SYNOPSIS
    Health check Integrity (pc-integrity): are Windows' own files, and the file system under them, intact?

.DESCRIPTION
    Checks only; repairs nothing. Slow (5 to 15 minutes), so pc-health leaves it out: run it
    monthly, or when Windows misbehaves. Exit code 1 if any line is [failed].

      - recovery:         reagentc /info: the Windows recovery environment is enabled (what
                          repairs or resets a laptop that no longer starts)
      - file system:      Repair-Volume -Scan on the system drive: chkdsk's online scan, which
                          only looks; nothing is repaired and no restart is needed
      - system files:     sfc /verifyonly
      - component store:  DISM /Online /Cleanup-Image /ScanHealth (the store sfc repairs from)

    If sfc or DISM finds damage, the repair is by hand, in this order (docs/runbooks/health.md):
    DISM /Online /Cleanup-Image /RestoreHealth, then sfc /scannow, then restart. File system
    errors and a disabled recovery environment are in the same table there.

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
if (-not (Test-RbAdmin)) { Write-Output 'Not run: pc-integrity needs administrator. Run it with sudo in front: sudo pc-integrity'; exit 1 }

$re = (Invoke-RbNative 'reagentc.exe' @('/info')).Output -join ' '
$reNow = 'reagentc gave no status'
if ($re -match 'Windows RE status:\s+(\w+)') { $reNow = $Matches[1] }
Write-RbCheck ($reNow -eq 'Enabled') 'Windows recovery environment enabled (reagentc)' -Else 'warn' -Now $reNow

$letter = "$env:SystemDrive".Substring(0, 1)
Write-Output "Checking the file system on $($letter): (online scan, a few minutes)..."
$scan = 'the scan could not run'
try { $scan = "$(Repair-Volume -DriveLetter $letter -Scan)" } catch { $scan = "the scan could not run: $($_.Exception.Message)" }
if ($scan -eq 'NoErrorsFound') { Write-RbCheck $true "File system on $($letter): has no errors (Repair-Volume -Scan)" }
elseif ($scan -like 'the scan could not run*') { Write-RbCheck $false "File system on $($letter): checked (Repair-Volume -Scan)" -Else 'warn' -Now $scan }
else { Write-RbCheck $false "File system on $($letter): has no errors (Repair-Volume -Scan)" -Now $scan }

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
