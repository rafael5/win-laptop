<#
.SYNOPSIS
    Health check Events (pc-events): what went wrong in the last days, from the Windows event logs.

.DESCRIPTION
    Checks only; changes nothing. Exit code 1 if any line is [failed].

      - blue screens                                   [failed]
      - disk and file system errors                    [failed]
      - hardware errors (WHEA): uncorrected            [failed]; corrected [warn]
      - shutdowns without a clean stop (power cut, hang, held power button)   [warn]
      - services that stopped unexpectedly or failed to start                  [warn]
      - program crashes and hangs, by program                                  [warn] above a count
      - Windows' reliability index (1 to 10)                                   [warn] below a level
      - the other sources of errors in the System log, most frequent first     [info]

    To read the events behind a line: Event Viewer, or
    Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddDays(-7) }

    Config:  config/health/settings.json (eventDays, appCrashesWarn, stabilityMin)
    Needs:   nothing
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-events
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$cfg = Get-RbHealthSettings
$days = [int]$cfg.eventDays
$since = (Get-Date).AddDays(-$days)

# One read of the System log: critical (1), error (2) and warning (3) events.
$sys = Get-RbEvents @{ LogName = 'System'; Level = 1, 2, 3; StartTime = $since }
$errors = @($sys | Where-Object { $_.Level -le 2 })

$bsod = @($errors | Where-Object { $_.ProviderName -eq 'Microsoft-Windows-WER-SystemErrorReporting' -and $_.Id -eq 1001 })
Write-RbCheck ($bsod.Count -eq 0) "No blue screens in $days days" -Now "$($bsod.Count)"

$storageSources = 'disk', 'Ntfs', 'Microsoft-Windows-Ntfs', 'stornvme', 'storahci', 'volmgr'
$storage = @($errors | Where-Object { $storageSources -contains $_.ProviderName })
Write-RbCheck ($storage.Count -eq 0) "No disk or file system errors in $days days" -Now "$($storage.Count), from $(@($storage | ForEach-Object { $_.ProviderName } | Sort-Object -Unique) -join ', ')"

$whea = @($sys | Where-Object { $_.ProviderName -eq 'Microsoft-Windows-WHEA-Logger' })
$wheaBad = @($whea | Where-Object { $_.Level -le 2 })
Write-RbCheck ($wheaBad.Count -eq 0) "No uncorrected hardware errors in $days days" -Now "$($wheaBad.Count)"
Write-RbCheck (($whea.Count - $wheaBad.Count) -eq 0) "No corrected hardware errors in $days days" -Else 'warn' -Now "$($whea.Count - $wheaBad.Count)"

$dirty = @($errors | Where-Object { $_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' -and $_.Id -eq 41 })
Write-RbCheck ($dirty.Count -eq 0) "Every shutdown in $days days was clean" -Else 'warn' -Now "$($dirty.Count) without a clean stop, last $(@($dirty | ForEach-Object { $_.TimeCreated.ToString('yyyy-MM-dd HH:mm') })[0])"

$svc = @($errors | Where-Object { $_.ProviderName -eq 'Service Control Manager' -and $_.Id -in @(7000, 7001, 7009, 7011, 7023, 7024, 7031, 7034) })
# The service's name is the first value of the event, or the second after a timeout (7009, 7011).
$svcNames = @($svc | ForEach-Object { [string]$_.Properties[[int]($_.Id -in @(7009, 7011))].Value } | Group-Object | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) ($($_.Count))" })
Write-RbCheck ($svc.Count -eq 0) "No service failures in $days days" -Else 'warn' -Now ($svcNames -join ', ')

# Program crashes (1000) and hangs (1002) from the Application log.
$appAll = Get-RbEvents @{ LogName = 'Application'; Id = 1000, 1002; Level = 2; StartTime = $since }
$app = @($appAll | Where-Object { $_.ProviderName -in @('Application Error', 'Application Hang') })
$appNames = @($app | ForEach-Object { [string]$_.Properties[0].Value } | Group-Object | Sort-Object Count -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Name) ($($_.Count))" })
$appText = "Program crashes and hangs in $days days: $($app.Count) (warns above $($cfg.appCrashesWarn))"
if ($app.Count) { $appText += ": $($appNames -join ', ')" }
Write-RbCheck ($app.Count -le $cfg.appCrashesWarn) $appText -Else 'warn'

$rel = Get-CimInstance Win32_ReliabilityStabilityMetrics -ErrorAction SilentlyContinue | Sort-Object TimeGenerated -Descending | Select-Object -First 1
if ($rel) {
    $index = [Math]::Round([double]$rel.SystemStabilityIndex, 1)
    Write-RbCheck ($index -ge $cfg.stabilityMin) "Windows reliability index $index of 10 (warns below $($cfg.stabilityMin))" -Else 'warn'
}
else { Write-RbItem 'info' 'Windows reliability index not available yet' }

# Everything else that logged errors, so a new source is noticed.
$shown = @($bsod) + $storage + $wheaBad + $dirty + $svc
$rest = @($errors | Where-Object { $shown -notcontains $_ } | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 5)
foreach ($g in $rest) { Write-RbItem 'info' "System log errors from $($g.Name): $($g.Count)" }

if (Get-RbFailedCount) { exit 1 }
