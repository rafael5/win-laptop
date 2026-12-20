#Requires -Version 5.1
<#
.SYNOPSIS
    Shared helpers for the rebuild steps in scripts/steps/. See docs/specs/rebuild-module.md.

.DESCRIPTION
    Every step script imports this module. It holds:
      - paths and names every step shares ($RbDistro, Get-RbConfigPath)
      - output and safety helpers (Write-RbItem, Assert-RbAdmin, Invoke-RbNative)
      - the settings loop used by the Desktop and Harden steps (Invoke-RbSettingsFile)
      - small wrappers around winget, the registry, SystemParametersInfo and wsl.exe

    Pure functions (no system access) are tested in tests/Rebuild.Tests.ps1:
    Get-RbAppPlan, Get-RbAppxRemovalPlan, Test-RbSettingMatch, ConvertTo-RbBase64.

    Must work on Windows PowerShell 5.1 and PowerShell 7 (CLAUDE.md, PowerShell conventions).
    Functions that return lists use a leading comma (return , $list) so a one-item or empty
    list stays a list; assign the result to a variable before counting it.
#>

Set-StrictMode -Version 1.0

# Names every step shares, exported to the step scripts. (Set-Variable, because the linter
# doesn't see that exported variables are used.)
# The one WSL distro the laptop uses (dev environment spec, decision 0005):
Set-Variable -Name RbDistro -Value 'Ubuntu-24.04'
# The Linux user inside it, chosen at Ubuntu's first start (runbook step Wsl):
Set-Variable -Name RbLinuxUser -Value 'rafael'
# Tailscale's address ranges (IPv4 and IPv6); firewall rules for SSH and RustDesk allow only these:
Set-Variable -Name RbTailnet -Value @('100.64.0.0/10', 'fd7a:115c:a1e0::/48')

# --- Paths, output, safety -------------------------------------------------------------------

function Get-RbConfigPath {
    <# Full path of a file under config/, e.g. Get-RbConfigPath 'ssh\sshd_config'. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)   # scripts/modules -> repo root
    return (Join-Path (Join-Path $root 'config') $Name)
}

function Write-RbItem {
    <# One line of step output: '  [ok] text', '  [change] text', '  [failed] text' and so on. #>
    [CmdletBinding()]
    param([string]$State, [string]$Text)
    Write-Output ('  [{0}] {1}' -f $State, $Text)
}

function Test-RbAdmin {
    <# True when this window runs as administrator. #>
    [CmdletBinding()]
    param()
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-RbAdmin {
    <# Stops the step unless it runs as administrator. Never elevates by itself (CLAUDE.md rule 2). #>
    [CmdletBinding()]
    param()
    if (-not (Test-RbAdmin)) { throw 'This needs an administrator window: open Windows Terminal with Run as administrator and run the same command.' }
}

function Test-RbTailnet {
    <#
        True when a firewall rule's remote addresses are exactly the two Tailscale ranges.
        Windows may show the IPv4 range as a mask (100.64.0.0/255.192.0.0).
    #>
    [CmdletBinding()]
    param([string[]]$Addresses)
    $all = @($Addresses) -join ','
    return (@($Addresses).Count -eq 2) -and ($all -match '100\.64\.0\.0/(10|255\.192\.0\.0)') -and ($all -match 'fd7a:115c:a1e0::/48')
}

function Invoke-RbNative {
    <#
        Runs a native program (winget, wsl.exe, icacls...) and returns its exit code and output.
        ErrorActionPreference is Continue inside, because 5.1 turns a native program's stderr
        into errors under Stop. -Interactive leaves the console attached (prompts, progress)
        and returns no output.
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

function Read-RbJsonArray {
    <# Reads a JSON file holding an array and always returns an array (5.1 and 7 differ). #>
    [CmdletBinding()]
    param([string]$Path)
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($x in (ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($Path)))) { if ($null -ne $x) { $list.Add($x) } }
    return , $list.ToArray()
}

function Read-RbText {
    <# A text file's content with LF line endings (git may check files out with CRLF). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    return (([System.IO.File]::ReadAllText($Path)) -replace "`r`n", "`n")
}

function ConvertTo-RbBase64 {
    <# UTF-8 text as base64. Used to pass scripts and files through wsl.exe unchanged. #>
    [CmdletBinding()]
    param([string]$Text)
    return [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($Text))
}

# --- Apps step -------------------------------------------------------------------------------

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
        [pscustomobject]@{ Name = [string]$a.name; Id = [string]$a.id; Source = [string]$a.source; InstallerType = [string]$a.installerType; Action = $action }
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

function Get-RbWingetInstalledIds {
    <# Package IDs winget knows are installed (from winget export). #>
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
    <# Display names of installed programs (Add/Remove Programs), for apps winget can't see. #>
    [CmdletBinding()]
    param()
    $names = Get-ItemProperty -ErrorAction SilentlyContinue -Path @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*') |
        Where-Object { $_.PSObject.Properties['DisplayName'] } | ForEach-Object { [string]$_.DisplayName }
    return , @($names | Sort-Object -Unique)
}

# --- Settings (Desktop and Harden steps) -----------------------------------------------------
#
# A settings file is a JSON array of entries like
#   { "id": "DSK-05a", "setting": "Dark mode for apps", "kind": "registry",
#     "path": "HKCU\\Software\\...", "name": "AppsUseLightTheme", "type": "DWord", "value": 0 }
# or, for kind "spi", a SystemParametersInfo get/set action pair instead of path/name/type.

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
    <# Loads a tiny C# wrapper for SystemParametersInfo (mouse-over window tracking settings). #>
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
    <# Current value of a setting entry, or $null if not set. #>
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
    <# Sets a setting entry to its value (creates the registry key if needed). #>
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

function Invoke-RbSettingsFile {
    <#
        The Desktop and Harden steps. Reports every entry of a settings file as [ok] or
        [change] (with the current and wanted value, so the output before -Apply is also the
        record for undoing a change). With -Apply it sets the entries that differ. A write
        Windows refuses (as the widgets policy was, blocked by UCPD) is reported as [failed],
        the other entries are still set, and the step then fails naming what was not set.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [switch]$Apply)
    $todo = @()
    foreach ($s in (Read-RbJsonArray $Path)) {
        $type = 'spi'
        if ($s.kind -eq 'registry') { $type = $s.type }
        $now = Get-RbSettingValue $s
        if (Test-RbSettingMatch -Desired $s.value -Current $now -Type $type) { Write-RbItem 'ok' "$($s.id) $($s.setting)" }
        else {
            $shown = 'not set'
            if ($null -ne $now) { $shown = "now $now" }
            Write-RbItem 'change' "$($s.id) $($s.setting) ($shown, wanted $($s.value))"
            $todo += $s
        }
    }
    if (-not $Apply -or -not $todo.Count) { return }
    if (@($todo | Where-Object { $_.path -like 'HKLM*' }).Count) { Assert-RbAdmin }
    $failed = @()
    foreach ($s in $todo) {
        try { Write-RbSettingValue $s }
        catch { Write-RbItem 'failed' "$($s.id) $($_.Exception.Message)"; $failed += $s.id }
    }
    if ($failed.Count) { throw "Not set: $($failed -join ', ')." }
}

# --- WSL -------------------------------------------------------------------------------------

function Get-RbWslDistros {
    <# Registered WSL distro names (WSL_UTF8 makes wsl.exe print UTF-8 instead of UTF-16). #>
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

function Invoke-RbWslRoot {
    <#
        Runs a bash script as root inside the distro and returns exit code and output.
        The script (and any arguments) travel base64-encoded: wsl.exe mangles quotes and
        line endings differently on 5.1 and 7, base64 has neither. Arguments reach the
        script as $1, $2... (bash -s); they must have no spaces or quotes, so pass text as
        base64 (ConvertTo-RbBase64) and decode it in the script.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Script, [string[]]$Arguments = @())
    $b64 = ConvertTo-RbBase64 ($Script -replace "`r`n", "`n")
    $cmd = "echo $b64 | base64 -d | bash -s -- $($Arguments -join ' ')"
    return (Invoke-RbNative -FilePath 'wsl.exe' -Arguments @('-d', $RbDistro, '-u', 'root', '--exec', 'bash', '-c', $cmd))
}

# --- Health checks (scripts/health/) ---------------------------------------------------------

$script:RbFailedCount = 0

function Write-RbCheck {
    <#
        One health-check line: [ok] when $Ok, otherwise [failed] (or the -Else state, such as
        warn). $Text says what healthy looks like; -Now adds the current value to a line that
        is not ok. [failed] lines are counted for Get-RbFailedCount.
    #>
    [CmdletBinding()]
    param([bool]$Ok, [string]$Text, [string]$Else = 'failed', [string]$Now)
    if ($Ok) { Write-RbItem 'ok' $Text; return }
    if ($Else -eq 'failed') { $script:RbFailedCount++ }
    if ($Now) { $Text = "$Text (now: $Now)" }
    Write-RbItem $Else $Text
}

function Get-RbFailedCount {
    <# How many [failed] lines Write-RbCheck has written since the module was imported. #>
    [CmdletBinding()]
    param()
    return $script:RbFailedCount
}

function Get-RbUnexpected {
    <#
        The found items that match none of the expected entries, sorted. Each expected entry
        has a 'match' wildcard pattern (-like, any case), as in config/health/settings.json.
    #>
    [CmdletBinding()]
    param([string[]]$Found, [object[]]$Expected)
    $patterns = @($Expected | ForEach-Object { [string]$_.match })
    $extra = foreach ($f in @($Found)) {
        if (-not $f) { continue }
        $hit = $false
        foreach ($p in $patterns) { if ($f -like $p) { $hit = $true; break } }
        if (-not $hit) { $f }
    }
    return , @($extra | Sort-Object -Unique)
}

function Get-RbEvents {
    <# Events matching a Get-WinEvent filter; an empty list when there are none. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Filter)
    try { return , @(Get-WinEvent -FilterHashtable $Filter -ErrorAction Stop) }
    catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { return , @() }
        throw
    }
}

function Test-RbDistroRunning {
    <# True when the Ubuntu distro runs now. The health checks never start it: they ask this first. #>
    [CmdletBinding()]
    param()
    $old = $env:WSL_UTF8
    $env:WSL_UTF8 = '1'
    try {
        $r = Invoke-RbNative -FilePath 'wsl.exe' -Arguments @('--list', '--running', '--quiet')
        return (@($r.Output | ForEach-Object { $_.Trim([char]0, ' ') }) -contains $RbDistro)
    }
    finally { $env:WSL_UTF8 = $old }
}

function ConvertFrom-RbWingetUpgrade {
    <#
        The package rows of 'winget upgrade' output: the lines between the dashes under the
        header and 'N upgrades available'. An empty list when nothing is waiting.
    #>
    [CmdletBinding()]
    param([string[]]$Lines)
    $all = @($Lines)
    $rows = @()
    $inTable = $false
    for ($i = 0; $i -lt $all.Count; $i++) {
        if (-not $inTable) { $inTable = ($all[$i] -match '^-{10,}'); continue }
        if ($all[$i] -match '^\d+ upgrades? available') { return , @($rows) }
        if ($all[$i].Trim()) { $rows += (($all[$i] -replace '\s{2,}', '  ').Trim()) }
    }
    return , @()
}

function Get-RbWingetUpgrades {
    <# Asks winget what it would upgrade: its exit code and the package rows. #>
    [CmdletBinding()]
    param()
    $w = Invoke-RbNative -FilePath 'winget' -Arguments @('upgrade', '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')
    return [pscustomobject]@{ ExitCode = $w.ExitCode; Rows = (ConvertFrom-RbWingetUpgrade $w.Output) }
}

function Get-RbOldFiles {
    <#
        The files under a folder last written at least -Days days ago (0: all files).
        Never follows links: a junction or symbolic link inside the folder is skipped, so
        nothing outside the folder is ever listed (or deleted by Remove-RbOldFiles).
    #>
    [CmdletBinding()]
    param([string]$Path, [int]$Days = 0)
    $list = New-Object System.Collections.Generic.List[object]
    if (-not $Path) { return , $list.ToArray() }
    $before = (Get-Date).AddDays(-$Days)
    $todo = New-Object System.Collections.Generic.Stack[string]
    $todo.Push($Path)
    while ($todo.Count) {
        $dir = $todo.Pop()
        foreach ($i in @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
            if ($i.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
            if ($i.PSIsContainer) { $todo.Push($i.FullName) }
            elseif ($i.LastWriteTime -le $before) { $list.Add($i) }
        }
    }
    return , $list.ToArray()
}

function Get-RbFolderMB {
    <# Size in MB of the files under a folder (of those at least -Days days old); 0 if it can't be read. #>
    [CmdletBinding()]
    param([string]$Path, [int]$Days = 0)
    $files = Get-RbOldFiles -Path $Path -Days $Days
    $sum = ($files | Measure-Object -Property Length -Sum).Sum
    return [int][Math]::Round([double]$sum / 1MB)
}

function Remove-RbOldFiles {
    <#
        Deletes the files Get-RbOldFiles lists and returns the MB freed. Files in use are
        left; folders are left (empty ones cost nothing).
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][int]$Days)
    $freed = 0
    if (-not $PSCmdlet.ShouldProcess($Path, "Delete files older than $Days days")) { return 0 }
    foreach ($f in (Get-RbOldFiles -Path $Path -Days $Days)) {
        $size = $f.Length
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $f.FullName)) { $freed += $size }
    }
    return [int][Math]::Round([double]$freed / 1MB)
}

function Get-RbHealthSettings {
    <# config/health/settings.json: thresholds and expected lists for the health checks. #>
    [CmdletBinding()]
    param()
    return (ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText((Get-RbConfigPath 'health\settings.json'))))
}

Export-ModuleMember -Function *-Rb* -Variable RbDistro, RbLinuxUser, RbTailnet
