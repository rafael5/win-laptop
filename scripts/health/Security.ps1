<#
.SYNOPSIS
    Health check Security (pc-security): is the laptop's protection on and has anything tripped it?

.DESCRIPTION
    Checks only; changes nothing. Lines are [ok], [warn] (look at it), [failed] (fix it),
    [info], or [skipped] (needs an administrator window). Exit code 1 if any line is [failed].

      - Defender: antivirus and real-time protection, Tamper Protection, signature age,
        last quick scan, detections in the last days
      - Firewall on for all three profiles; every network except Tailscale is Public
      - Secure Boot, BitLocker on C:, TPM (admin)
      - Attack surface reduction: what the rules blocked or audited, one line per rule
        (docs/runbooks/hardening.md)
      - Failed sign-ins: SSH, and Windows (admin: the Security log)

    The settings themselves (UAC, policies, ASR rule modes, services) are step Harden's:
    pc-drift checks those.

    Config:  config/health/settings.json (eventDays, signatureMaxAgeDays, quickScanMaxAgeDays,
             failedSignInsWarn)
    Needs:   nothing; administrator for the TPM and Windows sign-in lines
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/health.md

.EXAMPLE
    pc-security
#>
#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$cfg = Get-RbHealthSettings
$admin = Test-RbAdmin
$days = [int]$cfg.eventDays
$since = (Get-Date).AddDays(-$days)
$defenderLog = 'Microsoft-Windows-Windows Defender/Operational'

# --- Defender ---------------------------------------------------------------------------------
$mp = Get-MpComputerStatus
$on = $mp.AMServiceEnabled -and $mp.AntivirusEnabled -and $mp.RealTimeProtectionEnabled -and $mp.BehaviorMonitorEnabled -and $mp.IoavProtectionEnabled
Write-RbCheck $on 'Defender antivirus and real-time protection on'
Write-RbCheck $mp.IsTamperProtected 'Defender Tamper Protection on'
Write-RbCheck ($mp.AntivirusSignatureAge -le $cfg.signatureMaxAgeDays) "Defender signatures at most $($cfg.signatureMaxAgeDays) days old" -Now "$($mp.AntivirusSignatureAge) days"
$scanAge = "$($mp.QuickScanAge) days ago"
if ($mp.QuickScanAge -gt 100000) { $scanAge = 'never' }
Write-RbCheck ($mp.QuickScanAge -le $cfg.quickScanMaxAgeDays) "Defender quick scan in the last $($cfg.quickScanMaxAgeDays) days" -Else 'warn' -Now $scanAge
$found = Get-RbEvents @{ LogName = $defenderLog; Id = 1116; StartTime = $since }
Write-RbCheck ($found.Count -eq 0) "Defender found no malware in $days days" -Else 'warn' -Now "$($found.Count) detections; see Windows Security > Protection history"

# --- Firewall and network ---------------------------------------------------------------------
$off = @(Get-NetFirewallProfile | Where-Object { "$($_.Enabled)" -ne 'True' } | ForEach-Object { $_.Name })
Write-RbCheck ($off.Count -eq 0) 'Firewall on for domain, private and public networks' -Now "off: $($off -join ', ')"
$open = @(Get-NetConnectionProfile | Where-Object { $_.InterfaceAlias -ne 'Tailscale' -and "$($_.NetworkCategory)" -ne 'Public' } | ForEach-Object { "$($_.Name) is $($_.NetworkCategory)" })
Write-RbCheck ($open.Count -eq 0) 'Every network except Tailscale is Public (the stricter firewall profile)' -Else 'warn' -Now ($open -join ', ')

# --- Platform ---------------------------------------------------------------------------------
$sb = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction SilentlyContinue
Write-RbCheck ($sb -and $sb.UEFISecureBootEnabled -eq 1) 'Secure Boot on'

# BitLocker without admin: the shell's volume property (1 on, 2 off, 3 encrypting, 5 suspended).
$bl = (New-Object -ComObject Shell.Application).NameSpace('C:').Self.ExtendedProperty('System.Volume.BitLockerProtection')
$blNames = @{ 1 = 'on'; 2 = 'off'; 3 = 'encrypting'; 4 = 'decrypting'; 5 = 'suspended' }
$blNow = "state $bl"
if ($blNames.ContainsKey([int]$bl)) { $blNow = $blNames[[int]$bl] }
Write-RbCheck ($bl -eq 1) 'BitLocker protects C:' -Else 'warn' -Now $blNow

if ($admin) {
    $tpm = Get-Tpm
    Write-RbCheck ($tpm.TpmPresent -and $tpm.TpmReady) 'TPM present and ready'
}
else { Write-RbItem 'skipped' 'TPM present and ready (needs administrator: sudo pc-security)' }

# --- Attack surface reduction: 1121 blocked, 1122 audited --------------------------------------
# One line per rule and outcome, so a new toolkit version in a new folder joins its rule's line
# instead of adding lines. Rule names come from the hardening settings file.
# In these events 'Path' is the program that was stopped and 'Process Name' what it reached for.
$asr = Get-RbEvents @{ LogName = $defenderLog; Id = 1121, 1122; StartTime = $since }
$ruleNames = @{}
foreach ($s in (ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText((Get-RbConfigPath 'hardening\settings.json'))))) {
    if ($s.id -like 'HRD-A*') { $ruleNames["$($s.name)".ToLower()] = "$($s.id) ($($s.setting -replace '^ASR \w+: ', ''))" }
}
$hits = foreach ($e in $asr) {
    $kind = 'audited'
    if ($e.Id -eq 1121) { $kind = 'blocked' }
    $rule = '?'; $proc = '?'; $path = '?'
    if ($e.Message -match '(?m)^\s*ID:\s*(\S+)') { $rule = $Matches[1].ToLower() }
    if ($e.Message -match '(?m)^\s*Process Name:\s*(.+?)\s*$') { $proc = $Matches[1] }
    if ($e.Message -match '(?m)^\s*Path:\s*(.+?)\s*$') { $path = $Matches[1] }
    [pscustomobject]@{ Key = "$kind $rule"; Kind = $kind; Rule = $rule; Path = $path; Proc = $proc }
}
if (@($hits).Count -eq 0) { Write-RbItem 'info' "Attack surface reduction: nothing blocked or audited in $days days" }
foreach ($g in @($hits | Group-Object Key | Sort-Object Name)) {
    $first = $g.Group[0]   # events come newest first
    $rule = $first.Rule
    if ($ruleNames.ContainsKey($rule)) { $rule = $ruleNames[$rule] }
    $programs = (@($g.Group | ForEach-Object { Split-Path -Leaf $_.Path }) | Sort-Object -Unique) -join ', '
    $targets = (@($g.Group | ForEach-Object { Split-Path -Leaf $_.Proc }) | Sort-Object -Unique) -join ', '
    $folders = @($g.Group | ForEach-Object { Split-Path -Parent $_.Path } | Sort-Object -Unique)
    $where = "in $(Split-Path -Parent $first.Path)"
    if ($folders.Count -gt 1) { $where = "$($folders.Count) folders, latest $(Split-Path -Parent $first.Path)" }
    Write-RbItem 'info' "Attack surface reduction, $($g.Count)x $($first.Kind) by rule $rule`: $programs -> $targets ($where)"
}

# --- Failed sign-ins --------------------------------------------------------------------------
$max = [int]$cfg.failedSignInsWarn
$sshAll = Get-RbEvents @{ LogName = 'OpenSSH/Operational'; StartTime = $since }
$ssh = @($sshAll | Where-Object { $_.Message -match 'Failed|Invalid user' })
Write-RbCheck ($ssh.Count -le $max) "Failed SSH sign-ins in $days days: $($ssh.Count) (warns above $max)" -Else 'warn'
if ($admin) {
    $win = Get-RbEvents @{ LogName = 'Security'; Id = 4625; StartTime = $since }
    Write-RbCheck ($win.Count -le $max) "Failed Windows sign-ins in $days days: $($win.Count) (warns above $max)" -Else 'warn'
}
else { Write-RbItem 'skipped' 'Failed Windows sign-ins (needs administrator: sudo pc-security)' }

if (Get-RbFailedCount) { exit 1 }
