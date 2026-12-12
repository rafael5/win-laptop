#Requires -Version 5.1
<#
.SYNOPSIS
    Helpers for Invoke-Rebuild.ps1: rebuild the laptop from the repo after a clean install.
    See docs/specs/rebuild-module.md.

.NOTES
    Compatible with Windows PowerShell 5.1 and PowerShell 7.
    Functions named Get-Rb*Plan, ConvertTo-Rb*, Select-Rb* and Test-Rb*Match are pure (no system
    state read or changed) and are covered by tests/Rebuild.Tests.ps1. The rest read or change the
    system and are only called by Invoke-Rebuild.ps1.
#>

Set-StrictMode -Version 1.0

$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:UserAgent = 'win-laptop-rebuild'

# ---------------------------------------------------------------------------
# Files
# ---------------------------------------------------------------------------

function Read-RbJsonArray {
    <# Reads a JSON file holding an array and always returns an array (5.1 and 7 differ). #>
    [CmdletBinding()]
    param([string]$Path)
    $text = [System.IO.File]::ReadAllText($Path, $script:Utf8NoBom)
    $list = New-Object System.Collections.Generic.List[object]
    if (-not [string]::IsNullOrWhiteSpace($text)) {
        foreach ($x in (ConvertFrom-Json -InputObject $text)) { if ($null -ne $x) { $list.Add($x) } }
    }
    return , $list.ToArray()
}

function Write-RbTextFile {
    <# Writes UTF-8 text without a byte-order mark. Line endings: LF unless -Crlf. #>
    [CmdletBinding()]
    param([string]$Path, [string]$Text, [switch]$Crlf)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $t = $Text -replace "`r`n", "`n"
    if ($Crlf) { $t = $t -replace "`n", "`r`n" }
    [System.IO.File]::WriteAllText($Path, $t, $script:Utf8NoBom)
}

# ---------------------------------------------------------------------------
# Pure planning functions
# ---------------------------------------------------------------------------

function Get-RbAppPlan {
    <#
    .SYNOPSIS
        For each app in config/apps.json, what the Apps step does: present, install (winget),
        github (download and install), or other (handled by another step).
    #>
    [CmdletBinding()]
    param([object[]]$Apps, [string[]]$InstalledIds, [string[]]$InstalledNames)
    $ids = @{}
    foreach ($i in @($InstalledIds)) { if ($i) { $ids[$i.ToLowerInvariant()] = $true } }
    $plan = New-Object System.Collections.Generic.List[object]
    foreach ($a in @($Apps)) {
        $source = [string]$a.source
        $id = [string]$a.id
        $action = 'other'
        if ($source -eq 'winget') {
            if ($ids.ContainsKey($id.ToLowerInvariant())) { $action = 'present' } else { $action = 'install' }
        }
        elseif ($source -like 'github:*') {
            $found = @($InstalledNames | Where-Object { $_ -and $_ -like ([string]$a.name + '*') }).Count -gt 0
            if ($found) { $action = 'present' } else { $action = 'github' }
        }
        $plan.Add([pscustomobject]@{ Name = [string]$a.name; Id = $id; Source = $source; Action = $action })
    }
    return , $plan.ToArray()
}

function Get-RbAppxRemovalPlan {
    <# Store packages from config/appx-remove.json that are installed, by exact (case-insensitive) name. #>
    [CmdletBinding()]
    param([object[]]$RemoveList, [string[]]$InstalledNames)
    $installed = @{}
    foreach ($n in @($InstalledNames)) { if ($n) { $installed[$n.ToLowerInvariant()] = $n } }
    $plan = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($RemoveList)) {
        $key = ([string]$r.name).ToLowerInvariant()
        if ($installed.ContainsKey($key)) { $plan.Add([pscustomobject]@{ Name = $installed[$key]; What = [string]$r.what }) }
    }
    return , @($plan.ToArray() | Sort-Object Name)
}

function Test-RbSettingMatch {
    <# True when a current setting value equals the desired one (numbers compared as numbers). #>
    [CmdletBinding()]
    param($Desired, $Current, [string]$Type)
    if ($null -eq $Current) { return $false }
    if ($Type -in @('DWord', 'QWord', 'spi')) {
        try { return ([int64]$Current -eq [int64]$Desired) } catch { return $false }
    }
    return ([string]$Current -ceq [string]$Desired)
}

function Get-RbWslConfigText {
    <#
    .SYNOPSIS
        The .wslconfig for this laptop (dev environment spec): half the memory, at least 8 GB and
        leaving Windows at least 4 GB; all processors but two; mirrored networking; never idle out.
    #>
    [CmdletBinding()]
    param([int]$TotalMemoryGB, [int]$LogicalProcessors)
    $mem = [int][math]::Floor($TotalMemoryGB / 2)
    if ($mem -lt 8) { $mem = 8 }
    if ($mem -gt ($TotalMemoryGB - 4)) { $mem = $TotalMemoryGB - 4 }
    if ($mem -lt 2) { $mem = 2 }
    $cpu = $LogicalProcessors - 2
    if ($cpu -lt 2) { $cpu = [math]::Max(1, $LogicalProcessors) }
    $lines = @(
        '# Written by Invoke-Rebuild.ps1 -Step Wsl (docs/specs/rebuild-module.md). Edit the script, not this file.'
        '[wsl2]'
        "memory=${mem}GB"
        "processors=$cpu"
        'networkingMode=mirrored'
        'vmIdleTimeout=-1'
        'firewall=true'
    )
    return (($lines -join "`r`n") + "`r`n")
}

function Select-RbReleaseAsset {
    <# The first release asset whose name matches the regex, or $null. #>
    [CmdletBinding()]
    param([object[]]$Assets, [string]$Pattern)
    foreach ($a in @($Assets)) { if ([string]$a.name -match $Pattern) { return $a } }
    return $null
}

function Test-RbDigestMatch {
    <# True when a file hash matches a GitHub asset digest ("sha256:<hex>"). False if the digest is missing. #>
    [CmdletBinding()]
    param([string]$Digest, [string]$Sha256)
    if (-not $Digest -or $Digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { return $false }
    return ($Matches[1].ToLowerInvariant() -eq ([string]$Sha256).ToLowerInvariant())
}

function ConvertTo-RbSafeRegExport {
    <#
    .SYNOPSIS
        Removes values that might hold a licence or other secret from a .reg export before it goes
        into the repo. Returns the filtered text and the names of the values removed.
    #>
    [CmdletBinding()]
    param([string]$Text)
    $removed = New-Object System.Collections.Generic.List[string]
    $kept = New-Object System.Collections.Generic.List[string]
    $skipping = $false
    foreach ($line in ($Text -split "`r?`n")) {
        if ($skipping) {
            # A value continued over several lines ends without a trailing backslash.
            if (-not $line.TrimEnd().EndsWith('\')) { $skipping = $false }
            continue
        }
        $valueName = $null
        if ($line -match '^\s*"([^"]*)"\s*=') { $valueName = $Matches[1] }
        if ($null -ne $valueName -and $valueName -match '(?i)licen|serial|key|activat|regist|owner|email|user') {
            $removed.Add($valueName)
            if ($line.TrimEnd().EndsWith('\')) { $skipping = $true }
            continue
        }
        $kept.Add($line)
    }
    return [pscustomobject]@{ Text = ($kept -join "`r`n"); Removed = $removed.ToArray() }
}

function ConvertTo-RbMergedObject {
    <#
    .SYNOPSIS
        Sets each managed key on a settings object. A key with a dot ("profiles.defaults") names
        a nested object. Returns the names of keys whose value changed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Target, [Parameter(Mandatory)]$Managed)
    $changed = New-Object System.Collections.Generic.List[string]
    foreach ($p in $Managed.PSObject.Properties) {
        $parts = $p.Name.Split('.')
        $obj = $Target
        for ($i = 0; $i -lt $parts.Count - 1; $i++) {
            $child = $obj.PSObject.Properties[$parts[$i]]
            if ($null -eq $child -or $null -eq $child.Value -or $child.Value -isnot [System.Management.Automation.PSCustomObject]) {
                $obj | Add-Member -NotePropertyName $parts[$i] -NotePropertyValue ([pscustomobject]@{}) -Force
            }
            $obj = $obj.PSObject.Properties[$parts[$i]].Value
        }
        $leaf = $parts[$parts.Count - 1]
        $old = $obj.PSObject.Properties[$leaf]
        $newJson = ConvertTo-Json -InputObject $p.Value -Depth 20 -Compress
        $oldJson = $null
        if ($null -ne $old) { $oldJson = ConvertTo-Json -InputObject $old.Value -Depth 20 -Compress }
        if ($oldJson -ne $newJson) {
            $obj | Add-Member -NotePropertyName $leaf -NotePropertyValue $p.Value -Force
            $changed.Add($p.Name)
        }
    }
    return , $changed.ToArray()
}

function ConvertFrom-RbJsonc {
    <# Parses JSON that may hold whole-line // comments (Windows Terminal writes them). #>
    [CmdletBinding()]
    param([string]$Text)
    $clean = ($Text -split "`r?`n" | Where-Object { $_ -notmatch '^\s*//' }) -join "`n"
    if ([string]::IsNullOrWhiteSpace($clean)) { return [pscustomobject]@{} }
    return (ConvertFrom-Json -InputObject $clean)
}

# ---------------------------------------------------------------------------
# System helpers (read or change state)
# ---------------------------------------------------------------------------

function Test-RbAdmin {
    [CmdletBinding()]
    param()
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-RbNative {
    <#
    .SYNOPSIS
        Runs a native command with $ErrorActionPreference = Continue (5.1 turns stderr into errors)
        and returns its exit code and output lines. -Interactive leaves the console attached.
    #>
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
    <# Package IDs winget knows as installed from the winget source (via winget export). #>
    [CmdletBinding()]
    param()
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('rb-winget-' + [guid]::NewGuid().ToString('N') + '.json')
    try {
        $r = Invoke-RbNative -FilePath 'winget' -Arguments @('export', '-o', $tmp, '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')
        if (-not (Test-Path -LiteralPath $tmp)) { throw "winget export failed (exit $($r.ExitCode)): $($r.Output -join ' ')" }
        $j = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($tmp))
        $ids = foreach ($s in @($j.Sources)) { foreach ($p in @($s.Packages)) { [string]$p.PackageIdentifier } }
        return , @($ids)
    }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Get-RbInstalledProgramNames {
    <# Display names from the machine and user uninstall keys. #>
    [CmdletBinding()]
    param()
    $keys = @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
              'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
              'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*')
    $names = foreach ($k in $keys) {
        Get-ItemProperty -Path $k -ErrorAction SilentlyContinue | Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName } | ForEach-Object { [string]$_.DisplayName }
    }
    return , @($names | Sort-Object -Unique)
}

function Get-RbGitHubLatestRelease {
    <# The latest release of a public GitHub repo, read anonymously from the REST API. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Repo)
    Enable-RbTls12
    return (Invoke-RestMethod -UseBasicParsing -Headers @{ 'User-Agent' = $script:UserAgent } -Uri "https://api.github.com/repos/$Repo/releases/latest")
}

function Enable-RbTls12 {
    [CmdletBinding()]
    param()
    $tls = [Net.ServicePointManager]::SecurityProtocol
    if ($tls -ne [Net.SecurityProtocolType]::SystemDefault -and -not ($tls -band [Net.SecurityProtocolType]::Tls12)) {
        [Net.ServicePointManager]::SecurityProtocol = $tls -bor [Net.SecurityProtocolType]::Tls12
    }
}

function Save-RbDownload {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Uri, [Parameter(Mandatory)][string]$OutFile)
    Enable-RbTls12
    $old = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try { Invoke-WebRequest -UseBasicParsing -Headers @{ 'User-Agent' = $script:UserAgent } -Uri $Uri -OutFile $OutFile }
    finally { $ProgressPreference = $old }
}

# Registry, through .NET so the default value ("") and the 64-bit view work the same on 5.1 and 7.
function Get-RbRegistryKey {
    [CmdletBinding()]
    param([string]$Path, [switch]$Writable, [switch]$Create)
    $hive, $sub = $Path.Split('\', 2)
    $root = $null
    switch ($hive.ToUpperInvariant()) {
        'HKCU' { $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser, [Microsoft.Win32.RegistryView]::Registry64) }
        'HKLM' { $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64) }
        default { throw "Unsupported registry hive in $Path" }
    }
    if ($Create) { return $root.CreateSubKey($sub) }
    return $root.OpenSubKey($sub, [bool]$Writable)
}

function Get-RbRegistryValue {
    [CmdletBinding()]
    param([string]$Path, [string]$Name)
    $k = Get-RbRegistryKey -Path $Path
    if ($null -eq $k) { return $null }
    try {
        if (-not (@($k.GetValueNames()) -contains $Name)) { return $null }
        return $k.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    }
    finally { $k.Close() }
}

function Write-RbRegistryValue {
    [CmdletBinding()]
    param([string]$Path, [string]$Name, [string]$Type, $Value)
    $k = Get-RbRegistryKey -Path $Path -Create
    try {
        $kind = [Microsoft.Win32.RegistryValueKind]$Type
        $v = $Value
        if ($kind -eq [Microsoft.Win32.RegistryValueKind]::DWord) { $v = [System.Int32]$Value }
        elseif ($kind -eq [Microsoft.Win32.RegistryValueKind]::QWord) { $v = [System.Int64]$Value }
        else { $v = [string]$Value }
        $k.SetValue($Name, $v, $kind)
    }
    finally { $k.Close() }
}

# SystemParametersInfo for settings that have no reliable registry form (active window tracking).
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
    public static uint Get(uint action) {
        uint v = 0;
        if (!SpiGet(action, 0, ref v, 0)) { throw new System.ComponentModel.Win32Exception(); }
        return v;
    }
    public static void Set(uint action, uint value) {
        // SPIF_UPDATEINIFILE | SPIF_SENDCHANGE: saved in the profile and broadcast.
        if (!SpiSet(action, 0, new IntPtr((long)value), 3)) { throw new System.ComponentModel.Win32Exception(); }
    }
}
'@
    }
}

function Get-RbSettingValue {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Setting)
    if ($Setting.kind -eq 'spi') {
        Initialize-RbSpi
        return [RbSpi]::Get([uint32]$Setting.get)
    }
    return (Get-RbRegistryValue -Path $Setting.path -Name $Setting.name)
}

function Write-RbSettingValue {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Setting)
    if ($Setting.kind -eq 'spi') {
        Initialize-RbSpi
        [RbSpi]::Set([uint32]$Setting.set, [uint32]$Setting.value)
        return
    }
    Write-RbRegistryValue -Path $Setting.path -Name $Setting.name -Type $Setting.type -Value $Setting.value
}

function Find-RbVSCodeCli {
    <# code.cmd where VS Code's installers put it (never from Path, which may hold another editor's). #>
    [CmdletBinding()]
    param()
    $places = @()
    if ($env:LOCALAPPDATA) { $places += Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\bin\code.cmd' }
    if ($env:ProgramFiles) { $places += Join-Path $env:ProgramFiles 'Microsoft VS Code\bin\code.cmd' }
    return ($places | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1)
}

function Get-RbWslDistros {
    <# Registered WSL distro names (WSL_UTF8 makes wsl.exe print UTF-8 instead of UTF-16). #>
    [CmdletBinding()]
    param()
    $old = $env:WSL_UTF8
    $env:WSL_UTF8 = '1'
    try {
        $r = Invoke-RbNative -FilePath 'wsl.exe' -Arguments @('--list', '--quiet')
        if ($r.ExitCode -ne 0) { return , @() }
        return , @($r.Output | ForEach-Object { $_.Trim([char]0, ' ', "`t") } | Where-Object { $_ })
    }
    finally { $env:WSL_UTF8 = $old }
}

Export-ModuleMember -Function *-Rb*
