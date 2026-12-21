<#
.SYNOPSIS
    Health check Disk (pc-disk): is the disk healthy, and where is the space going?

.DESCRIPTION
    Checks only; changes nothing. Exit code 1 if any line is [failed].

      - each volume: healthy; free space ([warn] below diskFreeWarnPercent, [failed] below
        diskFreeFailPercent); file system not marked dirty (admin)
      - each drive: healthy; as administrator also wear, temperature and uncorrected errors
      - TRIM on (an SSD slows down without it)
      - Ubuntu's disk file: its size on Windows against what Ubuntu uses inside. The file
        grows by itself and never shrinks; [warn] when the difference passes wslSlackWarnGB
        (how to compact it: docs/runbooks/health.md)
      - where space goes that can be had back: temp files, Windows Update downloads,
        Windows.old, Downloads ([info]; pc-clean shows what it would free)

    Config:  config/health/settings.json (diskFreeWarnPercent, diskFreeFailPercent,
             ssdWearWarnPercent, ssdTempWarnC, wslSlackWarnGB)
    Needs:   nothing; administrator for wear, temperature, errors and the dirty mark
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-disk
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$cfg = Get-RbHealthSettings
$admin = Test-RbAdmin

# --- Volumes ----------------------------------------------------------------------------------
foreach ($v in @(Get-Volume | Where-Object { $_.DriveLetter -and "$($_.DriveType)" -eq 'Fixed' -and $_.Size -gt 0 })) {
    $name = "Volume $($v.DriveLetter):"
    Write-RbCheck ("$($v.HealthStatus)" -eq 'Healthy') "$name healthy" -Now "$($v.HealthStatus)"
    $pct = [int][Math]::Floor(100 * $v.SizeRemaining / $v.Size)
    $else = 'warn'
    if ($pct -lt $cfg.diskFreeFailPercent) { $else = 'failed' }
    Write-RbCheck ($pct -ge $cfg.diskFreeWarnPercent) "$name at least $($cfg.diskFreeWarnPercent)% free ($([int]($v.SizeRemaining / 1GB)) of $([int]($v.Size / 1GB)) GB free, $pct%)" -Else $else
    if ($admin) {
        $dirty = (Invoke-RbNative 'fsutil.exe' @('dirty', 'query', "$($v.DriveLetter):")).Output -join ' '
        Write-RbCheck ($dirty -match 'NOT Dirty') "$name file system not marked dirty" -Else 'warn' -Now 'dirty: Windows will check it at the next restart'
    }
    else { Write-RbItem 'skipped' "$name file system not marked dirty (needs administrator: sudo pc-disk)" }
}

# --- Drives -----------------------------------------------------------------------------------
foreach ($d in @(Get-PhysicalDisk)) {
    $name = "Drive $($d.FriendlyName)"
    Write-RbCheck ("$($d.HealthStatus)" -eq 'Healthy' -and "$($d.OperationalStatus)" -eq 'OK') "$name healthy" -Now "$($d.HealthStatus), $($d.OperationalStatus)"
    if (-not $admin) { Write-RbItem 'skipped' "$name wear, temperature and errors (needs administrator: sudo pc-disk)"; continue }
    $c = $d | Get-StorageReliabilityCounter
    if ($null -ne $c.Wear) { Write-RbCheck ($c.Wear -le $cfg.ssdWearWarnPercent) "$name wear $($c.Wear)% of its rated life (warns above $($cfg.ssdWearWarnPercent)%)" -Else 'warn' }
    if ($c.Temperature) { Write-RbCheck ($c.Temperature -le $cfg.ssdTempWarnC) "$name temperature $($c.Temperature) C (warns above $($cfg.ssdTempWarnC))" -Else 'warn' }
    $bad = [int64]$c.ReadErrorsUncorrected + [int64]$c.WriteErrorsUncorrected
    Write-RbCheck ($bad -eq 0) "$name has no uncorrected read or write errors" -Now "$bad"
}

$trim = (Invoke-RbNative 'fsutil.exe' @('behavior', 'query', 'DisableDeleteNotify')).Output -join ' '
Write-RbCheck ($trim -match 'NTFS DisableDeleteNotify = 0') 'TRIM on for NTFS' -Else 'warn'

# --- Ubuntu's disk file -----------------------------------------------------------------------
$lxss = Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -ErrorAction SilentlyContinue |
    ForEach-Object { Get-ItemProperty -Path $_.PSPath } | Where-Object { $_.DistributionName -eq $RbDistro } | Select-Object -First 1
$vhdx = $null
if ($lxss) { $vhdx = Get-Item -LiteralPath (Join-Path ($lxss.BasePath -replace '^\\\\\?\\', '') 'ext4.vhdx') -ErrorAction SilentlyContinue }
if (-not $vhdx) { Write-RbItem 'info' "$RbDistro has no disk file (not installed?)" }
elseif (Test-RbDistroRunning) {
    $fileGB = [Math]::Round($vhdx.Length / 1GB, 1)
    $df = (Invoke-RbNative 'wsl.exe' @('-d', $RbDistro, '--exec', 'df', '-B1', '--output=used', '/')).Output | Where-Object { $_ -match '^\s*\d+\s*$' } | Select-Object -First 1
    $usedGB = [Math]::Round([double]$df / 1GB, 1)
    Write-RbCheck (($fileGB - $usedGB) -le $cfg.wslSlackWarnGB) "Ubuntu's disk file is $fileGB GB; Ubuntu uses $usedGB GB inside (warns when the file is $($cfg.wslSlackWarnGB) GB larger)" -Else 'warn'
}
else { Write-RbItem 'info' "Ubuntu's disk file is $([Math]::Round($vhdx.Length / 1GB, 1)) GB (Ubuntu is not running: not compared with what it uses)" }

# --- Where the space goes ---------------------------------------------------------------------
$places = @(
    @($env:TEMP, 'your temp files'),
    @((Join-Path $env:SystemRoot 'Temp'), 'Windows temp files'),
    @((Join-Path $env:SystemRoot 'SoftwareDistribution\Download'), 'Windows Update downloads (Windows clears them)'),
    @((Join-Path $env:SystemDrive 'Windows.old'), 'Windows.old, the previous Windows (Settings > System > Storage > Cleanup recommendations)'),
    @((Join-Path $HOME 'Downloads'), 'Downloads')
)
foreach ($p in $places) {
    $mb = Get-RbFolderMB -Path $p[0]
    if ($mb -gt 0) { Write-RbItem 'info' "$mb MB in $($p[1])" }
}

if (Get-RbFailedCount) { exit 1 }
