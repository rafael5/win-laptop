<#
.SYNOPSIS
    Step Ssh: SSH from the tailnet into the laptop. Windows sshd on port 22, Ubuntu sshd on 2222.

.DESCRIPTION
    Checks, and with -Apply sets up:

      Windows
        - Tailscale signed in (checked only: signing in is by hand, docs/runbooks/remote-access.md)
        - the OpenSSH Server capability, service sshd running and automatic
        - C:\ProgramData\ssh\sshd_config            from config/ssh/sshd_config
        - ...\administrators_authorized_keys         from config/ssh/authorized_keys
          (rafael is an administrator, so Windows sshd reads his keys from here, not ~\.ssh;
          it ignores the file unless only Administrators and SYSTEM can change it)
        - SSH sessions open in PowerShell 7, C:\Program Files\PowerShell\7\pwsh.exe (the .msi
          that step Apps installs; decision 0019). If it is missing, Windows PowerShell 5.1:
          the Store (MSIX) package's pwsh fails over SSH
        - firewall rule OpenSSH-Server-In-TCP: port 22 from Tailscale addresses only
      Ubuntu (scripts/steps/ssh-ubuntu.sh, run as root)
        - openssh-server on port 2222, keys from config/ssh/authorized_keys
        - Hyper-V firewall rule WSL-SSH-2222: port 2222 from Tailscale addresses only

    Config: config/ssh/sshd_config, config/ssh/sshd-wsl.conf, config/ssh/authorized_keys
    Needs:  administrator; Ubuntu set up (step Wsl); Tailscale signed in.
    Spec:   docs/specs/rebuild-module.md, docs/specs/dev-environment-spec.md (Phase 4)
    Runbook: docs/runbooks/ssh.md

    Lessons from the first run (2026-12-13), built in here:
      - Only Tailscale addresses may connect, IPv4 and IPv6: a Tailscale name can resolve to
        either.
      - The address limit lives in the firewall only. Windows sshd refused
        'AllowUsers rafael@100.64.0.0/10' even from a Tailscale address.
      - Ubuntu shares the laptop's ports (mirrored networking); see ssh-ubuntu.sh for why
        its sshd uses 2222 and how the install avoids port 22.
      - From minty use the Tailscale name (dell-win11.<tailnet>.ts.net). The bare name can
        resolve to the home Wi-Fi address, which the firewall drops, so ssh just hangs.
      - Ubuntu's sshd only answers while Ubuntu runs: the Wsl step's 'Start Ubuntu' task
        keeps it running from sign-in (not from boot: decision 0010; sign in after a restart;
        a Windows Update restart signs in by itself, docs/runbooks/updates.md).

.EXAMPLE
    .\scripts\steps\Ssh.ps1            # check
    .\scripts\steps\Ssh.ps1 -Apply     # set up (admin)
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
if ($Apply) { Assert-RbAdmin }

function Test-FileText([string]$Path, [string]$Want) {
    # True when a file exists and holds exactly $Want (line endings ignored).
    return (Test-Path -LiteralPath $Path) -and ((Read-RbText $Path) -eq $Want)
}

# --- Inputs from the repo ---------------------------------------------------------------------
$keysFile = Get-RbConfigPath 'ssh\authorized_keys'
if (-not ((Test-Path -LiteralPath $keysFile) -and ((Read-RbText $keysFile) -match 'ssh-'))) {
    throw 'config/ssh/authorized_keys has no public key: add the key of each machine that may connect, one line each (docs/runbooks/ssh.md, section 1).'
}
$keys = Read-RbText $keysFile
$winConf = Read-RbText (Get-RbConfigPath 'ssh\sshd_config')
$wslConf = Read-RbText (Get-RbConfigPath 'ssh\sshd-wsl.conf')

$sshDir = Join-Path $env:ProgramData 'ssh'
$adminKeys = Join-Path $sshDir 'administrators_authorized_keys'
# SSH shell: PowerShell 7 from its .msi if installed (decision 0019), else Windows PowerShell 5.1.
$shellPath = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
$shellName = 'PowerShell 7'
if (-not (Test-Path -LiteralPath $shellPath)) {
    $shellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $shellName = 'Windows PowerShell 5.1 (PowerShell 7 .msi not installed: run step Apps)'
}
$shell = [pscustomobject]@{ kind = 'registry'; path = 'HKLM\SOFTWARE\OpenSSH'; name = 'DefaultShell'; type = 'String'; value = $shellPath }
$utf8 = New-Object System.Text.UTF8Encoding $false

# --- Check ------------------------------------------------------------------------------------
# Tailscale: signed in, and its DNS name (what minty should connect to).
$tsName = $null
$ts = $null
if (Get-Command tailscale -ErrorAction SilentlyContinue) { $ts = Invoke-RbNative 'tailscale' @('status', '--json') }
if ($ts -and $ts.ExitCode -eq 0) {
    $j = ($ts.Output -join "`n") | ConvertFrom-Json
    if ($j.BackendState -eq 'Running') { $tsName = ([string]$j.Self.DNSName).TrimEnd('.') }
}

$hasServer = Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\OpenSSH\sshd.exe')
$confOk = Test-FileText (Join-Path $sshDir 'sshd_config') $winConf
$keysOk = Test-FileText $adminKeys $keys
$shellOk = Test-RbSettingMatch -Desired $shell.value -Current (Get-RbSettingValue $shell) -Type 'String'
$svc = Get-Service sshd -ErrorAction SilentlyContinue
$svcOk = [bool]($svc -and $svc.Status -eq 'Running' -and $svc.StartType -eq 'Automatic')
$rule = Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue
$ruleOk = [bool]($rule -and (Test-RbTailnet ($rule | Get-NetFirewallAddressFilter).RemoteAddress))
$hvRule = Get-NetFirewallHyperVRule -Name 'WSL-SSH-2222' -ErrorAction SilentlyContinue
$hvOk = [bool]($hvRule -and (Test-RbTailnet $hvRule.RemoteAddresses))

# Ubuntu: ssh-ubuntu.sh check prints pkg=, conf=, keys=, svc= lines.
$ubuntuScript = Read-RbText (Join-Path $PSScriptRoot 'ssh-ubuntu.sh')
$ubuntuArgs = @((ConvertTo-RbBase64 $wslConf), (ConvertTo-RbBase64 $keys), $RbLinuxUser)
$state = @{}
foreach ($line in (Invoke-RbWslRoot -Script $ubuntuScript -Arguments (@('check') + $ubuntuArgs)).Output) {
    $kv = "$line".Split('=', 2)
    if ($kv.Count -eq 2) { $state[$kv[0].Trim()] = $kv[1].Trim() }
}
$wslOk = ($state['pkg'] -match 'ok installed') -and ($state['conf'] -eq 'ok') -and ($state['keys'] -eq 'ok') -and ($state['svc'] -eq 'active')

if ($tsName) { Write-RbItem 'ok' "Tailscale signed in as $tsName" }
else { Write-RbItem 'by hand' 'Tailscale is not signed in: sign in first (docs/runbooks/remote-access.md), then run this again' }
$checks = @(
    @($hasServer, 'Windows OpenSSH server installed'),
    @($confOk, 'sshd_config from config/ssh'),
    @($keysOk, 'administrators_authorized_keys from config/ssh/authorized_keys'),
    @($shellOk, "SSH sessions open in $shellName"),
    @($svcOk, 'sshd running, starts automatically'),
    @($ruleOk, 'firewall: port 22 from the tailnet only (IPv4 and IPv6)'),
    @($hvOk, 'WSL firewall: port 2222 from the tailnet only (IPv4 and IPv6)'),
    @($wslOk, "Ubuntu sshd on 2222 (package: $($state['pkg']); config: $($state['conf']); keys: $($state['keys']); service: $($state['svc']))")
)
foreach ($c in $checks) { if ($c[0]) { Write-RbItem 'ok' $c[1] } else { Write-RbItem 'change' $c[1] } }

if (-not $Apply) { return }

# --- Apply: Windows ---------------------------------------------------------------------------
if (-not $hasServer) {
    Write-Output 'Adding the OpenSSH Server capability (a few minutes)...'
    Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' | Out-Null
}
if (-not (Test-Path -LiteralPath $sshDir)) { New-Item -ItemType Directory -Path $sshDir | Out-Null }
[System.IO.File]::WriteAllText((Join-Path $sshDir 'sshd_config'), $winConf, $utf8)
[System.IO.File]::WriteAllText($adminKeys, $keys, $utf8)
# Administrators (S-1-5-32-544) and SYSTEM (S-1-5-18) only, nothing inherited.
$null = Invoke-RbNative 'icacls.exe' @($adminKeys, '/inheritance:r', '/grant', '*S-1-5-32-544:F', '/grant', '*S-1-5-18:F')
if (-not $shellOk) { Write-RbSettingValue $shell }
Set-Service sshd -StartupType Automatic
Restart-Service sshd

# The capability creates OpenSSH-Server-In-TCP open to everyone; narrow it to the tailnet.
if ($rule) { Set-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -RemoteAddress $RbTailnet }
else { New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow -RemoteAddress $RbTailnet | Out-Null }

# WSL's own (Hyper-V) firewall blocks all inbound to Ubuntu by default. The VMCreatorId is WSL's.
if ($hvRule) { Set-NetFirewallHyperVRule -Name 'WSL-SSH-2222' -RemoteAddresses $RbTailnet }
else { New-NetFirewallHyperVRule -Name 'WSL-SSH-2222' -DisplayName 'WSL sshd 2222 from the tailnet' -Direction Inbound -VMCreatorId '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}' -Protocol TCP -LocalPorts 2222 -RemoteAddresses $RbTailnet -Action Allow | Out-Null }

# --- Apply: Ubuntu ----------------------------------------------------------------------------
$r = Invoke-RbWslRoot -Script $ubuntuScript -Arguments (@('apply') + $ubuntuArgs)
if ($r.ExitCode -ne 0) { throw "Ubuntu sshd setup failed (running this again finishes a half-done install): $($r.Output -join ' ')" }

$name = $tsName
if (-not $name) { $name = 'dell-win11.<tailnet>.ts.net' }
Write-Output "Done. From minty: ssh rafael@$name (Windows) and ssh -p 2222 rafael@$name (Ubuntu)."
