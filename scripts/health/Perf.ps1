<#
.SYNOPSIS
    Health check Perf (pc-perf): is the laptop under pressure right now, and is the battery worn?

.DESCRIPTION
    Checks only; changes nothing (it writes one temp file for the battery report and deletes
    it). Exit code 1 if any line is [failed]; these are all [warn] or [info].

      - uptime ([warn] past uptimeWarnDays: update restarts aren't happening)
      - memory in use, and committed memory against its limit
      - processor load, averaged over three seconds
      - the five programs using the most memory, and the most processor, right now ([info];
        vmmemWSL is Ubuntu)
      - battery: what a full charge holds against the design capacity
      - the last start-up's duration (admin: Windows' own measurement)

    Config:  config/health/settings.json (uptimeWarnDays, memoryWarnPercent, cpuWarnPercent,
             batteryMinPercent, bootWarnSeconds)
    Needs:   nothing; administrator for the start-up duration
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-perf
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$cfg = Get-RbHealthSettings

# --- Uptime and memory ------------------------------------------------------------------------
$os = Get-CimInstance Win32_OperatingSystem
$up = [int]((Get-Date) - $os.LastBootUpTime).TotalDays
Write-RbCheck ($up -le $cfg.uptimeWarnDays) "Restarted in the last $($cfg.uptimeWarnDays) days (up $up days, since $($os.LastBootUpTime.ToString('yyyy-MM-dd HH:mm')))" -Else 'warn'

$memPct = [int](100 * ($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize)
Write-RbCheck ($memPct -le $cfg.memoryWarnPercent) "Memory in use: $memPct% of $([int]($os.TotalVisibleMemorySize / 1MB)) GB (warns above $($cfg.memoryWarnPercent)%)" -Else 'warn'
$commitPct = [int](100 * ($os.TotalVirtualMemorySize - $os.FreeVirtualMemory) / $os.TotalVirtualMemorySize)
Write-RbCheck ($commitPct -le $cfg.memoryWarnPercent) "Committed memory: $commitPct% of its limit (warns above $($cfg.memoryWarnPercent)%)" -Else 'warn'

# --- Processor: three one-second samples ------------------------------------------------------
$cores = [Environment]::ProcessorCount
$samples = @((Get-Counter -Counter '\Processor(_Total)\% Processor Time', '\Process(*)\% Processor Time' -SampleInterval 1 -MaxSamples 3 -ErrorAction SilentlyContinue).CounterSamples)
$total = @($samples | Where-Object { $_.Path -like '*\processor(_total)\*' } | Measure-Object -Property CookedValue -Average).Average
$cpu = [int][Math]::Round([double]$total)
Write-RbCheck ($cpu -le $cfg.cpuWarnPercent) "Processor load: $cpu% over three seconds (warns above $($cfg.cpuWarnPercent)%)" -Else 'warn'

$byMem = Get-Process | Group-Object ProcessName | ForEach-Object { [pscustomobject]@{ Name = $_.Name; MB = [int](($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB) } } |
    Sort-Object MB -Descending | Select-Object -First 5
Write-RbItem 'info' "Most memory: $(@($byMem | ForEach-Object { "$($_.Name) $($_.MB) MB" }) -join ', ')"

# Process samples are per instance (chrome, chrome#1...) and per core: add up per program.
$byCpu = $samples | Where-Object { $_.Path -like '*\process(*' -and $_.InstanceName -notin @('_total', 'idle') } |
    Group-Object { $_.InstanceName -replace '#\d+$', '' } |
    ForEach-Object { [pscustomobject]@{ Name = $_.Name; Pct = [Math]::Round(($_.Group | Measure-Object CookedValue -Sum).Sum / 3 / $cores, 1) } } |
    Where-Object { $_.Pct -ge 0.5 } | Sort-Object Pct -Descending | Select-Object -First 5
if (@($byCpu).Count) { Write-RbItem 'info' "Most processor: $(@($byCpu | ForEach-Object { "$($_.Name) $($_.Pct)%" }) -join ', ')" }

# --- Battery: Windows' battery report ---------------------------------------------------------
$report = Join-Path ([System.IO.Path]::GetTempPath()) ('rb-battery-' + [guid]::NewGuid().ToString('N') + '.xml')
try {
    $null = Invoke-RbNative 'powercfg.exe' @('/batteryreport', '/xml', '/output', $report)
    $battery = $null
    if (Test-Path -LiteralPath $report) { $battery = @(([xml][System.IO.File]::ReadAllText($report)).BatteryReport.Batteries.Battery)[0] }
    if ($battery -and [double]$battery.DesignCapacity -gt 0) {
        $health = [int](100 * [double]$battery.FullChargeCapacity / [double]$battery.DesignCapacity)
        Write-RbCheck ($health -ge $cfg.batteryMinPercent) "Battery holds $health% of its design capacity ($($battery.FullChargeCapacity) of $($battery.DesignCapacity) mWh; warns below $($cfg.batteryMinPercent)%)" -Else 'warn'
    }
    else { Write-RbItem 'info' 'No battery reported' }
}
finally { Remove-Item -LiteralPath $report -Force -ErrorAction SilentlyContinue }

# --- Last start-up (Diagnostics-Performance event 100; only administrators can read that log) --
if (Test-RbAdmin) {
    $boot = Get-RbEvents @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 }
    if ($boot.Count) {
        $ms = (([xml]$boot[0].ToXml()).Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' }).'#text'
        $sec = [int]([double]$ms / 1000)
        Write-RbCheck ($sec -le $cfg.bootWarnSeconds) "Last measured start-up took $sec seconds, on $($boot[0].TimeCreated.ToString('yyyy-MM-dd')) (warns above $($cfg.bootWarnSeconds))" -Else 'warn'
    }
    else { Write-RbItem 'info' 'Windows has not measured a start-up yet' }
}
else { Write-RbItem 'skipped' 'Last start-up duration (needs administrator: sudo pc-perf)' }

if (Get-RbFailedCount) { exit 1 }
