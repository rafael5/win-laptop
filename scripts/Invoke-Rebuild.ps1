#Requires -Version 5.1
<#
.SYNOPSIS
    Rebuilds the laptop from the repo after a clean install of Windows 11 Pro.
    See docs/specs/rebuild-module.md and docs/runbooks/clean-install-windows-11.md.

.DESCRIPTION
    Each step reports what it would change. Nothing changes without -Apply.

    Apps        Installs config/apps.json; removes config/appx-remove.json.     Admin.
    Firmware    Dell BIOS and driver updates (Dell Command | Update).          Admin.
    Desktop     config/desktop/settings.json.                                  Admin for HKLM settings.
    Wsl         .wslconfig, Ubuntu-24.04, /etc/wsl.conf, then the vista-forge VistA setup.  Admin.
    VistaForge  The vista-forge toolkit on Windows, with its own installer.
    Harden      config/hardening/settings.json (hardening spec, week-1 settings).  Admin.
    Ssh         SSH from the tailnet: Windows sshd on 22, Ubuntu sshd on 2222, keys in config/ssh.  Admin.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Apps          # see what would change
    .\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply   # change it
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Apps', 'Firmware', 'Desktop', 'Wsl', 'VistaForge', 'Harden', 'Ssh')]
    [string]$Step,
    [switch]$Apply,
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'modules\Rebuild.psm1') -Force

$distro = 'Ubuntu-24.04'
$toolkitRaw = 'https://raw.githubusercontent.com/vista-forge/toolkit-releases/main'
$isAdmin = Test-RbAdmin
$config = Join-Path $RepoRoot 'config'

function Write-Item([string]$State, [string]$Text) { Write-Output ('  [{0}] {1}' -f $State, $Text) }
function Assert-Admin {
    if (-not $isAdmin) { throw 'This needs an administrator window: open Windows Terminal with Run as administrator and run the same command.' }
}

function Invoke-SettingsFile([string]$Path) {
    # Reports each setting (with its current value when it differs); with -Apply sets the ones that differ.
    # A refused write is reported and the rest still run; the step then fails, naming what was not set.
    $todo = @()
    foreach ($s in (Read-RbJsonArray $Path)) {
        $type = 'spi'
        if ($s.kind -eq 'registry') { $type = $s.type }
        $now = Get-RbSettingValue $s
        if (Test-RbSettingMatch -Desired $s.value -Current $now -Type $type) { Write-Item 'ok' "$($s.id) $($s.setting)" }
        else {
            $shown = 'not set'
            if ($null -ne $now) { $shown = "now $now" }
            Write-Item 'change' "$($s.id) $($s.setting) ($shown, wanted $($s.value))"
            $todo += $s
        }
    }
    if (-not $Apply -or -not $todo.Count) { return }
    if (@($todo | Where-Object { $_.path -like 'HKLM*' }).Count) { Assert-Admin }
    $failed = @()
    foreach ($s in $todo) {
        try { Write-RbSettingValue $s }
        catch { Write-Item 'failed' "$($s.id) $($_.Exception.Message)"; $failed += $s.id }
    }
    if ($failed.Count) { throw "Not set: $($failed -join ', ')." }
}
if (-not $Apply) { Write-Output "$Step (nothing is changed; add -Apply to change it)" }

switch ($Step) {

    'Apps' {
        if ($Apply) { Assert-Admin }
        if ($isAdmin -and $PSVersionTable.PSEdition -eq 'Core') { throw 'Run this step in Windows PowerShell 5.1 (powershell.exe): in PowerShell 7 Get-AppxProvisionedPackage fails with "Class not registered".' }
        $plan = Get-RbAppPlan -Apps (Read-RbJsonArray (Join-Path $config 'apps.json')) -InstalledIds (Get-RbWingetInstalledIds) -InstalledNames (Get-RbInstalledProgramNames)
        Write-Output 'Apps (config/apps.json):'
        foreach ($p in $plan) {
            if ($p.Action -eq 'present') { Write-Item 'ok' $p.Name }
            elseif ($p.Action -eq 'other') { Write-Item 'other' "$($p.Name): $($p.Source)" }
            else { Write-Item 'install' $p.Name }
        }
        if ($isAdmin) { $have = @(Get-AppxPackage -AllUsers | ForEach-Object { $_.Name }) + @(Get-AppxProvisionedPackage -Online | ForEach-Object { $_.DisplayName }) }
        else { $have = @(Get-AppxPackage | ForEach-Object { $_.Name }) }
        $remove = Get-RbAppxRemovalPlan -RemoveList (Read-RbJsonArray (Join-Path $config 'appx-remove.json')) -InstalledNames ($have | Sort-Object -Unique)
        Write-Output 'Bundled Store apps (config/appx-remove.json):'
        if ($remove.Count -eq 0) { Write-Item 'ok' 'none to remove' }
        foreach ($x in $remove) { Write-Item 'remove' "$($x.Name) ($($x.What))" }

        if ($Apply) {
            foreach ($p in @($plan | Where-Object Action -eq 'install')) {
                Write-Output "Installing $($p.Name)..."
                $r = Invoke-RbNative 'winget' @('install', '--id', $p.Id, '--exact', '--source', 'winget', '--silent', '--accept-package-agreements', '--accept-source-agreements')
                if ($r.ExitCode -ne 0) { Write-Warning "winget could not install $($p.Id) (exit $($r.ExitCode))" }
            }
            if (@($plan | Where-Object { $_.Action -eq 'github' -and $_.Name -eq 'RustDesk' }).Count) {
                $rel = Invoke-RestMethod -UseBasicParsing -Headers @{ 'User-Agent' = 'win-laptop' } 'https://api.github.com/repos/rustdesk/rustdesk/releases/latest'
                $asset = @($rel.assets | Where-Object { $_.name -match '^rustdesk-[0-9.]+-x86_64\.msi$' })[0]
                $msi = Join-Path $env:TEMP $asset.name
                Write-Output "Installing $($asset.name)..."
                Invoke-WebRequest -UseBasicParsing -Uri $asset.browser_download_url -OutFile $msi
                $null = Invoke-RbNative 'msiexec.exe' @('/i', $msi, '/qn', '/norestart')
                Remove-Item -LiteralPath $msi -Force
            }
            foreach ($x in $remove) {
                Write-Output "Removing $($x.Name)..."
                try {
                    Get-AppxPackage -AllUsers -Name $x.Name | Remove-AppxPackage -AllUsers
                    Get-AppxProvisionedPackage -Online | Where-Object DisplayName -eq $x.Name | ForEach-Object { $null = Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName }
                }
                catch { Write-Warning "Could not remove $($x.Name): $($_.Exception.Message)" }
            }
        }
    }

    'Firmware' {
        Assert-Admin
        # The winget package (classic build) installs under Program Files (x86); the Universal build under Program Files.
        $dcu = @('C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe', 'C:\Program Files\Dell\CommandUpdate\dcu-cli.exe') | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if (-not $dcu) { throw 'Dell Command | Update is not installed: run -Step Apps -Apply first.' }
        if ($Apply) {
            # Suspends BitLocker for one restart if it is on, so a BIOS update doesn't ask for the recovery key.
            $r = Invoke-RbNative $dcu @('/applyUpdates', '-reboot=disable', '-autoSuspendBitLocker=enable') -Interactive
            if ($r.ExitCode -in @(1, 5)) { Write-Output 'Restart Windows to finish the updates.' }
        }
        else { $null = Invoke-RbNative $dcu @('/scan') -Interactive }
    }

    'Desktop' {
        Write-Output 'Desktop settings (config/desktop/settings.json):'
        Invoke-SettingsFile (Join-Path $config 'desktop\settings.json')
        if ($Apply) { Write-Output 'Sign out and back in to see every change.' }
    }

    'Wsl' {
        if ($Apply) { Assert-Admin }
        $wslConfig = Join-Path $env:USERPROFILE '.wslconfig'
        $configOk = (Test-Path -LiteralPath $wslConfig) -and ((Get-Content -Raw $wslConfig) -eq (Get-Content -Raw (Join-Path $config 'wsl\.wslconfig')))
        $hasDistro = (Get-RbWslDistros) -contains $distro
        $vistaReady = $false
        if ($hasDistro) { $vistaReady = (Invoke-RbNative 'wsl.exe' @('-d', $distro, '--exec', 'bash', '-lc', 'docker image inspect vehu-dev:ready')).ExitCode -eq 0 }
        if ($configOk) { Write-Item 'ok' '.wslconfig' } else { Write-Item 'copy' '.wslconfig from config/wsl' }
        if ($hasDistro) { Write-Item 'ok' $distro } else { Write-Item 'install' "$distro (asks for a Linux user name and password)" }
        if ($vistaReady) { Write-Item 'ok' 'VistA (vehu-dev:ready)' } else { Write-Item 'run' 'vista-forge setup-wsl-vista-dev.sh inside Ubuntu (Docker, toolkit, VistA; about 9 GB)' }

        if ($Apply) {
            if (-not $configOk) { Copy-Item -LiteralPath (Join-Path $config 'wsl\.wslconfig') -Destination $wslConfig -Force }
            if (-not $hasDistro) {
                Write-Output "Installing $distro. Choose a Linux user name and password when asked; at the Ubuntu prompt type exit to come back here."
                $null = Invoke-RbNative 'wsl.exe' @('--install', '-d', $distro) -Interactive
                if (-not ((Get-RbWslDistros) -contains $distro)) { throw "$distro is not ready yet: restart Windows if asked, finish Ubuntu's first start, then run this again." }
            }
            # /etc/wsl.conf, sent base64-encoded so it survives wsl.exe on 5.1 and 7.
            $conf = (Get-Content -Raw (Join-Path $config 'wsl\wsl.conf')) -replace "`r`n", "`n"
            $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($conf))
            $null = Invoke-RbNative 'wsl.exe' @('-d', $distro, '-u', 'root', '--exec', 'bash', '-c', "echo $b64 | base64 -d > /etc/wsl.conf")
            $null = Invoke-RbNative 'wsl.exe' @('--shutdown')
            if (-not $vistaReady) {
                Write-Output 'Running the vista-forge VistA setup. sudo asks for your Linux password.'
                $r = Invoke-RbNative 'wsl.exe' @('-d', $distro, '--cd', '~', '--exec', 'bash', '-lc', "curl -fsSL $toolkitRaw/setup-wsl-vista-dev.sh | bash") -Interactive
                if ($r.ExitCode -ne 0) { throw 'The VistA setup stopped; its message says why. Running this again carries on from there.' }
            }
        }
    }

    'VistaForge' {
        $dir = Join-Path $env:LOCALAPPDATA 'vista-forge-toolkit'
        $installed = @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object Name -match '^\d' | ForEach-Object Name)
        if ($installed.Count) { Write-Item 'ok' "installed: $($installed -join ', ') (-Apply installs the newest release if it isn't)" }
        else { Write-Item 'install' 'newest release, with the toolkit''s install-windows.ps1' }
        if ($Apply) {
            $tmp = Join-Path $env:TEMP 'install-windows.ps1'
            Invoke-WebRequest -UseBasicParsing -Uri "$toolkitRaw/install-windows.ps1" -OutFile $tmp
            try { & $tmp } finally { Remove-Item -LiteralPath $tmp -Force }
        }
    }

    'Harden' {
        if ($Apply) { Assert-Admin }
        Write-Output 'Hardening settings (config/hardening/settings.json):'
        Invoke-SettingsFile (Join-Path $config 'hardening\settings.json')
        if ($Apply) { Write-Output 'Restart Windows to finish (services, UAC and policies take effect after a restart).' }
    }
    'Ssh' {
        if ($Apply) { Assert-Admin }
        # Tailscale addresses: IPv4 and IPv6 (a name like dell-win11 can resolve to either).
        $tailnet = @('100.64.0.0/10', 'fd7a:115c:a1e0::/48')
        function Test-Tailnet($Addresses) { $a = @($Addresses) -join ','; ($a -match '100\.64\.0\.0/(10|255\.192\.0\.0)') -and ($a -match 'fd7a:115c:a1e0::/48') -and (@($Addresses).Count -eq 2) }
        $keysFile = Join-Path $config 'ssh\authorized_keys'
        if (-not ((Test-Path -LiteralPath $keysFile) -and ((Get-Content -Raw $keysFile) -match 'ssh-'))) { throw 'config/ssh/authorized_keys has no public key: add the key of each machine that may connect, one line each.' }
        $keys = (Get-Content -Raw $keysFile) -replace "`r`n", "`n"
        $winConf = (Get-Content -Raw (Join-Path $config 'ssh\sshd_config')) -replace "`r`n", "`n"
        $wslConf = (Get-Content -Raw (Join-Path $config 'ssh\sshd-wsl.conf')) -replace "`r`n", "`n"
        $sshDir = Join-Path $env:ProgramData 'ssh'
        $adminKeys = Join-Path $sshDir 'administrators_authorized_keys'
        $shell = [pscustomobject]@{ kind = 'registry'; path = 'HKLM\SOFTWARE\OpenSSH'; name = 'DefaultShell'; type = 'String'; value = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') }
        $utf8 = New-Object System.Text.UTF8Encoding $false
        function Test-Text([string]$Path, [string]$Want) { (Test-Path -LiteralPath $Path) -and (((Get-Content -Raw $Path) -replace "`r`n", "`n") -eq $Want) }
        function ConvertTo-B64([string]$Text) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text)) }

        # Windows: OpenSSH server on 22.
        $hasServer = Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\OpenSSH\sshd.exe')
        $confOk = Test-Text (Join-Path $sshDir 'sshd_config') $winConf
        $keysOk = Test-Text $adminKeys $keys
        $shellOk = Test-RbSettingMatch -Desired $shell.value -Current (Get-RbSettingValue $shell) -Type 'String'
        $svc = Get-Service sshd -ErrorAction SilentlyContinue
        $svcOk = [bool]($svc -and $svc.Status -eq 'Running' -and $svc.StartType -eq 'Automatic')
        $rule = Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue
        $ruleOk = [bool]($rule -and (Test-Tailnet ($rule | Get-NetFirewallAddressFilter).RemoteAddress))
        $hvRule = Get-NetFirewallHyperVRule -Name 'WSL-SSH-2222' -ErrorAction SilentlyContinue
        $hvOk = [bool]($hvRule -and (Test-Tailnet $hvRule.RemoteAddresses))
        # Ubuntu (and its sshd) runs only while a wsl.exe process is open: this task keeps one open,
        # with no window, from sign-in.
        $taskArgs = "--headless wsl.exe -d $distro --exec sleep infinity"
        $task = Get-ScheduledTask -TaskName 'Start Ubuntu' -ErrorAction SilentlyContinue
        $taskOk = [bool]($task -and (@($task.Actions)[0].Arguments -eq $taskArgs))
        $checks = @(
            @($hasServer, 'Windows OpenSSH server installed'),
            @($confOk, 'sshd_config from config/ssh'),
            @($keysOk, 'administrators_authorized_keys from config/ssh/authorized_keys'),
            @($shellOk, 'SSH sessions open in Windows PowerShell'),
            @($svcOk, 'sshd running, starts automatically'),
            @($ruleOk, 'firewall: port 22 from the tailnet only (IPv4 and IPv6)'),
            @($hvOk, 'WSL firewall: port 2222 from the tailnet only (IPv4 and IPv6)'),
            @($taskOk, 'task ''Start Ubuntu'' keeps Ubuntu running from sign-in (for port 2222)')
        )
        foreach ($i in $checks) { if ($i[0]) { Write-Item 'ok' $i[1] } else { Write-Item 'change' $i[1] } }

        # Ubuntu: OpenSSH server on 2222, checked in one call.
        $probe = 'echo pkg=$(dpkg-query -W -f=''${Status}'' openssh-server 2>/dev/null); echo conf=$(base64 -w0 /etc/ssh/sshd_config.d/laptop.conf 2>/dev/null); echo keys=$(base64 -w0 /home/rafael/.ssh/authorized_keys 2>/dev/null); echo svc=$(systemctl is-active ssh.service 2>/dev/null)'
        $state = @{}
        foreach ($line in (Invoke-RbNative 'wsl.exe' @('-d', $distro, '-u', 'root', '--exec', 'bash', '-c', "echo $(ConvertTo-B64 $probe) | base64 -d | bash")).Output) {
            $kv = "$line".Split('=', 2)
            if ($kv.Count -eq 2) { $state[$kv[0].Trim()] = $kv[1].Trim() }
        }
        $wslOk = ($state['pkg'] -match 'ok installed') -and ($state['conf'] -eq (ConvertTo-B64 $wslConf)) -and ($state['keys'] -eq (ConvertTo-B64 $keys)) -and ($state['svc'] -eq 'active')
        if ($wslOk) { Write-Item 'ok' 'Ubuntu sshd on 2222, keys from config/ssh/authorized_keys' }
        else { Write-Item 'change' "Ubuntu sshd on 2222 (package: $($state['pkg']); service: $($state['svc']))" }

        if ($Apply) {
            if (-not $hasServer) { Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' | Out-Null }
            if (-not (Test-Path -LiteralPath $sshDir)) { New-Item -ItemType Directory -Path $sshDir | Out-Null }
            [IO.File]::WriteAllText((Join-Path $sshDir 'sshd_config'), $winConf, $utf8)
            [IO.File]::WriteAllText($adminKeys, $keys, $utf8)
            # sshd ignores this file unless only Administrators and SYSTEM can change it.
            $null = Invoke-RbNative 'icacls.exe' @($adminKeys, '/inheritance:r', '/grant', '*S-1-5-32-544:F', '/grant', '*S-1-5-18:F')
            if (-not $shellOk) { Write-RbSettingValue $shell }
            Set-Service sshd -StartupType Automatic
            Restart-Service sshd
            if (Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue) { Set-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -RemoteAddress $tailnet }
            else { New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow -RemoteAddress $tailnet | Out-Null }
            if ($hvRule) { Set-NetFirewallHyperVRule -Name 'WSL-SSH-2222' -RemoteAddresses $tailnet }
            else { New-NetFirewallHyperVRule -Name 'WSL-SSH-2222' -DisplayName 'WSL sshd 2222 from the tailnet' -Direction Inbound -VMCreatorId '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}' -Protocol TCP -LocalPorts 2222 -RemoteAddresses $tailnet -Action Allow | Out-Null }

            if (-not $taskOk) {
                $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $taskArgs
                $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
                $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
                $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
                Register-ScheduledTask -TaskName 'Start Ubuntu' -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
            }

            $setup = @(
                'set -e',
                'export DEBIAN_FRONTEND=noninteractive',
                # Port 2222 is set before the package installs, and policy-rc.d stops the package
                # starting sshd itself: with mirrored networking, port 22 belongs to Windows sshd.
                'mkdir -p /etc/ssh/sshd_config.d',
                "echo $(ConvertTo-B64 $wslConf) | base64 -d > /etc/ssh/sshd_config.d/laptop.conf",
                'printf ''#!/bin/sh\nexit 101\n'' > /usr/sbin/policy-rc.d',
                'chmod 755 /usr/sbin/policy-rc.d',
                'trap ''rm -f /usr/sbin/policy-rc.d'' EXIT',
                'dpkg --configure -a',
                'dpkg-query -W -f=''${Status}'' openssh-server 2>/dev/null | grep -q ''ok installed'' || { apt-get update -qq; apt-get install -y -qq openssh-server; }',
                'rm -f /usr/sbin/policy-rc.d',
                'install -d -m 700 -o rafael -g rafael /home/rafael/.ssh',
                "echo $(ConvertTo-B64 $keys) | base64 -d > /home/rafael/.ssh/authorized_keys",
                'chown rafael:rafael /home/rafael/.ssh/authorized_keys',
                'chmod 600 /home/rafael/.ssh/authorized_keys',
                'mkdir -p /run/sshd',
                'sshd -t',
                'systemctl disable --now ssh.socket 2>/dev/null || true',
                'systemctl enable ssh.service',
                'systemctl restart ssh.service'
            ) -join "`n"
            $r = Invoke-RbNative 'wsl.exe' @('-d', $distro, '-u', 'root', '--exec', 'bash', '-c', "echo $(ConvertTo-B64 $setup) | base64 -d | bash")
            if ($r.ExitCode -ne 0) { throw "Ubuntu sshd setup failed: $($r.Output -join ' ')" }
            Write-Output 'From minty: ssh rafael@dell-win11.warg-torino.ts.net (Windows) and ssh -p 2222 rafael@dell-win11.warg-torino.ts.net (Ubuntu). Ubuntu starts at your next sign-in, or now: Start-ScheduledTask ''Start Ubuntu'''
        }
    }
}
