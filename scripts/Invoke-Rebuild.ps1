#Requires -Version 5.1
<#
.SYNOPSIS
    Rebuilds the laptop from the repo after a clean install of Windows 11 Pro.
    See docs/specs/rebuild-module.md and docs/runbooks/clean-install-windows-11.md.

.DESCRIPTION
    Each step reports what it would change. Nothing changes without -Apply.

    Apps        Installs config/apps.json; removes config/appx-remove.json.     Admin.
    Firmware    Dell BIOS and driver updates (Dell Command | Update).          Admin.
    Desktop     config/desktop/settings.json and the Rainmeter layout.         Admin for HKLM settings.
    Wsl         .wslconfig, Ubuntu-24.04, /etc/wsl.conf, then the vista-forge VistA setup.  Admin.
    VistaForge  The vista-forge toolkit on Windows, with its own installer.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Apps          # see what would change
    .\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply   # change it
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Apps', 'Firmware', 'Desktop', 'Wsl', 'VistaForge')]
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

if (-not $Apply) { Write-Output "$Step (nothing is changed; add -Apply to change it)" }

switch ($Step) {

    'Apps' {
        if ($Apply) { Assert-Admin }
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
        $dcu = 'C:\Program Files\Dell\CommandUpdate\dcu-cli.exe'
        if (-not (Test-Path -LiteralPath $dcu)) { throw 'Dell Command | Update is not installed: run -Step Apps -Apply first.' }
        if ($Apply) {
            # Suspends BitLocker for one restart if it is on, so a BIOS update doesn't ask for the recovery key.
            $r = Invoke-RbNative $dcu @('/applyUpdates', '-reboot=disable', '-autoSuspendBitLocker=enable') -Interactive
            if ($r.ExitCode -in @(1, 5)) { Write-Output 'Restart Windows to finish the updates.' }
        }
        else { $null = Invoke-RbNative $dcu @('/scan') -Interactive }
    }

    'Desktop' {
        $todo = @()
        Write-Output 'Desktop settings (config/desktop/settings.json):'
        foreach ($s in (Read-RbJsonArray (Join-Path $config 'desktop\settings.json'))) {
            $type = 'spi'
            if ($s.kind -eq 'registry') { $type = $s.type }
            if (Test-RbSettingMatch -Desired $s.value -Current (Get-RbSettingValue $s) -Type $type) { Write-Item 'ok' "$($s.id) $($s.setting)" }
            else { Write-Item 'change' "$($s.id) $($s.setting)"; $todo += $s }
        }
        $rmRepo = Join-Path $config 'desktop\rainmeter\Rainmeter.ini'
        $rmLive = Join-Path $env:APPDATA 'Rainmeter\Rainmeter.ini'
        $rmCopy = -not ((Test-Path -LiteralPath $rmLive) -and ((Get-Content -Raw $rmLive).Trim() -eq (Get-Content -Raw $rmRepo).Trim()))
        if ($rmCopy) { Write-Item 'copy' 'Rainmeter layout (quit Rainmeter first)' } else { Write-Item 'ok' 'Rainmeter layout' }

        if ($Apply) {
            if (@($todo | Where-Object { $_.path -like 'HKLM*' }).Count) { Assert-Admin }
            foreach ($s in $todo) { Write-RbSettingValue $s }
            if ($rmCopy) {
                if (Get-Process -Name 'Rainmeter' -ErrorAction SilentlyContinue) { Write-Warning 'Rainmeter is running: quit it and run this again to copy the layout.' }
                else { $null = New-Item -ItemType Directory -Force (Split-Path -Parent $rmLive); Copy-Item -LiteralPath $rmRepo -Destination $rmLive -Force }
            }
            Write-Output 'Sign out and back in to see every change.'
        }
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
}
