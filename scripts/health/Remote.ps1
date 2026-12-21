<#
.SYNOPSIS
    Health check Remote (pc-remote): can the laptop still be reached over Tailscale, and will it stay reachable?

.DESCRIPTION
    Checks only; changes nothing. Exit code 1 if any line is [failed].

      - Tailscale: signed in and online, no health warnings, key not about to expire
      - services Tailscale, sshd and RustDesk running and automatic
      - sshd listening on 22, RustDesk on 21118
      - Ubuntu running (task Start Ubuntu) and its sshd active (port 2222)
      - power: on AC power; on AC the laptop never sleeps and the lid does nothing
      - clock: within clockOffsetWarnSeconds of internet time (w32tm asks time.windows.com
        once; a clock far off breaks Tailscale, SSH and HTTPS)

    Ubuntu is only looked into when it already runs: asking a stopped distro would start it.
    That the firewall rules allow the tailnet only is checked by steps Ssh and Harden (pc-drift).

    Config:  config/health/settings.json (tailscaleKeyWarnDays, clockOffsetWarnSeconds)
    Needs:   nothing
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md; fixes are in remote-access.md, ssh.md and wsl-vista.md

.EXAMPLE
    pc-remote
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$cfg = Get-RbHealthSettings

# --- Tailscale --------------------------------------------------------------------------------
$j = $null
if (Get-Command tailscale -ErrorAction SilentlyContinue) {
    $ts = Invoke-RbNative 'tailscale' @('status', '--json')
    if ($ts.ExitCode -eq 0) { $j = ($ts.Output -join "`n") | ConvertFrom-Json }
}
$state = 'not installed or not answering'
if ($j) { $state = [string]$j.BackendState }
Write-RbCheck ($j -and $j.BackendState -eq 'Running' -and $j.Self.Online) 'Tailscale signed in and online' -Now $state
if ($j) {
    $health = @($j.Health | Where-Object { $_ })
    Write-RbCheck ($health.Count -eq 0) 'Tailscale reports no health warnings' -Else 'warn' -Now ($health -join '; ')
    if ($j.Self.KeyExpiry) {
        $left = [int]([datetime]$j.Self.KeyExpiry - (Get-Date)).TotalDays
        Write-RbCheck ($left -gt $cfg.tailscaleKeyWarnDays) "Tailscale key valid for more than $($cfg.tailscaleKeyWarnDays) days ($left left; turn key expiry off in the admin console, remote-access.md)" -Else 'warn'
    }
    else { Write-RbItem 'ok' 'Tailscale key does not expire' }
}

# --- Services and ports -----------------------------------------------------------------------
foreach ($name in 'Tailscale', 'sshd', 'RustDesk') {
    $s = Get-Service -Name $name -ErrorAction SilentlyContinue
    $now = 'not installed'
    if ($s) { $now = "$($s.Status), $($s.StartType)" }
    Write-RbCheck ($s -and $s.Status -eq 'Running' -and $s.StartType -eq 'Automatic') "Service $name running, starts automatically" -Now $now
}
$ports = @(Get-NetTCPConnection -State Listen | ForEach-Object { $_.LocalPort })
Write-RbCheck ($ports -contains 22) 'Windows sshd listening on port 22'
Write-RbCheck ($ports -contains 21118) 'RustDesk listening on port 21118 (direct IP access)'

# --- Ubuntu -----------------------------------------------------------------------------------
$task = Get-ScheduledTask -TaskName 'Start Ubuntu' -ErrorAction SilentlyContinue
Write-RbCheck ([bool]$task) 'Task Start Ubuntu exists (step Wsl)'
$up = Test-RbDistroRunning
Write-RbCheck $up "$RbDistro running (after a restart: sign in once, wsl-vista.md)"
if ($up) {
    $r = Invoke-RbNative 'wsl.exe' @('-d', $RbDistro, '--exec', 'systemctl', 'is-active', 'ssh')
    Write-RbCheck (($r.Output -join '') -match '^active') 'Ubuntu sshd active (port 2222)' -Now ($r.Output -join ' ')
}
else { Write-RbItem 'skipped' 'Ubuntu sshd active (Ubuntu is not running)' }

# --- Power ------------------------------------------------------------------------------------
function Get-AcPowerIndex([string]$Group, [string]$Setting) {
    # The active power plan's value for a setting on AC power, or $null (/qh also shows hidden settings: the lid).
    $out = (Invoke-RbNative 'powercfg.exe' @('/qh', 'SCHEME_CURRENT', $Group, $Setting)).Output -join "`n"
    if ($out -match 'Current AC Power Setting Index:\s*0x([0-9a-fA-F]+)') { return [Convert]::ToInt32($Matches[1], 16) }
    return $null
}
$battery = @(Get-CimInstance Win32_Battery)
if ($battery.Count) { Write-RbCheck ($battery[0].BatteryStatus -notin @(1, 4, 5)) 'On AC power' -Else 'warn' -Now "on battery, $($battery[0].EstimatedChargeRemaining)%" }
$sleep = Get-AcPowerIndex 'SUB_SLEEP' 'STANDBYIDLE'
Write-RbCheck ($sleep -eq 0) 'On AC power the laptop never sleeps (HRD-P13)' -Now "$sleep seconds"
$lid = Get-AcPowerIndex 'SUB_BUTTONS' 'LIDACTION'
Write-RbCheck ($lid -eq 0) 'On AC power closing the lid does nothing (HRD-P12)' -Now "action $lid"

# --- Clock ------------------------------------------------------------------------------------
# One NTP sample, read only; works in a normal window and with the Windows Time service stopped.
$w = (Invoke-RbNative 'w32tm.exe' @('/stripchart', '/computer:time.windows.com', '/samples:1', '/dataonly')).Output -join ' '
if ($w -match ',\s*([+-]\d+\.\d+)s') {
    $off = [Math]::Round([Math]::Abs([double]$Matches[1]), 1)
    Write-RbCheck ($off -le $cfg.clockOffsetWarnSeconds) "Clock within $($cfg.clockOffsetWarnSeconds) seconds of internet time (off by $off)" -Else 'warn'
}
else { Write-RbItem 'skipped' "Clock within $($cfg.clockOffsetWarnSeconds) seconds of internet time (time.windows.com did not answer)" }

if (Get-RbFailedCount) { exit 1 }
