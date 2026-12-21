<#
.SYNOPSIS
    Action Clean (pc-clean): frees disk space from temp files, the update-sharing cache, old Windows components, old vista-forge toolkit versions and old release-test folders.

.DESCRIPTION
    Unlike the health checks, this one changes the laptop, and only with -Apply (decision 0013).

    Without -Apply nothing changes: each line is [ok], or [change] with what -Apply would
    free. With -Apply it deletes, for good (not to the Recycle Bin):

      - your temp files and Windows' temp files last written more than cleanTempDays days
        ago. Files in use are left. Links inside a temp folder are never followed.
      - the Delivery Optimization cache (pieces of updates Windows keeps to share)
      - superseded Windows components: DISM /Online /Cleanup-Image /StartComponentCleanup
        (several minutes). Installed updates stay removable: no /ResetBase.
      - old vista-forge toolkit versions (decision 0022): on Windows the numbered folders
        under %LOCALAPPDATA%\vista-forge-toolkit other than the one on the user Path; in
        Ubuntu, if it runs, those under ~/vista-forge-toolkit other than the one the link
        'current' points to. If the version in use can't be told, none is deleted.
      - release-test folders: folders named vf-* in your home folder in which nothing was
        written for cleanTempDays days. A link is never deleted or followed.

    Not touched: the Recycle Bin, Downloads, Windows.old, browser caches, anything else in
    Ubuntu or in your home folder. pc-disk shows those; clear them by hand if you want the space.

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
if ($Apply -and -not (Test-RbAdmin)) { Write-Output 'Not run: pc-clean -Apply needs administrator. Run it with sudo in front: sudo pc-clean -Apply'; exit 1 }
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
else { Write-RbItem 'skipped' 'Windows temp files, the Delivery Optimization cache and old components (need administrator: sudo pc-clean)' }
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


# Old toolkit versions on Windows: every numbered folder but the one on the user Path.
$tkDir = Join-Path $env:LOCALAPPDATA 'vista-forge-toolkit'
$inUse = @([Environment]::GetEnvironmentVariable('Path', 'User') -split ';' | ForEach-Object { $_.TrimEnd('\') } |
        Where-Object { $_ -like "$tkDir\*" } | ForEach-Object { Split-Path -Leaf $_ })
$oldTk = @()
if ($inUse.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $tkDir $inUse[0]))) {
    $oldTk = @(Get-ChildItem -LiteralPath $tkDir -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d' -and $_.Name -ne $inUse[0] -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })
    if ($oldTk.Count) { Write-RbItem 'change' "Old toolkit versions on Windows: $(@($oldTk | ForEach-Object Name) -join ', ') to delete (in use: $($inUse[0]))" }
    else { Write-RbItem 'ok' "Old toolkit versions on Windows: none (in use: $($inUse[0]))" }
}
elseif (Test-Path -LiteralPath $tkDir) { Write-RbItem 'skipped' 'Old toolkit versions on Windows (the user Path does not name exactly one installed version)' }

# The same in Ubuntu, only if it already runs: every numbered folder but the one 'current' points to.
$ubuntuScript = @'
cd "/home/$2/vista-forge-toolkit" 2>/dev/null || exit 0
cur=$(basename "$(readlink current)") || exit 0
[ -d "$cur" ] || exit 0
for d in [0-9]*; do
  [ -d "$d" ] && [ ! -L "$d" ] && [ "$d" != "$cur" ] || continue
  if [ "$1" = apply ]; then rm -rf -- "$d"; fi
  echo "$d"
done
'@
$oldUbuntu = @()
$ubuntuRuns = Test-RbDistroRunning
if ($ubuntuRuns) {
    $oldUbuntu = @((Invoke-RbWslRoot -Script $ubuntuScript -Arguments @('check', $RbLinuxUser)).Output | Where-Object { $_ -match '^\d' })
    if ($oldUbuntu.Count) { Write-RbItem 'change' "Old toolkit versions in Ubuntu: $($oldUbuntu -join ', ') to delete" }
    else { Write-RbItem 'ok' 'Old toolkit versions in Ubuntu: none' }
}
else { Write-RbItem 'skipped' 'Old toolkit versions in Ubuntu (Ubuntu is not running)' }

# Release-test folders: vf-* in the home folder with nothing written for $days days.
$before = (Get-Date).AddDays(-$days)
$oldTests = @()
foreach ($t in @(Get-ChildItem -LiteralPath $env:USERPROFILE -Directory -Filter 'vf-*' -ErrorAction SilentlyContinue)) {
    if (($t.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or $t.LastWriteTime -gt $before) { continue }
    $all = Get-RbOldFiles -Path $t.FullName
    $old = Get-RbOldFiles -Path $t.FullName -Days $days
    if ($all.Count -eq $old.Count) { $oldTests += $t }
}
if ($oldTests.Count) { foreach ($t in $oldTests) { Write-RbItem 'change' "Release-test folder $($t.Name), untouched for $days days: $(Get-RbFolderMB -Path $t.FullName) MB to free" } }
else { Write-RbItem 'ok' "Release-test folders (vf-*): none untouched for $days days" }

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
# rd, not Remove-Item: it removes a link inside the folder without following it.
foreach ($f in ($oldTk + $oldTests)) {
    $null = Invoke-RbNative 'cmd.exe' @('/c', 'rd', '/s', '/q', $f.FullName)
    if (Test-Path -LiteralPath $f.FullName) { Write-Warning "Could not delete all of $($f.FullName) (a file in use?)." }
    else { Write-Output "Deleted $($f.FullName)." }
}
if ($oldUbuntu.Count) {
    $r = Invoke-RbWslRoot -Script $ubuntuScript -Arguments @('apply', $RbLinuxUser)
    Write-Output "Ubuntu: deleted toolkit versions $(@($r.Output | Where-Object { $_ -match '^\d' }) -join ', ')."
}
Write-Output 'Done. pc-disk shows the free space now.'
