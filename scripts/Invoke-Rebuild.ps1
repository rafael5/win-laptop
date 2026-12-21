<#
.SYNOPSIS
    Runs one rebuild step: checks it, or with -Apply changes what differs.
    The steps turn a clean Windows 11 Pro install into the laptop this repo describes.

.DESCRIPTION
    Each step is its own script in scripts/steps/, documented at its top, and uses the shared
    helpers in scripts/modules/Rebuild.psm1. This file only picks the step and runs it.

    Steps, in the order of docs/runbooks/new-machine.md; each has a component runbook in
    docs/runbooks/ (index: docs/runbooks/README.md) and can be re-run on its own at any time:

      Apps        apps from config/apps.json; removes config/appx-remove.json      admin+you apps.md
      Firmware    Dell BIOS and driver updates (Dell Command | Update)             admin   updates.md
      Desktop     config/desktop/settings.json                                     you     desktop.md
      Wsl         .wslconfig, Ubuntu-24.04, /etc/wsl.conf, task Start Ubuntu, VistA admin   wsl-vista.md
      VistaForge  the vista-forge toolkit on Windows                               you     wsl-vista.md
      Ssh         SSH from the tailnet: Windows on 22, Ubuntu on 2222              admin   ssh.md
      Harden      config/hardening/settings.json, RustDesk firewall; run it last   admin   hardening.md
      All         checks every step above, in order (no -Apply)

    Without -Apply nothing changes: each line says [ok], or what -Apply would do.
    Every step checks first and only does what is missing, so a failed or interrupted step is
    fixed by running it again.

    Steps run in Windows PowerShell 5.1 even when started from PowerShell 7 (Claude Code's
    shell, and Windows Terminal's default once set to 7): some Windows modules, such as the
    Store-app commands of step Apps, fail in 7. Never elevates by itself: open an
    administrator window for the steps that need one.

    Firmware and Ssh need an administrator window even to check (Dell's scan; sshd's
    key file is readable by administrators only). In a normal window -Step All shows them
    as [skipped] and checks the rest; asked for alone, they stop with the same advice.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Apps          # see what would change
    .\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply   # change it
    .\scripts\Invoke-Rebuild.ps1 -Step All           # check everything
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Apps', 'Firmware', 'Desktop', 'Wsl', 'VistaForge', 'Ssh', 'Harden', 'All')]
    [string]$Step,
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'
$order = @('Apps', 'Firmware', 'Desktop', 'Wsl', 'VistaForge', 'Ssh', 'Harden')
$adminToCheck = @('Firmware', 'Ssh')
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($Step -eq 'All') {
    if ($Apply) { throw '-Step All only checks. Apply one step at a time (docs/runbooks/README.md).' }
    $steps = $order
}
else { $steps = @($Step) }

function Invoke-Step([string]$Name) {
    # Runs scripts/steps/<Name>.ps1, in Windows PowerShell 5.1.
    $file = Join-Path (Join-Path $PSScriptRoot 'steps') "$Name.ps1"
    if ($PSVersionTable.PSEdition -eq 'Core') {
        $cmd = "& '$file'"
        if ($Apply) { $cmd += ' -Apply' }
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $cmd
        if ($LASTEXITCODE -ne 0) { throw "Step $Name failed (see above)." }
    }
    else { & $file -Apply:$Apply }
}

$failed = @()
$skipped = @()
foreach ($s in $steps) {
    if (-not $isAdmin -and $adminToCheck -contains $s) {
        if ($steps.Count -eq 1) { throw "Step $s needs an administrator window, even to check: run it with sudo in front, or in an administrator window." }
        Write-Output "$s"
        Write-Output '  [skipped] needs an administrator window: run sudo pc-drift for every check'
        $skipped += $s
        continue
    }
    if ($Apply) { Write-Output "$s (applying)" } else { Write-Output "$s (nothing is changed; add -Apply to change it)" }
    if ($steps.Count -eq 1) { Invoke-Step $s; break }
    # -Step All: report a step that can't be checked and go on with the rest.
    try { Invoke-Step $s }
    catch { Write-Output "  [failed] $($_.Exception.Message)"; $failed += $s }
}
if ($skipped.Count) { Write-Output "Skipped: $($skipped -join ', ') (need sudo pc-drift, or an administrator window)." }
if ($failed.Count) { throw "Could not check: $($failed -join ', ')." }
