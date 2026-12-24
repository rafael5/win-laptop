<#
.SYNOPSIS
    Step Wsl: WSL 2 with Ubuntu 24.04, kept running from sign-in, with VistA from vista-forge.

.DESCRIPTION
    Checks, and with -Apply sets up, in this order:
      1. %USERPROFILE%\.wslconfig        from config/wsl/.wslconfig (memory, CPUs, mirrored
                                         networking, never idle out, WSL firewall on)
      2. the Ubuntu-24.04 distro         wsl --install; asks for a Linux user name and
                                         password: use rafael
      3. /etc/wsl.conf in Ubuntu         from config/wsl/wsl.conf (systemd on, Windows Path
                                         appended: decision 0032)
         WSL is restarted (wsl --shutdown) when 1 or 3 changed, so the settings take effect.
      4. scheduled task 'Start Ubuntu'   at your sign-in, with no window, runs
                                         'wsl.exe -d Ubuntu-24.04 --exec sleep infinity'.
                                         Ubuntu (and its sshd, Docker and VistA) runs only
                                         while some wsl.exe process is open; this keeps one open.
      5. VistA (Docker image vehu-dev:ready), by the toolkit's setup-wsl-vista-dev.sh run
         inside Ubuntu as your Linux user: Docker, the toolkit, VistA; about 9 GB.
         sudo asks for your Linux password.

    Config: config/wsl/.wslconfig, config/wsl/wsl.conf
    Needs:  administrator. Windows may ask for a restart after installing WSL: restart, then
            run the step again; it carries on where it stopped.
    Spec:   docs/specs/rebuild-module.md, docs/specs/dev-environment-spec.md (Phase 4)
    Runbook: docs/runbooks/wsl-vista.md

    Lessons from the first run (2026-12-12):
      - The first VistA setup was killed while VistA was starting (exit code 137, out of
        memory). Running the step again finished it.
      - wsl --shutdown stops every distro, including the 'Start Ubuntu' keep-alive, so the
        step starts the task again afterwards.
      - 2026-12-13: starting Ubuntu at boot was left out (decision 0010): the task would have
        to store the Windows password, or use a logon type in which WSL is unreliable. After
        a restart, sign in once (through RustDesk when remote). After a Windows Update
        restart Windows signs in again by itself and locks, so the task runs (updates.md).

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Wsl
    .\scripts\Invoke-Rebuild.ps1 -Step Wsl -Apply
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
if ($Apply) { Assert-RbAdmin }
$toolkitRaw = 'https://raw.githubusercontent.com/vista-forge/toolkit-releases/main'

# --- Check ------------------------------------------------------------------------------------
# 1. .wslconfig
$wslConfig = Join-Path $env:USERPROFILE '.wslconfig'
$wantWslConfig = Read-RbText (Get-RbConfigPath 'wsl\.wslconfig')
$configOk = (Test-Path -LiteralPath $wslConfig) -and ((Read-RbText $wslConfig) -eq $wantWslConfig)

# 2. the distro
$hasDistro = (Get-RbWslDistros) -contains $RbDistro

# 3. /etc/wsl.conf (only once the distro exists)
$wantWslConf = Read-RbText (Get-RbConfigPath 'wsl\wsl.conf')
$wslConfOk = $false
if ($hasDistro) {
    $now = (Invoke-RbWslRoot -Script 'cat /etc/wsl.conf 2>/dev/null || true').Output -join "`n"
    $wslConfOk = ($now.Trim() -eq $wantWslConf.Trim())
}

# 4. the keep-alive task
$taskName = 'Start Ubuntu'
$taskArgs = "--headless wsl.exe -d $RbDistro --exec sleep infinity"
$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
$taskOk = [bool]($task -and (@($task.Actions)[0].Arguments -eq $taskArgs))

# 5. VistA
$vistaReady = $false
if ($hasDistro) { $vistaReady = (Invoke-RbNative 'wsl.exe' @('-d', $RbDistro, '--exec', 'bash', '-lc', 'docker image inspect vehu-dev:ready')).ExitCode -eq 0 }

if ($configOk) { Write-RbItem 'ok' '.wslconfig' } else { Write-RbItem 'copy' '.wslconfig from config/wsl' }
if ($hasDistro) { Write-RbItem 'ok' $RbDistro } else { Write-RbItem 'install' "$RbDistro (asks for a Linux user name and password: use $RbLinuxUser)" }
if ($wslConfOk) { Write-RbItem 'ok' '/etc/wsl.conf' } else { Write-RbItem 'write' '/etc/wsl.conf from config/wsl' }
if ($taskOk) { Write-RbItem 'ok' "task '$taskName' keeps Ubuntu running from sign-in (now $($task.State))" }
else { Write-RbItem 'add' "task '$taskName' keeps Ubuntu running from sign-in" }
if ($vistaReady) { Write-RbItem 'ok' 'VistA (vehu-dev:ready)' } else { Write-RbItem 'run' 'vista-forge setup-wsl-vista-dev.sh inside Ubuntu (Docker, toolkit, VistA; about 9 GB)' }

if (-not $Apply) { return }

# --- Apply ------------------------------------------------------------------------------------
if (-not $configOk) { Copy-Item -LiteralPath (Get-RbConfigPath 'wsl\.wslconfig') -Destination $wslConfig -Force }

if (-not $hasDistro) {
    Write-Output "Installing $RbDistro. Choose the Linux user name $RbLinuxUser and a password when asked; at the Ubuntu prompt type exit to come back here."
    $null = Invoke-RbNative 'wsl.exe' @('--install', '-d', $RbDistro) -Interactive
    if (-not ((Get-RbWslDistros) -contains $RbDistro)) { throw "$RbDistro is not ready yet: restart Windows if asked, finish Ubuntu's first start, then run this again." }
}

if (-not $wslConfOk) {
    $r = Invoke-RbWslRoot -Script 'echo "$1" | base64 -d > /etc/wsl.conf' -Arguments @(ConvertTo-RbBase64 $wantWslConf)
    if ($r.ExitCode -ne 0) { throw "Could not write /etc/wsl.conf: $($r.Output -join ' ')" }
}

if (-not $configOk -or -not $wslConfOk) {
    Write-Output 'Restarting WSL so the settings take effect...'
    $null = Invoke-RbNative 'wsl.exe' @('--shutdown')
}

if (-not $taskOk) {
    # Runs as you, not elevated, at your sign-in; conhost --headless hides the console window.
    # No time limit (the default would stop it after 3 days), and it keeps running on battery.
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $taskArgs
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
    $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
}
# Start it now unless it is already running (after wsl --shutdown, it is not).
if ((Get-ScheduledTask -TaskName $taskName).State -ne 'Running') { Start-ScheduledTask -TaskName $taskName }

if (-not $vistaReady) {
    Write-Output 'Running the vista-forge VistA setup. sudo asks for your Linux password.'
    $r = Invoke-RbNative 'wsl.exe' @('-d', $RbDistro, '--cd', '~', '--exec', 'bash', '-lc', "curl -fsSL $toolkitRaw/setup-wsl-vista-dev.sh | bash") -Interactive
    if ($r.ExitCode -ne 0) { throw 'The VistA setup stopped; its message says why. Running this step again carries on from there (an exit code 137 was memory: just run it again).' }
}
