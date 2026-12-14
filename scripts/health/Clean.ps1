<#
.SYNOPSIS
    Action Clean (pc-clean): frees disk space from temp files, the update-sharing cache and old Windows components.

.DESCRIPTION
    Unlike the health checks, this one changes the laptop, and only with -Apply (decision 0013).

    Without -Apply nothing changes: each line is [ok], or [change] with what -Apply would
    free. With -Apply it deletes, for good (not to the Recycle Bin):

      - your temp files and Windows' temp files last written more than cleanTempDays days
        ago. Files in use are left. Links inside a temp folder are never followed.
      - the Delivery Optimization cache (pieces of updates Windows keeps to share)
      - superseded Windows components: DISM /Online /Cleanup-Image /StartComponentCleanup
        (several minutes). Installed updates stay removable: no /ResetBase.

    Not touched: the Recycle Bin, Downloads, Windows.old, browser caches, anything in Ubuntu.
    pc-disk shows those; clear them by hand if you want the space.

    Config:  config/health/settings.json (cleanTempDays)
    Needs:   nothing to look (an administrator window also shows Windows' temp files, the
             cache and the components); administrator for -Apply
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-clean            # see what would be freed
    pc-clean -Apply     # free it (admin)
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
if ($Apply) { Assert-RbAdmin }
$admin = Test-RbAdmin
$days = [int](Get-RbHealthSettings).cleanTempDays

# The only folders files are deleted from. The user's temp folder must be where Windows puts it.
$userTemp = Join-Path $env:LOCALAPPDATA 'Temp'
if ([System.IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') -ne $userTemp) { throw "TEMP is $($env:TEMP), not $userTemp`: not cleaning an unknown folder." }
$winTemp = Join-Path $env:SystemRoot 'Temp'
$doCache = Join-Path $env:SystemRoot 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'

# --- Check ------------------------------------------------------------------------------------
$temps = @(, @($userTemp, 'Your temp files'))
if ($admin) { $temps += , @($winTemp, 'Windows temp files') }
else { Write-RbItem 'skipped' 'Windows temp files, the Delivery Optimization cache and old components (need an administrator window)' }
foreach ($t in $temps) {
    $mb = Get-RbFolderMB -Path $t[0] -Days $days
    if ($mb -gt 0) { Write-RbItem 'change' "$($t[1]) older than $days days: $mb MB to free" }
    else { Write-RbItem 'ok' "$($t[1]): nothing older than $days days" }
}
$cacheMB = 0
$components = $false
if ($admin) {
    $cacheMB = Get-RbFolderMB -Path $doCache
    if ($cacheMB -gt 0) { Write-RbItem 'change' "Delivery Optimization cache: $cacheMB MB to free" }
    else { Write-RbItem 'ok' 'Delivery Optimization cache: empty' }

    $a = (Invoke-RbNative 'dism.exe' @('/Online', '/Cleanup-Image', '/AnalyzeComponentStore')).Output
    $components = [bool](@($a) -match 'Component Store Cleanup Recommended\s*:\s*Yes')
    if ($components) { Write-RbItem 'change' 'Old Windows components: Windows recommends a cleanup' }
    else { Write-RbItem 'ok' 'Old Windows components: no cleanup recommended' }
}

if (-not $Apply) { return }

# --- Apply ------------------------------------------------------------------------------------
foreach ($t in $temps) {
    $freed = Remove-RbOldFiles -Path $t[0] -Days $days
    Write-Output "$($t[1]): freed $freed MB."
}
if ($cacheMB -gt 0) {
    Delete-DeliveryOptimizationCache -Force
    Write-Output "Delivery Optimization cache: freed $cacheMB MB."
}
if ($components) {
    $r = Invoke-RbNative 'dism.exe' @('/Online', '/Cleanup-Image', '/StartComponentCleanup') -Interactive
    if ($r.ExitCode -ne 0) { throw "DISM component cleanup failed with exit code $($r.ExitCode) (C:\Windows\Logs\DISM\dism.log)." }
}
Write-Output 'Done. pc-disk shows the free space now.'
