#Requires -Version 5.1
<#
.SYNOPSIS
    Helpers for Invoke-Rebuild.ps1. See docs/specs/rebuild-module.md.
    Get-Rb*Plan and Test-RbSettingMatch are pure and tested in tests/Rebuild.Tests.ps1.
#>

Set-StrictMode -Version 1.0

function Read-RbJsonArray {
    <# Reads a JSON file holding an array and always returns an array (5.1 and 7 differ). #>
    [CmdletBinding()]
    param([string]$Path)
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($x in (ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($Path)))) { if ($null -ne $x) { $list.Add($x) } }
    return , $list.ToArray()
}

function Get-RbAppPlan {
    <# For each app in config/apps.json: present, install (winget), github, or other (another step). #>
    [CmdletBinding()]
    param([object[]]$Apps, [string[]]$InstalledIds, [string[]]$InstalledNames)
    $ids = @{}
    foreach ($i in @($InstalledIds)) { if ($i) { $ids[$i.ToLowerInvariant()] = $true } }
    $plan = foreach ($a in @($Apps)) {
        $action = 'other'
        if ($a.source -eq 'winget') {
            $action = 'install'
            if ($ids.ContainsKey(([string]$a.id).ToLowerInvariant())) { $action = 'present' }
        }
        elseif ([string]$a.source -like 'github:*') {
            $action = 'github'
            if (@($InstalledNames | Where-Object { $_ -like ([string]$a.name + '*') }).Count -gt 0) { $action = 'present' }
        }
        [pscustomobject]@{ Name = [string]$a.name; Id = [string]$a.id; Source = [string]$a.source; Action = $action }
    }
    return , @($plan)
}

function Get-RbAppxRemovalPlan {
    <# Store packages from config/appx-remove.json that are installed (exact name, any case). #>
    [CmdletBinding()]
    param([object[]]$RemoveList, [string[]]$InstalledNames)
    $installed = @{}
    foreach ($n in @($InstalledNames)) { if ($n) { $installed[$n.ToLowerInvariant()] = $n } }
    $plan = foreach ($r in @($RemoveList)) {
        $key = ([string]$r.name).ToLowerInvariant()
        if ($installed.ContainsKey($key)) { [pscustomobject]@{ Name = $installed[$key]; What = [string]$r.what } }
    }
    return , @($plan | Sort-Object Name)
}

function Test-RbSettingMatch {
    <# True when the current value equals the desired one (numbers compared as numbers). #>
    [CmdletBinding()]
    param($Desired, $Current, [string]$Type)
    if ($null -eq $Current) { return $false }
    if ($Type -in @('DWord', 'spi')) {
        try { return ([int64]$Current -eq [int64]$Desired) } catch { return $false }
    }
    return ([string]$Current -ceq [string]$Desired)
}

function Test-RbAdmin {
    [CmdletBinding()]
    param()
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-RbNative {
    <# Runs a native command with ErrorActionPreference Continue; -Interactive keeps the console attached. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$Arguments = @(), [switch]$Interactive)
    $ErrorActionPreference = 'Continue'
    if ($Interactive) {
        & $FilePath @Arguments
        return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = @() }
    }
    $out = & $FilePath @Arguments 2>&1 | ForEach-Object { [string]$_ }
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = @($out) }
}

function Get-RbWingetInstalledIds {
    [CmdletBinding()]
    param()
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('rb-winget-' + [guid]::NewGuid().ToString('N') + '.json')
    try {
        $null = Invoke-RbNative -FilePath 'winget' -Arguments @('export', '-o', $tmp, '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')
        if (-not (Test-Path -LiteralPath $tmp)) { throw 'winget export failed.' }
        $j = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($tmp))
        return , @(foreach ($s in @($j.Sources)) { foreach ($p in @($s.Packages)) { [string]$p.PackageIdentifier } })
    }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Get-RbInstalledProgramNames {
    [CmdletBinding()]
    param()
    $names = Get-ItemProperty -ErrorAction SilentlyContinue -Path @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*') |
        Where-Object { $_.PSObject.Properties['DisplayName'] } | ForEach-Object { [string]$_.DisplayName }
    return , @($names | Sort-Object -Unique)
}

# Registry through .NET, so the default value ("") and the 64-bit view behave the same on 5.1 and 7.
function Get-RbRegistryKey {
    [CmdletBinding()]
    param([string]$Path, [switch]$Create)
    $hive, $sub = $Path.Split('\', 2)
    $h = [Microsoft.Win32.RegistryHive]::CurrentUser
    if ($hive -eq 'HKLM') { $h = [Microsoft.Win32.RegistryHive]::LocalMachine }
    $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey($h, [Microsoft.Win32.RegistryView]::Registry64)
    if ($Create) { return $root.CreateSubKey($sub) }
    return $root.OpenSubKey($sub)
}

function Initialize-RbSpi {
    [CmdletBinding()]
    param()
    if (-not ('RbSpi' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class RbSpi {
    [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW", SetLastError = true)]
    static extern bool SpiGet(uint action, uint param, ref uint value, uint flags);
    [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW", SetLastError = true)]
    static extern bool SpiSet(uint action, uint param, IntPtr value, uint flags);
    public static uint Get(uint action) { uint v = 0; if (!SpiGet(action, 0, ref v, 0)) throw new System.ComponentModel.Win32Exception(); return v; }
    public static void Set(uint action, uint value) { if (!SpiSet(action, 0, new IntPtr((long)value), 3)) throw new System.ComponentModel.Win32Exception(); }
}
'@
    }
}

function Get-RbSettingValue {
    <# Current value of a desktop setting, or $null if not set. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Setting)
    if ($Setting.kind -eq 'spi') { Initialize-RbSpi; return [RbSpi]::Get([uint32]$Setting.get) }
    $k = Get-RbRegistryKey -Path $Setting.path
    if ($null -eq $k) { return $null }
    try {
        if (-not (@($k.GetValueNames()) -contains $Setting.name)) { return $null }
        return $k.GetValue($Setting.name)
    }
    finally { $k.Close() }
}

function Write-RbSettingValue {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Setting)
    if ($Setting.kind -eq 'spi') { Initialize-RbSpi; [RbSpi]::Set([uint32]$Setting.set, [uint32]$Setting.value); return }
    $k = Get-RbRegistryKey -Path $Setting.path -Create
    try {
        if ($Setting.type -eq 'DWord') { $k.SetValue($Setting.name, [System.Int32]$Setting.value, [Microsoft.Win32.RegistryValueKind]::DWord) }
        else { $k.SetValue($Setting.name, [string]$Setting.value, [Microsoft.Win32.RegistryValueKind]::String) }
    }
    finally { $k.Close() }
}

function Get-RbWslDistros {
    <# Registered WSL distro names (WSL_UTF8 makes wsl.exe print UTF-8). #>
    [CmdletBinding()]
    param()
    $old = $env:WSL_UTF8
    $env:WSL_UTF8 = '1'
    try {
        $r = Invoke-RbNative -FilePath 'wsl.exe' -Arguments @('--list', '--quiet')
        if ($r.ExitCode -ne 0) { return , @() }
        return , @($r.Output | ForEach-Object { $_.Trim([char]0, ' ') } | Where-Object { $_ })
    }
    finally { $env:WSL_UTF8 = $old }
}

Export-ModuleMember -Function *-Rb*
