<#
.SYNOPSIS
    Health check Exposure (pc-exposure): anything listening, starting or holding admin rights that the repo doesn't list?

.DESCRIPTION
    Checks only; changes nothing. Compares what is on the laptop with the expected lists in
    config/health/settings.json and reports whatever is not on them:

      - members of Administrators, and enabled user accounts         [failed] if unexpected
      - programs listening for connections (TCP, not loopback)       [warn]
      - programs that start at sign-in (Run keys, Startup folders)   [warn]
      - scheduled tasks outside \Microsoft\                          [warn]
      - services that run from outside the Windows folder            [warn]

    An unexpected line after installing an app is normal: add it to the list with a "what"
    (docs/runbooks/health.md). One you can't explain is the reason this check exists.
    Exit code 1 if any line is [failed].

    Not covered: tasks under \Microsoft\ and services inside the Windows folder (hundreds,
    and Windows updates change them), drivers, and what a startup entry's command is (driver
    updates change the paths), so this catches the ordinary ways software adds itself, not
    someone hiding on purpose.

    Config:  config/health/settings.json (administrators, enabledUsers, listeners, startup,
             tasks, services)
    Needs:   nothing
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-exposure
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$cfg = Get-RbHealthSettings

function Show-Unexpected([string]$What, [string[]]$Found, [object[]]$Expected, [string]$Else = 'warn') {
    # One [ok] line when everything found is expected, otherwise one line per unexpected item.
    $extra = Get-RbUnexpected -Found $Found -Expected $Expected
    if ($extra.Count -eq 0) { Write-RbCheck $true "$What`: all $(@($Found).Count) are expected" }
    foreach ($x in $extra) { Write-RbCheck $false "$What`: not expected: $x" -Else $Else }
}

# --- Accounts ---------------------------------------------------------------------------------
$admins = @(Get-LocalGroupMember -Group 'Administrators' | ForEach-Object { ($_.Name -split '\\')[-1] })
Show-Unexpected 'Administrators' $admins $cfg.administrators -Else 'failed'
$users = @(Get-LocalUser | Where-Object { $_.Enabled } | ForEach-Object { $_.Name })
Show-Unexpected 'Enabled user accounts' $users $cfg.enabledUsers -Else 'failed'

# --- Listening programs: "port process" -------------------------------------------------------
$listeners = @(Get-NetTCPConnection -State Listen | Where-Object { $_.LocalAddress -notmatch '^(127\.|::1$)' } | ForEach-Object {
        $name = '?'
        $p = Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue
        if ($p) { $name = $p.ProcessName }
        "$($_.LocalPort) $name"
    } | Sort-Object -Unique)
Show-Unexpected 'Listening programs' $listeners $cfg.listeners

# --- Starts at sign-in ------------------------------------------------------------------------
$runKeys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
$startup = @(foreach ($k in $runKeys) {
        $key = Get-Item -Path $k -ErrorAction SilentlyContinue
        if ($key) { foreach ($n in $key.GetValueNames()) { if ($n) { "Run: $n" } } }
    })
$folders = (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup'), (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup')
$startup += @(Get-ChildItem -Path $folders -ErrorAction SilentlyContinue | ForEach-Object { "Startup: $($_.Name)" })
Show-Unexpected 'Starts at sign-in' $startup $cfg.startup

# --- Scheduled tasks and services -------------------------------------------------------------
$tasks = @(Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' } | ForEach-Object { "$($_.TaskPath)$($_.TaskName)" })
Show-Unexpected 'Scheduled tasks outside \Microsoft\' $tasks $cfg.tasks

$services = @(Get-CimInstance Win32_Service | Where-Object {
        $_.StartMode -ne 'Disabled' -and $_.PathName -and $_.PathName -notmatch '\\Windows\\(system32|SysWOW64|servicing|Microsoft\.NET)\\'
    } | ForEach-Object { $_.Name })
Show-Unexpected 'Services outside the Windows folder' $services $cfg.services

if (Get-RbFailedCount) { exit 1 }
