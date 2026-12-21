<#
.SYNOPSIS
    Step Apps: installs the apps in config/apps.json and removes the bundled Store apps in
    config/appx-remove.json.

.DESCRIPTION
    Checks each app in config/apps.json:
      [ok]       installed
      [install]  missing; -Apply installs it with winget (source "winget"), or for RustDesk,
                 which isn't in winget, the latest x86_64 .msi from its GitHub releases
      [pin]      has an "installerType" (PowerShell 7: "wix", the .msi) but no winget pin;
                 -Apply pins it, so "winget upgrade --all" (pc-upgrade) can't swap it for the
                 Store (MSIX) package (decision 0019)
      [other]    installed by another step (Ubuntu: step Wsl)
    and lists the bundled Store apps from config/appx-remove.json that are still installed;
    -Apply removes them for all users and from the Windows image (so new accounts don't get
    them either).

    Config: config/apps.json, config/appx-remove.json
    Needs:  -Apply twice on a new machine (decision 0020), in Windows PowerShell 5.1
            (Invoke-Rebuild.ps1 runs steps there):
              1. an administrator window: everything except the per-user tools below;
              2. a normal window: the portable, per-user tools (bat, eza, fd...), which winget
                 refuses to install as administrator (exit -1978335107). RustDesk and the
                 Store-app removals are left alone there.
            Each run says what is left for the other window.
            In PowerShell 7 as administrator, Get-AppxProvisionedPackage fails with
            "Class not registered", so this step refuses to run there.
    Spec:   docs/specs/rebuild-module.md
    Runbook: docs/runbooks/apps.md

    Claude Code and VS Code install per user: run this step again in each account that needs them.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Apps
    .\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$isAdmin = Test-RbAdmin
if ($isAdmin -and $PSVersionTable.PSEdition -eq 'Core') {
    throw 'Run this step in Windows PowerShell 5.1 (Invoke-Rebuild.ps1 does): in PowerShell 7 Get-AppxProvisionedPackage fails with "Class not registered".'
}

# --- Check: apps to install -------------------------------------------------------------------
$plan = Get-RbAppPlan -Apps (Read-RbJsonArray (Get-RbConfigPath 'apps.json')) -InstalledIds (Get-RbWingetInstalledIds) -InstalledNames (Get-RbInstalledProgramNames)
Write-Output 'Apps (config/apps.json):'
foreach ($p in $plan) {
    if ($p.Action -eq 'present') { Write-RbItem 'ok' $p.Name }
    elseif ($p.Action -eq 'other') { Write-RbItem 'other' "$($p.Name): $($p.Source)" }
    else { Write-RbItem 'install' $p.Name }
}

# --- Check: apps held to one installer type are pinned (decision 0019) --------------------------
$pins = (Invoke-RbNative 'winget' @('pin', 'list', '--accept-source-agreements')).Output -join "`n"
$unpinned = @($plan | Where-Object { $_.InstallerType -and ($pins -notmatch [regex]::Escape($_.Id)) })
foreach ($p in @($plan | Where-Object InstallerType)) {
    if ($unpinned -contains $p) { Write-RbItem 'pin' "$($p.Name): pin it ($($p.InstallerType) only)" }
    else { Write-RbItem 'ok' "$($p.Name): pinned ($($p.InstallerType) only)" }
}

# --- Check: bundled Store apps to remove ------------------------------------------------------
# As administrator we can see every user's packages and the image's provisioned ones.
if ($isAdmin) { $have = @(Get-AppxPackage -AllUsers | ForEach-Object { $_.Name }) + @(Get-AppxProvisionedPackage -Online | ForEach-Object { $_.DisplayName }) }
else { $have = @(Get-AppxPackage | ForEach-Object { $_.Name }) }
$remove = Get-RbAppxRemovalPlan -RemoveList (Read-RbJsonArray (Get-RbConfigPath 'appx-remove.json')) -InstalledNames ($have | Sort-Object -Unique)
Write-Output 'Bundled Store apps (config/appx-remove.json):'
if ($remove.Count -eq 0) { Write-RbItem 'ok' 'none to remove' }
foreach ($x in $remove) { Write-RbItem 'remove' "$($x.Name) ($($x.What))" }

if (-not $Apply) { return }

# --- Apply ------------------------------------------------------------------------------------
$perUser = @()
foreach ($p in @($plan | Where-Object Action -eq 'install')) {
    Write-Output "Installing $($p.Name)..."
    $wingetArgs = @('install', '--id', $p.Id, '--exact', '--source', 'winget', '--silent', '--accept-package-agreements', '--accept-source-agreements')
    if ($p.InstallerType) { $wingetArgs += @('--installer-type', $p.InstallerType) }
    $r = Invoke-RbNative 'winget' $wingetArgs
    # -1978335107 (0x8A15007D): a per-user package, which winget refuses as administrator.
    if ($r.ExitCode -eq -1978335107) { $perUser += $p.Name }
    elseif ($r.ExitCode -ne 0) { Write-Warning "winget could not install $($p.Id) (exit $($r.ExitCode))" }
}
if ($perUser.Count) { Write-Warning "Not installed, because winget installs them per user and refuses that as administrator: $($perUser -join ', '). Run this step with -Apply again in a normal (not administrator) window." }

foreach ($p in $unpinned) {
    Write-Output "Pinning $($p.Name)..."
    $r = Invoke-RbNative 'winget' @('pin', 'add', '--id', $p.Id, '--exact', '--source', 'winget', '--accept-source-agreements')
    if ($r.ExitCode -ne 0) { Write-Warning "winget could not pin $($p.Id) (exit $($r.ExitCode))" }
}

# --- Apply: administrator only (RustDesk's .msi, Store apps for all users) ----------------------
$rustDesk = @($plan | Where-Object { $_.Action -eq 'github' -and $_.Name -eq 'RustDesk' }).Count -gt 0
if (-not $isAdmin) {
    if ($rustDesk -or $remove.Count) { Write-Warning 'RustDesk and the bundled Store apps were left alone: they need an administrator window. Run this step with -Apply there.' }
    return
}

if ($rustDesk) {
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
