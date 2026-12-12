#Requires -Version 5.1
<#
.SYNOPSIS
    Read-only inventory of the Windows laptop: installed apps, packages, features,
    extensions, services, scheduled tasks, startup items, drivers, firmware and
    environment. See docs/specs/inventory-module.md.

.NOTES
    Compatible with Windows PowerShell 5.1 and PowerShell 7.
    The module never changes system state. The only side effects are the files it
    writes under the repo, a temporary file for winget export (deleted afterwards),
    and starting the named WSL distro if it was stopped (it is stopped again).
#>

Set-StrictMode -Version 1.0

$script:InvVersion = '0.1.1'
$script:Redacted = '<redacted>'
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# ---------------------------------------------------------------------------
# Category table: file name, key fields used for sorting and diffing, collector.
# ---------------------------------------------------------------------------
$script:InvCategories = [ordered]@{
    'os'                 = @{ Key = @('EditionID');                  Collector = 'Get-InvOs' }
    'hardware'           = @{ Key = @('Model');                      Collector = 'Get-InvHardware' }
    'winget'             = @{ Key = @('Id');                         Collector = 'Get-InvWinget' }
    'programs'           = @{ Key = @('Scope', 'View', 'KeyName');   Collector = 'Get-InvPrograms' }
    'appx'               = @{ Key = @('PackageFullName');            Collector = 'Get-InvAppx' }
    'appx-provisioned'   = @{ Key = @('PackageName');                Collector = 'Get-InvAppxProvisioned' }
    'features'           = @{ Key = @('FeatureName');                Collector = 'Get-InvFeatures' }
    'capabilities'       = @{ Key = @('Name');                       Collector = 'Get-InvCapabilities' }
    'wsl-distros'        = @{ Key = @('Name');                       Collector = 'Get-InvWslDistroList'; Wsl = $true }
    'wsl-packages'       = @{ Key = @('Distro', 'Package');          Collector = 'Get-InvWslPackages';   Wsl = $true }
    'wsl-tools'          = @{ Key = @('Distro', 'Tool');             Collector = 'Get-InvWslTools';      Wsl = $true }
    'vscode-extensions'  = @{ Key = @('Side', 'Editor', 'Id');       Collector = 'Get-InvVSCodeExtensions' }
    'browser-extensions' = @{ Key = @('Browser', 'Profile', 'Id');   Collector = 'Get-InvBrowserExtensions' }
    'services'           = @{ Key = @('Name');                       Collector = 'Get-InvServices' }
    'scheduled-tasks'    = @{ Key = @('Path');                       Collector = 'Get-InvScheduledTasks' }
    'startup'            = @{ Key = @('Location', 'Name');           Collector = 'Get-InvStartup' }
    'drivers'            = @{ Key = @('Inf', 'Device');              Collector = 'Get-InvDrivers' }
    'environment'        = @{ Key = @('Scope', 'Name');              Collector = 'Get-InvEnvironment' }
    'fonts'              = @{ Key = @('Scope', 'File');              Collector = 'Get-InvFonts'; Optional = $true }
}

# Derived file, built from winget + programs + appx.
$script:InvAppsKey = @('Id')

function Get-InvCategoryTable {
    <# Returns the category table (name -> key fields, collector). #>
    [CmdletBinding()]
    param()
    $script:InvCategories
}

function Get-InvVersion {
    [CmdletBinding()]
    param()
    $script:InvVersion
}

# ---------------------------------------------------------------------------
# Generic helpers
# ---------------------------------------------------------------------------

function Get-InvField {
    <# Reads a field from a hashtable/ordered dictionary or an object; $null if absent. #>
    [CmdletBinding()]
    param($Item, [string]$Name)
    if ($null -eq $Item) { return $null }
    if ($Item -is [System.Collections.IDictionary]) {
        if ($Item.Contains($Name)) { return $Item[$Name] }
        return $null
    }
    $prop = $Item.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

function Get-InvFieldNames {
    [CmdletBinding()]
    param($Item)
    if ($null -eq $Item) { return @() }
    if ($Item -is [System.Collections.IDictionary]) { return @($Item.Keys | ForEach-Object { [string]$_ }) }
    return @($Item.PSObject.Properties | ForEach-Object { $_.Name })
}

function Test-InvSkip {
    <# True when an error record came from a collector signalling "skipped" rather than "failed". #>
    [CmdletBinding()]
    param($ErrorRecord)
    $msg = [string]$ErrorRecord.Exception.Message
    return $msg.StartsWith('SKIP:')
}

function Add-InvWarning {
    [CmdletBinding()]
    param([hashtable]$Ctx, [string]$Message)
    if ($null -eq $Ctx) { return }
    $cat = [string]$Ctx.CurrentCategory
    if (-not $Ctx.Warnings.ContainsKey($cat)) {
        $Ctx.Warnings[$cat] = New-Object System.Collections.Generic.List[string]
    }
    $Ctx.Warnings[$cat].Add($Message)
}

function Format-InvDate {
    [CmdletBinding()]
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetime]) { return $Value.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture) }
    return [string]$Value
}

# ---------------------------------------------------------------------------
# Redaction
# ---------------------------------------------------------------------------

$script:SecretNamePattern = '(?i)(token|secret|passw|pwd|apikey|api_key|access_key|private_key|credential|auth|cookie)'

$script:SecretValuePatterns = @(
    'gh[pousr]_[A-Za-z0-9]{20,}',                                                   # GitHub tokens
    'github_pat_[A-Za-z0-9_]{20,}',                                                 # GitHub fine-grained tokens
    'AKIA[0-9A-Z]{16}',                                                             # AWS access key id
    'sk-(ant-)?[A-Za-z0-9_\-]{20,}',                                                # API secret keys
    'xox[abprs]-[A-Za-z0-9\-]{10,}',                                                # Slack tokens
    'tskey-[A-Za-z0-9\-]{10,}',                                                     # Tailscale auth keys
    'eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}',             # JWTs
    '(?<=://[^/\s:@]+:)[^/\s@]+(?=@)',                                            # password in user:password@ URLs
    '(?i)(?<=(password|passwd|pwd|token|secret|apikey|api-key|api_key)\s*[=:]\s*)[^\s;&"'']+',  # key=value
    '(?i)(?<=(^|\s)--?(password|passwd|pwd|token|secret|api-key|apikey)(\s+|=))[^\s"'']+',      # --password value
    '(?<![A-Za-z0-9+=])(?=[A-Za-z0-9+=]*[0-9])(?=[A-Za-z0-9+=]*[A-Za-z])[A-Za-z0-9+=]{40,}(?![A-Za-z0-9+=])'  # long key-like strings
)

function Protect-InvText {
    <#
    .SYNOPSIS
        Replaces anything that looks like a secret inside a string with <redacted>.
    #>
    [CmdletBinding()]
    param([AllowNull()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $result = $Text
    foreach ($pattern in $script:SecretValuePatterns) {
        $result = [regex]::Replace($result, $pattern, $script:Redacted)
    }
    return $result
}

function Protect-InvNamedValue {
    <#
    .SYNOPSIS
        Redacts a whole value when its name suggests a secret; otherwise redacts secret-looking parts.
    #>
    [CmdletBinding()]
    param([string]$Name, [AllowNull()][string]$Value)
    if ([string]::IsNullOrEmpty($Value)) { return $Value }
    if ($Name -match $script:SecretNamePattern) { return $script:Redacted }
    return (Protect-InvText -Text $Value)
}

# ---------------------------------------------------------------------------
# Stable JSON writer (identical output on PowerShell 5.1 and 7)
# ---------------------------------------------------------------------------

function Format-InvJsonString {
    [CmdletBinding()]
    param([string]$Text)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $Text.ToCharArray()) {
        $code = [int]$ch
        switch ($code) {
            34 { [void]$sb.Append('\"'); continue }
            92 { [void]$sb.Append('\\'); continue }
            8  { [void]$sb.Append('\b'); continue }
            12 { [void]$sb.Append('\f'); continue }
            10 { [void]$sb.Append('\n'); continue }
            13 { [void]$sb.Append('\r'); continue }
            9  { [void]$sb.Append('\t'); continue }
            default {
                if ($code -lt 32) { [void]$sb.Append(('\u{0:x4}' -f $code)) }
                else { [void]$sb.Append($ch) }
            }
        }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function ConvertTo-InvJsonText {
    <#
    .SYNOPSIS
        Serialises a value to JSON with fixed formatting: 2-space indent, keys in insertion order.
    #>
    [CmdletBinding()]
    param([AllowNull()]$Value, [int]$Indent = 0, [switch]$Compress)

    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if ($Compress) { $nl = ''; $pad = ''; $pad1 = ''; $sep = ':' }
    else { $nl = "`n"; $pad = ' ' * ($Indent * 2); $pad1 = ' ' * (($Indent + 1) * 2); $sep = ': ' }

    if ($null -eq $Value) { return 'null' }
    if ($Value -is [bool]) { if ($Value) { return 'true' } else { return 'false' } }
    if ($Value -is [string] -or $Value -is [char]) { return (Format-InvJsonString -Text ([string]$Value)) }
    if ($Value -is [datetime]) { return (Format-InvJsonString -Text ($Value.ToString('o', $inv))) }
    if ($Value -is [enum] -or $Value -is [guid] -or $Value -is [version]) { return (Format-InvJsonString -Text ([string]$Value)) }
    # Full type names: Windows PowerShell 5.1 lacks some short accelerators such as [short].
    if ($Value -is [System.Int32] -or $Value -is [System.Int64] -or $Value -is [System.Int16] -or $Value -is [System.Byte] -or
        $Value -is [System.UInt32] -or $Value -is [System.UInt64] -or $Value -is [System.UInt16] -or $Value -is [System.SByte]) {
        return $Value.ToString($inv)
    }
    if ($Value -is [System.Double] -or $Value -is [System.Single] -or $Value -is [System.Decimal]) {
        return $Value.ToString('R', $inv)
    }

    $pairs = $null
    if ($Value -is [System.Collections.IDictionary]) {
        $pairs = @(foreach ($k in $Value.Keys) { , @([string]$k, $Value[$k]) })
    }
    elseif ($Value -is [System.Management.Automation.PSCustomObject]) {
        $pairs = @(foreach ($p in $Value.PSObject.Properties) { , @($p.Name, $p.Value) })
    }
    if ($null -ne $pairs) {
        if ($pairs.Count -eq 0) { return '{}' }
        $parts = foreach ($pair in $pairs) {
            $pad1 + (Format-InvJsonString -Text $pair[0]) + $sep + (ConvertTo-InvJsonText -Value $pair[1] -Indent ($Indent + 1) -Compress:$Compress)
        }
        return '{' + $nl + ($parts -join (',' + $nl)) + $nl + $pad + '}'
    }

    if ($Value -is [System.Collections.IEnumerable]) {
        $list = @($Value)
        if ($list.Count -eq 0) { return '[]' }
        $parts = foreach ($v in $list) { $pad1 + (ConvertTo-InvJsonText -Value $v -Indent ($Indent + 1) -Compress:$Compress) }
        return '[' + $nl + ($parts -join (',' + $nl)) + $nl + $pad + ']'
    }

    return (Format-InvJsonString -Text ([string]$Value))
}

function Write-InvTextFile {
    <# Writes UTF-8 text without a byte-order mark, LF line endings. #>
    [CmdletBinding()]
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($Path, ($Text -replace "`r`n", "`n"), $script:Utf8NoBom)
}

function Write-InvJsonFile {
    [CmdletBinding()]
    param([string]$Path, [AllowNull()]$Value)
    Write-InvTextFile -Path $Path -Text ((ConvertTo-InvJsonText -Value $Value) + "`n")
}

function Read-InvJsonFile {
    <# Reads a JSON file holding an object. #>
    [CmdletBinding()]
    param([string]$Path)
    $text = [System.IO.File]::ReadAllText($Path, $script:Utf8NoBom)
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    return (ConvertFrom-Json -InputObject $text)
}

function Read-InvJsonArray {
    <#
    .SYNOPSIS
        Reads a JSON file holding an array and always returns an array.
        (ConvertFrom-Json unrolls arrays on PowerShell 7 but not on 5.1.)
    #>
    [CmdletBinding()]
    param([string]$Path)
    $text = [System.IO.File]::ReadAllText($Path, $script:Utf8NoBom)
    $list = New-Object System.Collections.Generic.List[object]
    if (-not [string]::IsNullOrWhiteSpace($text)) {
        $parsed = ConvertFrom-Json -InputObject $text
        foreach ($x in $parsed) { if ($null -ne $x) { $list.Add($x) } }
    }
    return , $list.ToArray()
}

# ---------------------------------------------------------------------------
# Sorting and de-duplication (deterministic, culture-independent)
# ---------------------------------------------------------------------------

function Get-InvKeyString {
    [CmdletBinding()]
    param($Item, [string[]]$Key)
    $parts = foreach ($k in $Key) {
        $v = Get-InvField -Item $Item -Name $k
        if ($null -eq $v) { '' } else { [string]$v }
    }
    return ($parts -join [char]31)
}

function Get-InvSortedItems {
    <# Sorts by the key fields (ordinal, case-insensitive); full JSON breaks ties so order is stable. #>
    [CmdletBinding()]
    param([object[]]$Items, [string[]]$Key)
    $arr = @($Items)
    if ($arr.Count -le 1) { return , $arr }
    # Sort a string[] of "key, full JSON, index" in place, then rebuild the item order from the index.
    # (PowerShell copies object[] arguments to .NET methods, so items can't be sorted in place.)
    $n = $arr.Count
    $keys = New-Object 'string[]' $n
    for ($i = 0; $i -lt $n; $i++) {
        $keys[$i] = (Get-InvKeyString -Item $arr[$i] -Key $Key) + [char]30 +
                    (ConvertTo-InvJsonText -Value $arr[$i] -Compress) + [char]29 + $i.ToString('D8')
    }
    [Array]::Sort($keys, [System.StringComparer]::Ordinal)
    $out = New-Object 'object[]' $n
    for ($i = 0; $i -lt $n; $i++) {
        $idx = [int]$keys[$i].Substring($keys[$i].LastIndexOf([char]29) + 1)
        $out[$i] = $arr[$idx]
    }
    return , $out
}

function Get-InvUniqueItems {
    <# Drops items whose full content is identical to an earlier item. #>
    [CmdletBinding()]
    param([object[]]$Items)
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($item in @($Items)) {
        if ($null -eq $item) { continue }
        $text = ConvertTo-InvJsonText -Value $item -Compress
        if ($seen.Add($text)) { $out.Add($item) }
    }
    return , $out.ToArray()
}

# ---------------------------------------------------------------------------
# Name matching
# ---------------------------------------------------------------------------

function Get-InvNormalizedName {
    <# Lower-case, without parenthetical text, version numbers or punctuation. #>
    [CmdletBinding()]
    param([AllowNull()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return '' }
    $n = $Name.ToLowerInvariant()
    $n = [regex]::Replace($n, '\s*\([^)]*\)', ' ')
    $n = [regex]::Replace($n, '\bv?\d+(\.\d+)+\b', ' ')
    $n = [regex]::Replace($n, '\b(x64|x86|arm64|64-bit|32-bit|64bit|32bit)\b', ' ')
    $n = [regex]::Replace($n, '[^a-z0-9]+', ' ')
    $n = [regex]::Replace($n, '\s+', ' ')
    return $n.Trim()
}

function Get-InvPublisherName {
    <# Turns a certificate subject (CN=..., O=...) into a readable publisher name. #>
    [CmdletBinding()]
    param([AllowNull()][string]$Publisher)
    if ([string]::IsNullOrWhiteSpace($Publisher)) { return $null }
    $m = [regex]::Match($Publisher, '(?:^|,\s*)O=("?)([^,"]+)\1')
    if ($m.Success) { return $m.Groups[2].Value.Trim() }
    $m = [regex]::Match($Publisher, '(?:^|,\s*)CN=("?)([^,"]+)\1')
    if ($m.Success) { return $m.Groups[2].Value.Trim() }
    return $Publisher.Trim()
}

function Merge-InvApps {
    <#
    .SYNOPSIS
        Builds one app list from winget, registry programs and Store packages.
        winget ID is the preferred identity; otherwise publisher plus normalised name.
    #>
    [CmdletBinding()]
    param([object[]]$Winget = @(), [object[]]$Programs = @(), [object[]]$Appx = @())

    $apps = [ordered]@{}
    $byName = @{}

    foreach ($w in @($Winget)) {
        if ($null -eq $w) { continue }
        $wid = [string](Get-InvField $w 'Id')
        if (-not $wid) { continue }
        $id = 'winget:' + $wid
        $wname = [string](Get-InvField $w 'Name')
        if (-not $wname) { $wname = $wid }
        $apps[$id] = [ordered]@{
            Id        = $id
            Name      = $wname
            Publisher = $null
            Version   = [string](Get-InvField $w 'Version')
            Origin    = 'winget'
            Sources   = New-Object System.Collections.Generic.List[string]
        }
        $apps[$id].Sources.Add('winget')
        $norm = Get-InvNormalizedName (Get-InvField $w 'Name')
        if ($norm -and -not $byName.ContainsKey($norm)) { $byName[$norm] = $id }
    }

    foreach ($p in @($Programs)) {
        if ($null -eq $p) { continue }
        $name = [string](Get-InvField $p 'Name')
        if (-not $name) { continue }
        $norm = Get-InvNormalizedName $name
        $publisher = [string](Get-InvField $p 'Publisher')
        if ($byName.ContainsKey($norm)) {
            $app = $apps[$byName[$norm]]
            if (-not $app.Publisher -and $publisher) { $app.Publisher = $publisher }
            if (-not $app.Sources.Contains('registry')) { $app.Sources.Add('registry') }
            continue
        }
        $id = 'manual:' + (Get-InvNormalizedName $publisher) + '|' + $norm
        if ($apps.Contains($id)) {
            if (-not $apps[$id].Sources.Contains('registry')) { $apps[$id].Sources.Add('registry') }
            continue
        }
        $apps[$id] = [ordered]@{
            Id        = $id
            Name      = $name
            Publisher = $publisher
            Version   = [string](Get-InvField $p 'Version')
            Origin    = 'manual'
            Sources   = New-Object System.Collections.Generic.List[string]
        }
        $apps[$id].Sources.Add('registry')
    }

    foreach ($x in @($Appx)) {
        if ($null -eq $x) { continue }
        if ([bool](Get-InvField $x 'IsFramework')) { continue }
        if ([bool](Get-InvField $x 'NonRemovable')) { continue }
        if ([string](Get-InvField $x 'SignatureKind') -eq 'System') { continue }
        $pname = [string](Get-InvField $x 'Name')
        if (-not $pname) { continue }
        $id = 'appx:' + $pname
        if ($apps.Contains($id)) { continue }
        $apps[$id] = [ordered]@{
            Id        = $id
            Name      = $pname
            Publisher = (Get-InvPublisherName ([string](Get-InvField $x 'Publisher')))
            Version   = [string](Get-InvField $x 'Version')
            Origin    = 'appx'
            Sources   = New-Object System.Collections.Generic.List[string]
        }
        $apps[$id].Sources.Add('appx')
    }

    $result = foreach ($id in $apps.Keys) {
        $a = $apps[$id]
        $sources = @($a.Sources.ToArray() | Sort-Object)
        [ordered]@{
            Id        = $a.Id
            Name      = $a.Name
            Publisher = $(if ($a.Publisher) { $a.Publisher } else { $null })
            Version   = $(if ($a.Version) { $a.Version } else { $null })
            Origin    = $a.Origin
            Sources   = $sources
        }
    }
    return , (Get-InvSortedItems -Items @($result) -Key $script:InvAppsKey)
}

# ---------------------------------------------------------------------------
# Windows helpers (only called on Windows)
# ---------------------------------------------------------------------------

function Test-InvAdmin {
    [CmdletBinding()]
    param()
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-InvUserContext {
    <#
    .SYNOPSIS
        Resolves the named user's SID, profile folder and registry hive for per-user data.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserName)

    $account = New-Object System.Security.Principal.NTAccount($UserName)
    $sid = $account.Translate([System.Security.Principal.SecurityIdentifier]).Value
    $profileKey = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid"
    $profilePath = (Get-ItemProperty -LiteralPath $profileKey -ErrorAction Stop).ProfileImagePath
    $currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value

    $hive = $null
    if ($sid -eq $currentSid) { $hive = 'HKCU:' }
    elseif (Test-Path -LiteralPath "Registry::HKEY_USERS\$sid") { $hive = "Registry::HKEY_USERS\$sid" }

    return @{
        UserName    = $UserName
        UserSid     = $sid
        UserProfile = $profilePath
        UserHive    = $hive
        IsCurrent   = ($sid -eq $currentSid)
    }
}

function Get-InvExePath {
    <# Extracts the executable path from a service or task command line. #>
    [CmdletBinding()]
    param([AllowNull()][string]$CommandLine)
    if ([string]::IsNullOrWhiteSpace($CommandLine)) { return $null }
    $c = $CommandLine.Trim()
    $path = $null
    if ($c.StartsWith('"')) {
        $end = $c.IndexOf('"', 1)
        if ($end -gt 1) { $path = $c.Substring(1, $end - 1) }
    }
    if (-not $path) {
        $m = [regex]::Match($c, '^(.*?\.(exe|sys|dll|com))(\s|$)', 'IgnoreCase')
        if ($m.Success) { $path = $m.Groups[1].Value } else { $path = ($c -split '\s+')[0] }
    }
    $path = [Environment]::ExpandEnvironmentVariables($path)
    $path = $path -replace '^\\\?\?\\', ''
    if ($path -match '^(?i)\\?SystemRoot\\') { $path = $path -replace '^(?i)\\?SystemRoot', $env:SystemRoot }
    if ($path -match '^(?i)System32\\') { $path = Join-Path $env:SystemRoot $path }
    return $path
}

$script:SignatureCache = @{}

function Test-InvMicrosoftSigned {
    <# True when the file has a valid Authenticode signature from Microsoft Corporation (catalog signatures included). #>
    [CmdletBinding()]
    param([AllowNull()][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    $keyPath = $Path.ToLowerInvariant()
    if ($script:SignatureCache.ContainsKey($keyPath)) { return $script:SignatureCache[$keyPath] }
    $result = $false
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        try {
            $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
            $result = ([string]$sig.Status -eq 'Valid') -and ($null -ne $sig.SignerCertificate) -and
                      ($sig.SignerCertificate.Subject -match 'O=Microsoft Corporation')
        }
        catch { Write-Verbose "Signature check failed for ${Path}: $($_.Exception.Message)" }
    }
    $script:SignatureCache[$keyPath] = $result
    return $result
}

function Get-InvFileCompany {
    [CmdletBinding()]
    param([AllowNull()][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return 'file not found' }
    try { return [string](Get-Item -LiteralPath $Path -ErrorAction Stop).VersionInfo.CompanyName }
    catch { return $null }
}

function Invoke-InvNative {
    <# Runs a native command and returns its output lines as UTF-8 text; never throws on non-zero exit. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$ArgumentList = @())
    # Windows PowerShell 5.1 turns redirected stderr into a terminating error when the
    # caller's preference is Stop; keep native commands non-terminating here.
    $ErrorActionPreference = 'Continue'
    $prev = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        $out = & $FilePath @ArgumentList 2>$null
        return @($out | ForEach-Object { ([string]$_) -replace "`0", '' })
    }
    finally { [Console]::OutputEncoding = $prev }
}

# ---------------------------------------------------------------------------
# Collectors. Each returns an array of ordered hashtables.
# A collector throws 'SKIP: reason' when its source is not present.
# ---------------------------------------------------------------------------

function Get-InvOs {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    return , @([ordered]@{
        Caption          = [string]$os.Caption
        EditionID        = [string]$cv.EditionID
        DisplayVersion   = [string]$cv.DisplayVersion
        CurrentBuild     = [string]$cv.CurrentBuild
        UBR              = [string]$cv.UBR
        InstallationType = [string]$cv.InstallationType
        Architecture     = [string]$os.OSArchitecture
    })
}

function Get-InvHardware {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem
    $bios = Get-CimInstance -ClassName Win32_BIOS
    $secureBoot = $null
    try { $secureBoot = [bool](Confirm-SecureBootUEFI -ErrorAction Stop) }
    catch { Add-InvWarning $Ctx "Secure Boot state unavailable: $($_.Exception.Message)" }
    $tpmPresent = $null; $tpmReady = $null
    try {
        $tpm = Get-Tpm -ErrorAction Stop
        $tpmPresent = [bool]$tpm.TpmPresent
        $tpmReady = [bool]$tpm.TpmReady
    }
    catch { Add-InvWarning $Ctx "TPM state unavailable: $($_.Exception.Message)" }
    return , @([ordered]@{
        Manufacturer = [string]$cs.Manufacturer
        Model        = [string]$cs.Model
        MemoryGB     = [int][math]::Round([double]$cs.TotalPhysicalMemory / 1GB)
        BiosVersion  = [string]$bios.SMBIOSBIOSVersion
        BiosDate     = (Format-InvDate $bios.ReleaseDate)
        SecureBoot   = $secureBoot
        TpmPresent   = $tpmPresent
        TpmReady     = $tpmReady
    })
}

function Get-InvWinget {
    [CmdletBinding()]
    param([hashtable]$Ctx)

    # Preferred: the Microsoft.WinGet.Client module gives names as well as IDs.
    if (Get-Module -ListAvailable -Name Microsoft.WinGet.Client) {
        Import-Module Microsoft.WinGet.Client -ErrorAction Stop
        $pkgs = @(Get-WinGetPackage -ErrorAction Stop)
        return , @(foreach ($p in $pkgs) {
            if ([string]::IsNullOrWhiteSpace([string]$p.Source)) { continue }
            [ordered]@{
                Id      = [string]$p.Id
                Name    = [string]$p.Name
                Version = [string]$p.InstalledVersion
                Source  = [string]$p.Source
            }
        })
    }

    $winget = Get-Command -Name winget.exe -ErrorAction SilentlyContinue
    if (-not $winget) { throw 'SKIP: winget not found' }
    Add-InvWarning $Ctx 'Microsoft.WinGet.Client module not installed: winget apps listed by ID only, not linked to registry names.'
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('inv-winget-' + [guid]::NewGuid().ToString('N') + '.json')
    try {
        Invoke-InvNative -FilePath $winget.Source -ArgumentList @('export', '--output', $tmp, '--include-versions', '--accept-source-agreements') | Out-Null
        if (-not (Test-Path -LiteralPath $tmp)) { throw 'winget export produced no file' }
        $json = Read-InvJsonFile -Path $tmp
        return , @(foreach ($src in @($json.Sources)) {
            foreach ($p in @($src.Packages)) {
                [ordered]@{
                    Id      = [string]$p.PackageIdentifier
                    Name    = $null
                    Version = [string]$p.Version
                    Source  = [string]$src.SourceDetails.Name
                }
            }
        })
    }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Get-InvPrograms {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $roots = New-Object System.Collections.Generic.List[hashtable]
    $roots.Add(@{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'machine'; View = '64-bit' })
    $roots.Add(@{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'machine'; View = '32-bit' })
    if ($Ctx.UserHive) {
        $roots.Add(@{ Path = "$($Ctx.UserHive)\Software\Microsoft\Windows\CurrentVersion\Uninstall"; Scope = 'user'; View = '64-bit' })
        $roots.Add(@{ Path = "$($Ctx.UserHive)\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"; Scope = 'user'; View = '32-bit' })
    }
    else {
        Add-InvWarning $Ctx "Per-user programs not read: $($Ctx.UserName)'s registry is not loaded (sign in as that user, then run again)."
    }

    $items = New-Object System.Collections.Generic.List[object]
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root.Path)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root.Path -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
            if ($null -eq $p) { continue }
            $name = [string](Get-InvField $p 'DisplayName')
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            if ([string](Get-InvField $p 'SystemComponent') -eq '1') { continue }
            if (Get-InvField $p 'ParentKeyName') { continue }
            if (@('Update', 'Hotfix', 'Security Update') -contains [string](Get-InvField $p 'ReleaseType')) { continue }
            $items.Add([ordered]@{
                Name            = $name.Trim()
                Version         = [string](Get-InvField $p 'DisplayVersion')
                Publisher       = [string](Get-InvField $p 'Publisher')
                InstallLocation = [string](Get-InvField $p 'InstallLocation')
                Scope           = $root.Scope
                View            = $root.View
                KeyName         = $key.PSChildName
            })
        }
    }
    return , $items.ToArray()
}

function Import-InvAppxModule {
    [CmdletBinding()]
    param()
    if ($PSVersionTable.PSEdition -eq 'Core') {
        Import-Module Appx -UseWindowsPowerShell -ErrorAction Stop -WarningAction SilentlyContinue
    }
}

function Get-InvAppx {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    Import-InvAppxModule
    $pkgs = @(Get-AppxPackage -AllUsers -ErrorAction Stop)
    return , @(foreach ($p in $pkgs) {
        [ordered]@{
            Name              = [string]$p.Name
            PackageFamilyName = [string]$p.PackageFamilyName
            PackageFullName   = [string]$p.PackageFullName
            Version           = [string]$p.Version
            Architecture      = [string]$p.Architecture
            Publisher         = [string]$p.Publisher
            IsFramework       = [bool]$p.IsFramework
            NonRemovable      = [bool]$p.NonRemovable
            SignatureKind     = [string]$p.SignatureKind
        }
    })
}

function Get-InvAppxProvisioned {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $pkgs = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
    return , @(foreach ($p in $pkgs) {
        [ordered]@{
            DisplayName = [string]$p.DisplayName
            PackageName = [string]$p.PackageName
            Version     = [string]$p.Version
        }
    })
}

function Get-InvFeatures {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    return , @(foreach ($f in @(Get-WindowsOptionalFeature -Online -ErrorAction Stop)) {
        [ordered]@{ FeatureName = [string]$f.FeatureName; State = [string]$f.State }
    })
}

function Get-InvCapabilities {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    return , @(foreach ($c in @(Get-WindowsCapability -Online -ErrorAction Stop)) {
        [ordered]@{ Name = [string]$c.Name; State = [string]$c.State }
    })
}

# --- WSL -------------------------------------------------------------------

function ConvertFrom-InvWslList {
    <# Parses `wsl.exe --list --verbose` output. #>
    [CmdletBinding()]
    param([string[]]$Lines)
    $result = New-Object System.Collections.Generic.List[object]
    foreach ($raw in @($Lines)) {
        $line = ([string]$raw) -replace "`0", ''
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -match '^\s*\*?\s*NAME\s+STATE\s+VERSION') { continue }
        $m = [regex]::Match($line, '^\s*(\*)?\s*(\S+)\s+(\S+(?:\s\S+)*?)\s+(\d+)\s*$')
        if (-not $m.Success) { continue }
        $result.Add([ordered]@{
            Name      = $m.Groups[2].Value
            State     = $m.Groups[3].Value
            Version   = [int]$m.Groups[4].Value
            IsDefault = $m.Groups[1].Success
        })
    }
    return , $result.ToArray()
}

$script:WslSentinel = '__INV_BEGIN__'

function Get-InvLinesAfterSentinel {
    <# Returns the output lines after the sentinel line, skipping anything a shell profile printed first. #>
    [CmdletBinding()]
    param([string[]]$Lines)
    $found = $false
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in @($Lines)) {
        if ($found) { $out.Add($l); continue }
        if (([string]$l).Trim() -eq $script:WslSentinel) { $found = $true }
    }
    return , $out.ToArray()
}

function Get-InvWslExe {
    [CmdletBinding()]
    param()
    $wsl = Join-Path $env:SystemRoot 'System32\wsl.exe'
    if (-not (Test-Path -LiteralPath $wsl)) { throw 'SKIP: WSL not installed' }
    return $wsl
}

function Get-InvWslData {
    <#
    .SYNOPSIS
        Reads the distro list, and from the named distro its packages, tool versions and
        VS Code server extensions. Cached per capture; the distro is stopped again if it was stopped.
    #>
    [CmdletBinding()]
    param([hashtable]$Ctx)
    if ($Ctx.ContainsKey('WslData')) { return $Ctx.WslData }

    $wsl = Get-InvWslExe
    $env:WSL_UTF8 = '1'
    $distros = ConvertFrom-InvWslList -Lines (Invoke-InvNative -FilePath $wsl -ArgumentList @('--list', '--verbose'))
    $data = @{ Distros = $distros; Packages = @(); Tools = @(); VSCode = @(); Distro = $null }
    $target = $distros | Where-Object { $_.Name -eq $Ctx.WslDistro } | Select-Object -First 1

    if ($null -eq $target) {
        $data.Missing = "Distro '$($Ctx.WslDistro)' not found"
        $Ctx.WslData = $data
        return $data
    }

    $d = $target.Name
    $data.Distro = $d
    $wasRunning = ($target.State -eq 'Running')
    try {
        $pkgLines = Invoke-InvNative -FilePath $wsl -ArgumentList @('-d', $d, '--exec', 'dpkg-query', '-W', '-f=${Package}|${Version}\n')
        $data.Packages = @(foreach ($l in $pkgLines) {
            $parts = $l.Split('|')
            if ($parts.Count -ge 2 -and $parts[0]) {
                [ordered]@{ Distro = $d; Package = $parts[0].Trim(); Version = $parts[1].Trim() }
            }
        })

        $tools = [ordered]@{
            'go'      = 'go version'
            'node'    = 'node --version'
            'npm'     = 'npm --version'
            'git'     = 'git --version'
            'python3' = 'python3 --version'
            'mise'    = 'mise --version'
            'gh'      = 'gh --version'
            'claude'  = 'claude --version'
        }
        # A login shell loads the profile (so mise/nvm paths are set); the sentinel separates
        # anything the profile prints from the command's own output.
        $data.Tools = @(foreach ($t in $tools.Keys) {
            $cmd = 'echo ' + $script:WslSentinel + '; ' + $tools[$t] + ' 2>/dev/null | head -n 1'
            $out = Get-InvLinesAfterSentinel -Lines (Invoke-InvNative -FilePath $wsl -ArgumentList @('-d', $d, '--exec', 'bash', '-lc', $cmd))
            $first = ($out | Where-Object { $_ -and $_.Trim() } | Select-Object -First 1)
            [ordered]@{ Distro = $d; Tool = $t; Output = $(if ($first) { $first.Trim() } else { $null }) }
        })

        $jsonCmd = 'echo ' + $script:WslSentinel + '; cat ~/.vscode-server/extensions/extensions.json 2>/dev/null'
        $jsonText = (Get-InvLinesAfterSentinel -Lines (Invoke-InvNative -FilePath $wsl -ArgumentList @('-d', $d, '--exec', 'bash', '-lc', $jsonCmd))) -join "`n"
        $fromJson = ConvertFrom-InvVSCodeExtensionsJson -Text $jsonText -Editor 'vscode-server' -Side 'wsl'
        if ($null -ne $fromJson) { $data.VSCode = $fromJson }
        else {
            $lsCmd = 'echo ' + $script:WslSentinel + '; command ls -1 ~/.vscode-server/extensions 2>/dev/null'
            $extLines = Get-InvLinesAfterSentinel -Lines (Invoke-InvNative -FilePath $wsl -ArgumentList @('-d', $d, '--exec', 'bash', '-lc', $lsCmd))
            $data.VSCode = ConvertFrom-InvExtensionFolderNames -Names $extLines -Editor 'vscode-server' -Side 'wsl'
        }
    }
    finally {
        if (-not $wasRunning) {
            Invoke-InvNative -FilePath $wsl -ArgumentList @('--terminate', $d) | Out-Null
        }
    }
    $Ctx.WslData = $data
    return $data
}

function Get-InvWslDistroList {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $data = Get-InvWslData -Ctx $Ctx
    if ($data.Missing) { Add-InvWarning $Ctx $data.Missing }
    # State (Running/Stopped) is left out: it changes without meaning.
    return , @(foreach ($x in $data.Distros) {
        [ordered]@{ Name = $x.Name; Version = $x.Version; IsDefault = $x.IsDefault }
    })
}

function Get-InvWslPackages {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $data = Get-InvWslData -Ctx $Ctx
    if ($data.Missing) { throw "SKIP: $($data.Missing)" }
    return , @($data.Packages)
}

function Get-InvWslTools {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $data = Get-InvWslData -Ctx $Ctx
    if ($data.Missing) { throw "SKIP: $($data.Missing)" }
    return , @($data.Tools)
}

# --- VS Code -----------------------------------------------------------------

function ConvertFrom-InvExtensionFolderNames {
    <# Parses VS Code extension folder names such as 'ms-python.python-2024.1.0-win32-x64'. #>
    [CmdletBinding()]
    param([string[]]$Names, [string]$Editor, [string]$Side)
    return , @(foreach ($n in @($Names)) {
        $name = ([string]$n).Trim()
        if (-not $name -or $name.StartsWith('.') -or $name -like '*.json') { continue }
        $m = [regex]::Match($name, '^(?<id>[A-Za-z0-9][A-Za-z0-9\-_]*\.[A-Za-z0-9][A-Za-z0-9\-_.]*?)-(?<ver>\d+\.\d+\.\d+.*)$')
        if (-not $m.Success) { continue }
        [ordered]@{
            Side    = $Side
            Editor  = $Editor
            Id      = $m.Groups['id'].Value.ToLowerInvariant()
            Version = $m.Groups['ver'].Value
        }
    })
}

function ConvertFrom-InvVSCodeExtensionsJson {
    <#
    .SYNOPSIS
        Parses VS Code's extensions/extensions.json, which lists the installed extensions
        (old versions left on disk are not in it). Returns $null if the text is empty or not valid.
    #>
    [CmdletBinding()]
    param([AllowNull()][string]$Text, [string]$Editor, [string]$Side)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    try { $parsed = ConvertFrom-Json -InputObject $Text } catch { return $null }
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($e in $parsed) {
        if ($null -eq $e -or $null -eq $e.identifier -or -not $e.identifier.id) { continue }
        $list.Add([ordered]@{
            Side    = $Side
            Editor  = $Editor
            Id      = ([string]$e.identifier.id).ToLowerInvariant()
            Version = [string]$e.version
        })
    }
    return , $list.ToArray()
}

function Get-InvVSCodeExtensions {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $items = New-Object System.Collections.Generic.List[object]
    $editors = [ordered]@{ 'vscode' = '.vscode\extensions'; 'vscodium' = '.vscode-oss\extensions' }
    foreach ($editor in $editors.Keys) {
        $dir = Join-Path $Ctx.UserProfile $editors[$editor]
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        $found = $null
        $jsonPath = Join-Path $dir 'extensions.json'
        if (Test-Path -LiteralPath $jsonPath) {
            $found = ConvertFrom-InvVSCodeExtensionsJson -Text ([System.IO.File]::ReadAllText($jsonPath)) -Editor $editor -Side 'windows'
        }
        if ($null -eq $found) {
            Add-InvWarning $Ctx "$editor extensions.json missing or unreadable; listed extension folders instead (may include old versions)."
            $names = @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
            $found = ConvertFrom-InvExtensionFolderNames -Names $names -Editor $editor -Side 'windows'
        }
        foreach ($e in $found) { $items.Add($e) }
    }
    if (-not $Ctx.SkipWsl) {
        try {
            $data = Get-InvWslData -Ctx $Ctx
            foreach ($e in @($data.VSCode)) { $items.Add($e) }
        }
        catch { Add-InvWarning $Ctx "WSL-side VS Code extensions not read: $($_.Exception.Message -replace '^SKIP:\s*','')" }
    }
    return , $items.ToArray()
}

# --- Browsers ----------------------------------------------------------------

function Get-InvFirefoxAddons {
    <# Reads user-installed extensions from a Firefox-family extensions.json. #>
    [CmdletBinding()]
    param([string]$ExtensionsJsonPath, [string]$Browser, [string]$ProfileName)
    $json = Read-InvJsonFile -Path $ExtensionsJsonPath
    $builtin = @('app-builtin', 'app-system-defaults', 'app-system-addons', 'app-system-share', 'app-system-local')
    return , @(foreach ($a in @($json.addons)) {
        if ([string]$a.type -ne 'extension') { continue }
        if ($builtin -contains [string]$a.location) { continue }
        $name = $null
        if ($a.defaultLocale) { $name = [string]$a.defaultLocale.name }
        [ordered]@{
            Browser = $Browser
            Profile = $ProfileName
            Id      = [string]$a.id
            Name    = $name
            Version = [string]$a.version
            Enabled = [bool]$a.active
        }
    })
}

function Resolve-InvChromiumName {
    <# Resolves __MSG_key__ extension names from _locales. #>
    [CmdletBinding()]
    param($Manifest, [string]$VersionDir)
    $name = [string]$Manifest.name
    if ($name -notmatch '^__MSG_(.+)__$') { return $name }
    $key = $Matches[1]
    $locales = @()
    if ($Manifest.default_locale) { $locales += [string]$Manifest.default_locale }
    $locales += @('en', 'en_US')
    foreach ($loc in $locales) {
        $msgFile = Join-Path $VersionDir (Join-Path '_locales' (Join-Path $loc 'messages.json'))
        if (-not (Test-Path -LiteralPath $msgFile)) { continue }
        try {
            $msgs = Read-InvJsonFile -Path $msgFile
            foreach ($p in $msgs.PSObject.Properties) {
                if ($p.Name -ieq $key) { return [string]$p.Value.message }
            }
        }
        catch { Write-Verbose "Could not read ${msgFile}: $($_.Exception.Message)" }
    }
    return $name
}

function Get-InvChromiumExtensions {
    [CmdletBinding()]
    param([string]$UserDataDir, [string]$Browser)
    $items = New-Object System.Collections.Generic.List[object]
    $profiles = @(Get-ChildItem -LiteralPath $UserDataDir -Directory -ErrorAction SilentlyContinue |
                  Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' })
    foreach ($prof in $profiles) {
        $extRoot = Join-Path $prof.FullName 'Extensions'
        if (-not (Test-Path -LiteralPath $extRoot)) { continue }
        foreach ($extDir in @(Get-ChildItem -LiteralPath $extRoot -Directory -ErrorAction SilentlyContinue)) {
            foreach ($verDir in @(Get-ChildItem -LiteralPath $extDir.FullName -Directory -ErrorAction SilentlyContinue)) {
                $manifestPath = Join-Path $verDir.FullName 'manifest.json'
                if (-not (Test-Path -LiteralPath $manifestPath)) { continue }
                try {
                    $manifest = Read-InvJsonFile -Path $manifestPath
                    $items.Add([ordered]@{
                        Browser = $Browser
                        Profile = $prof.Name
                        Id      = $extDir.Name
                        Name    = (Resolve-InvChromiumName -Manifest $manifest -VersionDir $verDir.FullName)
                        Version = [string]$manifest.version
                        Enabled = $null   # stored in the profile's preferences; not read
                    })
                }
                catch { Write-Verbose "Could not read ${manifestPath}: $($_.Exception.Message)" }
            }
        }
    }
    return , $items.ToArray()
}

function Get-InvBrowserExtensions {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $items = New-Object System.Collections.Generic.List[object]
    $roaming = Join-Path $Ctx.UserProfile 'AppData\Roaming'
    $local = Join-Path $Ctx.UserProfile 'AppData\Local'

    $firefoxFamily = [ordered]@{
        'firefox'   = (Join-Path $roaming 'Mozilla\Firefox\Profiles')
        'librewolf' = (Join-Path $roaming 'librewolf\Profiles')
    }
    foreach ($browser in $firefoxFamily.Keys) {
        $root = $firefoxFamily[$browser]
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($prof in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
            $ext = Join-Path $prof.FullName 'extensions.json'
            if (-not (Test-Path -LiteralPath $ext)) { continue }
            try { foreach ($e in (Get-InvFirefoxAddons -ExtensionsJsonPath $ext -Browser $browser -ProfileName $prof.Name)) { $items.Add($e) } }
            catch { Add-InvWarning $Ctx "Could not read ${ext}: $($_.Exception.Message)" }
        }
    }

    $chromium = [ordered]@{
        'brave'  = (Join-Path $local 'BraveSoftware\Brave-Browser\User Data')
        'edge'   = (Join-Path $local 'Microsoft\Edge\User Data')
        'chrome' = (Join-Path $local 'Google\Chrome\User Data')
    }
    foreach ($browser in $chromium.Keys) {
        $root = $chromium[$browser]
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($e in (Get-InvChromiumExtensions -UserDataDir $root -Browser $browser)) { $items.Add($e) }
    }
    return , $items.ToArray()
}

# --- Services, tasks, startup, drivers ----------------------------------------

function Get-InvServices {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($s in @(Get-CimInstance -ClassName Win32_Service -ErrorAction Stop)) {
        $exe = Get-InvExePath -CommandLine ([string]$s.PathName)
        if (Test-InvMicrosoftSigned -Path $exe) { continue }
        $items.Add([ordered]@{
            Name        = [string]$s.Name
            DisplayName = [string]$s.DisplayName
            StartMode   = [string]$s.StartMode
            PathName    = (Protect-InvText -Text ([string]$s.PathName))
            Account     = [string]$s.StartName
            Company     = (Get-InvFileCompany -Path $exe)
        })
    }
    return , $items.ToArray()
}

function Get-InvScheduledTasks {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($t in @(Get-ScheduledTask -ErrorAction Stop)) {
        if ([string]$t.TaskPath -like '\Microsoft\*') { continue }
        $actions = @(foreach ($a in @($t.Actions)) {
            $exec = [string](Get-InvField $a 'Execute')
            if ($exec) { Protect-InvText -Text (($exec + ' ' + [string](Get-InvField $a 'Arguments')).Trim()) }
            else { 'COM handler ' + [string](Get-InvField $a 'ClassId') }
        })
        $triggers = @(foreach ($tr in @($t.Triggers)) {
            if ($null -eq $tr) { continue }
            ([string]$tr.CimClass.CimClassName) -replace '^MSFT_Task', '' -replace 'Trigger$', ''
        })
        $items.Add([ordered]@{
            Path     = ([string]$t.TaskPath + [string]$t.TaskName)
            Author   = [string]$t.Author
            RunAs    = [string]$t.Principal.UserId
            Actions  = $actions
            Triggers = $triggers
            Enabled  = ([string]$t.State -ne 'Disabled')
        })
    }
    return , $items.ToArray()
}

function Get-InvShortcutCommand {
    [CmdletBinding()]
    param([string]$Path)
    try {
        $shell = New-Object -ComObject WScript.Shell
        $lnk = $shell.CreateShortcut($Path)
        return (($lnk.TargetPath + ' ' + $lnk.Arguments).Trim())
    }
    catch { return $null }
}

function Get-InvStartup {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $items = New-Object System.Collections.Generic.List[object]
    $keys = New-Object System.Collections.Generic.List[hashtable]
    foreach ($name in @('Run', 'RunOnce')) {
        $keys.Add(@{ Path = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\$name"; Label = "HKLM\...\CurrentVersion\$name" })
        $keys.Add(@{ Path = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\$name"; Label = "HKLM\...\WOW6432Node\...\$name" })
        if ($Ctx.UserHive) {
            $keys.Add(@{ Path = "$($Ctx.UserHive)\Software\Microsoft\Windows\CurrentVersion\$name"; Label = "HKCU\...\CurrentVersion\$name" })
        }
    }
    if (-not $Ctx.UserHive) { Add-InvWarning $Ctx "Per-user Run keys not read: $($Ctx.UserName)'s registry is not loaded." }

    foreach ($k in $keys) {
        if (-not (Test-Path -LiteralPath $k.Path)) { continue }
        $item = Get-Item -LiteralPath $k.Path
        foreach ($valueName in @($item.Property)) {
            $raw = [string]$item.GetValue($valueName)
            if ([string]::IsNullOrWhiteSpace($raw)) { continue }
            $items.Add([ordered]@{
                Location = $k.Label
                Name     = [string]$valueName
                Command  = (Protect-InvText -Text $raw)
            })
        }
    }

    $folders = [ordered]@{
        'Startup folder (all users)' = (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\StartUp')
        'Startup folder (user)'      = (Join-Path $Ctx.UserProfile 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup')
    }
    foreach ($label in $folders.Keys) {
        $dir = $folders[$label]
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) {
            if ($f.Name -ieq 'desktop.ini') { continue }
            $cmd = $f.FullName
            if ($f.Extension -ieq '.lnk') { $resolved = Get-InvShortcutCommand -Path $f.FullName; if ($resolved) { $cmd = $resolved } }
            $items.Add([ordered]@{ Location = $label; Name = $f.Name; Command = (Protect-InvText -Text $cmd) })
        }
    }
    return , $items.ToArray()
}

function Get-InvDrivers {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    return , @(foreach ($d in @(Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction Stop)) {
        $provider = [string]$d.DriverProviderName
        if ([string]::IsNullOrWhiteSpace($provider) -or $provider -match '^Microsoft') { continue }
        [ordered]@{
            Device   = [string]$d.DeviceName
            Class    = [string]$d.DeviceClass
            Provider = $provider
            Version  = [string]$d.DriverVersion
            Date     = (Format-InvDate $d.DriverDate)
            Inf      = [string]$d.InfName
        }
    })
}

# --- Environment, fonts ------------------------------------------------------

function ConvertTo-InvEnvItems {
    <# Turns name/value pairs into redacted environment items; PATH-like values become entry lists. #>
    [CmdletBinding()]
    param([System.Collections.IDictionary]$Variables, [string]$Scope)
    $listNames = @('Path', 'PSModulePath', 'PATHEXT')
    return , @(foreach ($name in @($Variables.Keys)) {
        $n = [string]$name
        $v = [string]$Variables[$name]
        if ($listNames -contains $n) {
            $entries = @($v.Split(';') | Where-Object { $_ } | ForEach-Object { Protect-InvText -Text $_ })
            [ordered]@{ Scope = $Scope; Name = $n; Value = $null; Entries = $entries }
        }
        else {
            [ordered]@{ Scope = $Scope; Name = $n; Value = (Protect-InvNamedValue -Name $n -Value $v); Entries = $null }
        }
    })
}

function Get-InvEnvironment {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($e in (ConvertTo-InvEnvItems -Variables ([Environment]::GetEnvironmentVariables('Machine')) -Scope 'machine')) { $items.Add($e) }

    $userVars = $null
    if ($Ctx.IsCurrent) { $userVars = [Environment]::GetEnvironmentVariables('User') }
    elseif ($Ctx.UserHive -and (Test-Path -LiteralPath "$($Ctx.UserHive)\Environment")) {
        $key = Get-Item -LiteralPath "$($Ctx.UserHive)\Environment"
        $userVars = @{}
        foreach ($vn in @($key.Property)) { $userVars[[string]$vn] = [string]$key.GetValue($vn, $null, 'DoNotExpandEnvironmentNames') }
    }
    else { Add-InvWarning $Ctx "User environment not read: $($Ctx.UserName)'s registry is not loaded." }
    if ($null -ne $userVars) {
        foreach ($e in (ConvertTo-InvEnvItems -Variables $userVars -Scope 'user')) { $items.Add($e) }
    }
    return , $items.ToArray()
}

function Get-InvFonts {
    [CmdletBinding()]
    param([hashtable]$Ctx)
    $items = New-Object System.Collections.Generic.List[object]
    $userFonts = Join-Path $Ctx.UserProfile 'AppData\Local\Microsoft\Windows\Fonts'
    if (Test-Path -LiteralPath $userFonts) {
        foreach ($f in @(Get-ChildItem -LiteralPath $userFonts -File -ErrorAction SilentlyContinue)) {
            $items.Add([ordered]@{ Scope = 'user'; File = $f.Name; Name = $null })
        }
    }
    # Machine fonts registered by full path live outside the Windows font folder (installed by apps).
    $key = Get-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts' -ErrorAction SilentlyContinue
    if ($key) {
        foreach ($vn in @($key.Property)) {
            $file = [string]$key.GetValue($vn)
            if ($file -match '^[A-Za-z]:\\' -and $file -notlike "$env:SystemRoot\Fonts\*") {
                $items.Add([ordered]@{ Scope = 'machine'; File = $file; Name = [string]$vn })
            }
        }
    }
    return , $items.ToArray()
}

# ---------------------------------------------------------------------------
# Capture
# ---------------------------------------------------------------------------

function Get-InvRepoCommit {
    [CmdletBinding()]
    param([string]$RepoRoot)
    $ErrorActionPreference = 'Continue'
    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) { return @{ Commit = $null; Dirty = $null } }
    $commit = (& git -C $RepoRoot rev-parse HEAD 2>$null)
    $status = (& git -C $RepoRoot status --porcelain 2>$null)
    return @{ Commit = $(if ($commit) { [string]$commit } else { $null }); Dirty = [bool]$status }
}

function Invoke-InvCapture {
    <#
    .SYNOPSIS
        Collects every category and writes config/inventory/<Label>/ plus reports/inventory-<Label>.md.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][string]$UserName,
        [string]$WslDistro = 'Ubuntu-24.04',
        [switch]$SkipWsl,
        [switch]$IncludeFonts,
        [switch]$Force
    )

    $outDir = Join-Path $RepoRoot (Join-Path 'config/inventory' $Label)
    if (Test-Path -LiteralPath $outDir) {
        if ($Label -eq 'baseline-0') { throw "baseline-0 already exists and is never overwritten: $outDir" }
        if (-not $Force) { throw "Capture folder already exists: $outDir (use -Force to replace it)" }
        Remove-Item -LiteralPath $outDir -Recurse -Force
    }
    # Record the repo state before any capture files exist, so they don't count as uncommitted changes.
    $repo = Get-InvRepoCommit -RepoRoot $RepoRoot
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null

    $user = Get-InvUserContext -UserName $UserName
    $ctx = @{
        UserName        = $user.UserName
        UserSid         = $user.UserSid
        UserProfile     = $user.UserProfile
        UserHive        = $user.UserHive
        IsCurrent       = $user.IsCurrent
        WslDistro       = $WslDistro
        SkipWsl         = [bool]$SkipWsl
        Warnings        = @{}
        CurrentCategory = ''
    }

    $results = New-Object System.Collections.Generic.List[object]
    $collected = @{}
    foreach ($name in $script:InvCategories.Keys) {
        $cat = $script:InvCategories[$name]
        $ctx.CurrentCategory = $name
        $entry = [ordered]@{ Name = $name; File = "$name.json"; Status = 'ok'; Count = 0; Sha256 = $null; Reason = $null; Warnings = @() }

        if ($cat.Optional -and $name -eq 'fonts' -and -not $IncludeFonts) { continue }
        if ($cat.Wsl -and $SkipWsl) {
            $entry.Status = 'skipped'; $entry.Reason = 'WSL skipped by option'; $entry.File = $null
            $results.Add($entry); continue
        }

        Write-Verbose "Collecting $name"
        $started = Get-Date
        try {
            $items = & $cat.Collector -Ctx $ctx
            $items = Get-InvUniqueItems -Items @($items)
            $items = Get-InvSortedItems -Items $items -Key $cat.Key
            $path = Join-Path $outDir "$name.json"
            Write-InvJsonFile -Path $path -Value $items
            $entry.Count = @($items).Count
            $entry.Sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
            $collected[$name] = $items
        }
        catch {
            $entry.File = $null
            if (Test-InvSkip $_) { $entry.Status = 'skipped'; $entry.Reason = ($_.Exception.Message -replace '^SKIP:\s*', '') }
            else { $entry.Status = 'failed'; $entry.Reason = $_.Exception.Message }
        }
        if ($ctx.Warnings.ContainsKey($name)) { $entry.Warnings = @($ctx.Warnings[$name].ToArray()) }
        Write-Verbose ("{0}: {1} ({2} items, {3:N1}s)" -f $name, $entry.Status, $entry.Count, ((Get-Date) - $started).TotalSeconds)
        $results.Add($entry)
    }

    # Derived app list.
    $appsEntry = [ordered]@{ Name = 'apps'; File = 'apps.json'; Status = 'ok'; Count = 0; Sha256 = $null; Reason = 'derived from winget, programs and appx'; Warnings = @() }
    try {
        $apps = Merge-InvApps -Winget @($collected['winget']) -Programs @($collected['programs']) -Appx @($collected['appx'])
        $appsPath = Join-Path $outDir 'apps.json'
        Write-InvJsonFile -Path $appsPath -Value $apps
        $appsEntry.Count = @($apps).Count
        $appsEntry.Sha256 = (Get-FileHash -LiteralPath $appsPath -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    catch { $appsEntry.Status = 'failed'; $appsEntry.File = $null; $appsEntry.Reason = $_.Exception.Message; $apps = @() }
    $results.Add($appsEntry)

    $osItem = $null
    if ($collected.ContainsKey('os') -and @($collected['os']).Count -gt 0) { $osItem = @($collected['os'])[0] }
    $manifest = [ordered]@{
        Label         = $Label
        CapturedUtc   = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        Machine       = $env:COMPUTERNAME
        User          = $UserName
        WindowsBuild  = $(if ($osItem) { "$($osItem.Caption) $($osItem.DisplayVersion) build $($osItem.CurrentBuild).$($osItem.UBR)" } else { $null })
        ScriptVersion = $script:InvVersion
        PowerShell    = $PSVersionTable.PSVersion.ToString()
        RepoCommit    = $repo.Commit
        RepoDirty     = $repo.Dirty
        Categories    = $results.ToArray()
    }
    Write-InvJsonFile -Path (Join-Path $outDir 'manifest.json') -Value $manifest

    $summaryPath = Join-Path $RepoRoot (Join-Path 'reports' "inventory-$Label.md")
    Write-InvTextFile -Path $summaryPath -Text (Format-InvCaptureSummary -Manifest $manifest -Apps $apps)

    return [pscustomobject]@{ OutputDir = $outDir; Summary = $summaryPath; Manifest = $manifest }
}

function Format-InvMdCell {
    [CmdletBinding()]
    param([AllowNull()]$Value)
    if ($null -eq $Value) { return '' }
    return (([string]$Value) -replace '\|', '\|' -replace "[`r`n]+", ' ')
}

function Format-InvCaptureSummary {
    [CmdletBinding()]
    param($Manifest, [object[]]$Apps = @())
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("# Inventory: $($Manifest.Label)")
    $lines.Add('')
    $lines.Add("| | |")
    $lines.Add("| --- | --- |")
    $lines.Add("| Captured (UTC) | $($Manifest.CapturedUtc) |")
    $lines.Add("| Machine | $(Format-InvMdCell $Manifest.Machine) |")
    $lines.Add("| User | $(Format-InvMdCell $Manifest.User) |")
    $lines.Add("| Windows | $(Format-InvMdCell $Manifest.WindowsBuild) |")
    $lines.Add("| Script version | $($Manifest.ScriptVersion) (PowerShell $($Manifest.PowerShell)) |")
    $dirty = ''
    if ($Manifest.RepoDirty) { $dirty = ' (uncommitted changes)' }
    $lines.Add("| Repo commit | $(Format-InvMdCell $Manifest.RepoCommit)$dirty |")
    $lines.Add('')
    $lines.Add('## Categories')
    $lines.Add('')
    $lines.Add('| Category | Status | Items | Notes |')
    $lines.Add('| --- | --- | --- | --- |')
    foreach ($c in $Manifest.Categories) {
        $notes = @()
        if ($c.Reason) { $notes += $c.Reason }
        $notes += @($c.Warnings)
        $lines.Add("| $($c.Name) | $($c.Status) | $($c.Count) | $(Format-InvMdCell ($notes -join '; ')) |")
    }
    $lines.Add('')
    $appList = @($Apps)
    $lines.Add("## Apps ($($appList.Count))")
    $lines.Add('')
    foreach ($origin in @('winget', 'manual', 'appx')) {
        $n = @($appList | Where-Object { (Get-InvField $_ 'Origin') -eq $origin }).Count
        $lines.Add("- ${origin}: $n")
    }
    $lines.Add('')
    $lines.Add('| Name | Publisher | Version | Origin | Id |')
    $lines.Add('| --- | --- | --- | --- | --- |')
    foreach ($a in $appList) {
        $lines.Add("| $(Format-InvMdCell (Get-InvField $a 'Name')) | $(Format-InvMdCell (Get-InvField $a 'Publisher')) | $(Format-InvMdCell (Get-InvField $a 'Version')) | $(Get-InvField $a 'Origin') | $(Format-InvMdCell (Get-InvField $a 'Id')) |")
    }
    return (($lines.ToArray() -join "`n") + "`n")
}

# ---------------------------------------------------------------------------
# Diff
# ---------------------------------------------------------------------------

function Compare-InvCategory {
    <#
    .SYNOPSIS
        Compares two item lists by key. Returns Added, Removed, Updated (Version) and Changed (other field) records.
    #>
    [CmdletBinding()]
    param([object[]]$From = @(), [object[]]$To = @(), [string[]]$Key)

    $group = {
        param($items)
        $g = @{}
        foreach ($i in @($items)) {
            if ($null -eq $i) { continue }
            $k = if ($Key) { Get-InvKeyString -Item $i -Key $Key } else { ConvertTo-InvJsonText -Value $i -Compress }
            if (-not $g.ContainsKey($k)) { $g[$k] = New-Object System.Collections.Generic.List[object] }
            $g[$k].Add($i)
        }
        $g
    }
    $fromG = & $group $From
    $toG = & $group $To
    $allKeys = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($k in $fromG.Keys) { [void]$allKeys.Add($k) }
    foreach ($k in $toG.Keys) { [void]$allKeys.Add($k) }
    $sortedKeys = [string[]]@($allKeys)
    [Array]::Sort($sortedKeys, [System.StringComparer]::Ordinal)

    $changes = New-Object System.Collections.Generic.List[object]
    foreach ($k in $sortedKeys) {
        $f = @(); if ($fromG.ContainsKey($k)) { $f = $fromG[$k].ToArray() }
        $t = @(); if ($toG.ContainsKey($k)) { $t = $toG[$k].ToArray() }
        $label = ($k -replace [char]31, ' / ')

        if ($f.Count -eq 0) {
            foreach ($i in $t) { $changes.Add([ordered]@{ Change = 'Added'; Key = $label; Field = $null; Old = $null; New = (ConvertTo-InvJsonText -Value $i -Compress) }) }
            continue
        }
        if ($t.Count -eq 0) {
            foreach ($i in $f) { $changes.Add([ordered]@{ Change = 'Removed'; Key = $label; Field = $null; Old = (ConvertTo-InvJsonText -Value $i -Compress); New = $null }) }
            continue
        }
        if ($f.Count -eq 1 -and $t.Count -eq 1) {
            $names = New-Object System.Collections.Generic.List[string]
            foreach ($n in (@(Get-InvFieldNames $f[0]) + @(Get-InvFieldNames $t[0]))) { if (-not $names.Contains($n)) { $names.Add($n) } }
            foreach ($n in $names) {
                $old = ConvertTo-InvJsonText -Value (Get-InvField $f[0] $n) -Compress
                $new = ConvertTo-InvJsonText -Value (Get-InvField $t[0] $n) -Compress
                if ($old -ceq $new) { continue }
                $kind = if ($n -eq 'Version') { 'Updated' } else { 'Changed' }
                $changes.Add([ordered]@{ Change = $kind; Key = $label; Field = $n; Old = $old; New = $new })
            }
            continue
        }
        # Several items share the key: compare as sets of whole items.
        $fTexts = @($f | ForEach-Object { ConvertTo-InvJsonText -Value $_ -Compress })
        $tTexts = @($t | ForEach-Object { ConvertTo-InvJsonText -Value $_ -Compress })
        foreach ($x in $fTexts) { if ($tTexts -cnotcontains $x) { $changes.Add([ordered]@{ Change = 'Removed'; Key = $label; Field = $null; Old = $x; New = $null }) } }
        foreach ($x in $tTexts) { if ($fTexts -cnotcontains $x) { $changes.Add([ordered]@{ Change = 'Added'; Key = $label; Field = $null; Old = $null; New = $x }) } }
    }
    return , $changes.ToArray()
}

function Get-InvCaptureFolders {
    <# Returns capture folders (those with a manifest), oldest first by capture time. #>
    [CmdletBinding()]
    param([string]$RepoRoot)
    $root = Join-Path $RepoRoot 'config/inventory'
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    $list = foreach ($d in @(Get-ChildItem -LiteralPath $root -Directory)) {
        $m = Join-Path $d.FullName 'manifest.json'
        if (-not (Test-Path -LiteralPath $m)) { continue }
        $manifest = Read-InvJsonFile -Path $m
        [pscustomobject]@{ Label = $d.Name; Path = $d.FullName; CapturedUtc = [string]$manifest.CapturedUtc }
    }
    return , @($list | Sort-Object CapturedUtc, Label)
}

function Get-InvCommittedLabels {
    [CmdletBinding()]
    param([string]$RepoRoot)
    $ErrorActionPreference = 'Continue'
    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) { return $null }
    $files = & git -C $RepoRoot ls-files -- 'config/inventory/*/manifest.json' 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    return , @($files | ForEach-Object { ($_ -split '/')[2] })
}

function Resolve-InvDiffPair {
    <# Default pair: newest capture vs the newest committed capture before it (or the previous capture). #>
    [CmdletBinding()]
    param([string]$RepoRoot, [string]$From, [string]$To)
    $folders = Get-InvCaptureFolders -RepoRoot $RepoRoot
    if (@($folders).Count -eq 0) { throw 'No captures found under config/inventory.' }
    if (-not $To) { $To = @($folders)[-1].Label }
    if (-not $From) {
        $committed = Get-InvCommittedLabels -RepoRoot $RepoRoot
        $candidates = @($folders | Where-Object { $_.Label -ne $To })
        if ($null -ne $committed) {
            $c2 = @($candidates | Where-Object { $committed -contains $_.Label })
            if ($c2.Count -gt 0) { $candidates = $c2 }
        }
        if ($candidates.Count -eq 0) { throw 'Need at least two captures to compare.' }
        $From = $candidates[-1].Label
    }
    return @{ From = $From; To = $To }
}

function Invoke-InvDiff {
    <#
    .SYNOPSIS
        Compares two captures and writes reports/diff-<From>-to-<To>.md.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepoRoot, [string]$From, [string]$To)

    $pair = Resolve-InvDiffPair -RepoRoot $RepoRoot -From $From -To $To
    $invRoot = Join-Path $RepoRoot 'config/inventory'
    $fromDir = Join-Path $invRoot $pair.From
    $toDir = Join-Path $invRoot $pair.To
    foreach ($d in @($fromDir, $toDir)) { if (-not (Test-Path -LiteralPath $d)) { throw "Capture not found: $d" } }

    $categories = [ordered]@{}
    foreach ($name in $script:InvCategories.Keys) { $categories[$name] = $script:InvCategories[$name].Key }
    $categories['apps'] = $script:InvAppsKey

    $byCategory = [ordered]@{}
    $notes = New-Object System.Collections.Generic.List[string]
    foreach ($name in $categories.Keys) {
        $fp = Join-Path $fromDir "$name.json"
        $tp = Join-Path $toDir "$name.json"
        $fe = Test-Path -LiteralPath $fp
        $te = Test-Path -LiteralPath $tp
        if (-not $fe -and -not $te) { continue }
        if ($fe -xor $te) {
            $which = if ($fe) { $pair.To } else { $pair.From }
            $notes.Add("$name was not captured in $which; not compared.")
            continue
        }
        $changes = Compare-InvCategory -From (Read-InvJsonArray $fp) -To (Read-InvJsonArray $tp) -Key $categories[$name]
        if (@($changes).Count -gt 0) { $byCategory[$name] = $changes }
    }

    $decisions = Read-InvDecisions -RepoRoot $RepoRoot
    $report = Format-InvDiffReport -Pair $pair -ByCategory $byCategory -Notes $notes.ToArray() -Decisions $decisions
    $reportPath = Join-Path $RepoRoot (Join-Path 'reports' ("diff-{0}-to-{1}.md" -f $pair.From, $pair.To))
    Write-InvTextFile -Path $reportPath -Text $report
    return [pscustomobject]@{ From = $pair.From; To = $pair.To; Report = $reportPath; Changes = $byCategory }
}

function Get-InvReviewItems {
    <# Changes that need a person's review, per the spec's Audit rules. #>
    [CmdletBinding()]
    param($ByCategory, [hashtable]$Decisions)
    $review = New-Object System.Collections.Generic.List[string]
    foreach ($name in @($ByCategory.Keys)) {
        foreach ($c in @($ByCategory[$name])) {
            if ($c.Change -ne 'Added') { continue }
            if ($name -eq 'apps') {
                $app = $c.New | ConvertFrom-Json
                if (-not $Decisions.ContainsKey([string]$app.Id)) { $review.Add("New app without a decision: $($app.Name) ($($app.Id))") }
            }
            elseif (@('services', 'scheduled-tasks', 'startup', 'browser-extensions', 'vscode-extensions') -contains $name) {
                $review.Add("New in ${name}: $($c.Key)")
            }
        }
    }
    return , $review.ToArray()
}

function Format-InvDiffReport {
    [CmdletBinding()]
    param([hashtable]$Pair, $ByCategory, [string[]]$Notes = @(), [hashtable]$Decisions = @{})
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("# Inventory diff: $($Pair.From) to $($Pair.To)")
    $lines.Add('')
    $review = Get-InvReviewItems -ByCategory $ByCategory -Decisions $Decisions
    $lines.Add("## Needs review ($(@($review).Count))")
    $lines.Add('')
    if (@($review).Count -eq 0) { $lines.Add('Nothing needs review.') }
    foreach ($r in $review) { $lines.Add("- $(Format-InvMdCell $r)") }
    $lines.Add('')
    $lines.Add('## Changes by category')
    $lines.Add('')
    if (@($ByCategory.Keys).Count -eq 0) { $lines.Add('No changes.') }
    foreach ($name in @($ByCategory.Keys)) {
        $changes = @($ByCategory[$name])
        $lines.Add("### $name ($($changes.Count))")
        $lines.Add('')
        $lines.Add('| Change | Key | Field | Old | New |')
        $lines.Add('| --- | --- | --- | --- | --- |')
        foreach ($c in $changes) {
            $lines.Add("| $($c.Change) | $(Format-InvMdCell $c.Key) | $(Format-InvMdCell $c.Field) | $(Format-InvMdCell $c.Old) | $(Format-InvMdCell $c.New) |")
        }
        $lines.Add('')
    }
    if (@($Notes).Count -gt 0) {
        $lines.Add('## Notes')
        $lines.Add('')
        foreach ($n in $Notes) { $lines.Add("- $n") }
    }
    return (($lines.ToArray() -join "`n") + "`n")
}

# ---------------------------------------------------------------------------
# Classify
# ---------------------------------------------------------------------------

$script:ValidDecisions = @('keep', 'remove', 'investigate')

function Read-InvDecisions {
    <# Returns a hashtable id -> decision record from config/apps-decisions.json (empty if missing). #>
    [CmdletBinding()]
    param([string]$RepoRoot)
    $path = Join-Path $RepoRoot 'config/apps-decisions.json'
    $map = @{}
    if (-not (Test-Path -LiteralPath $path)) { return $map }
    foreach ($d in (Read-InvJsonArray -Path $path)) {
        if ($null -eq $d -or -not $d.id) { continue }
        $map[[string]$d.id] = $d
    }
    return $map
}

function Get-InvUnclassified {
    <# Apps in a capture without a valid decision, and decisions for apps no longer present. #>
    [CmdletBinding()]
    param([object[]]$Apps, [hashtable]$Decisions)
    $present = @{}
    $unclassified = New-Object System.Collections.Generic.List[object]
    foreach ($a in @($Apps)) {
        $id = [string](Get-InvField $a 'Id')
        $present[$id] = $true
        $d = $null
        if ($Decisions.ContainsKey($id)) { $d = $Decisions[$id] }
        if ($null -eq $d -or $script:ValidDecisions -notcontains [string](Get-InvField $d 'decision')) {
            $unclassified.Add([ordered]@{
                id        = $id
                name      = (Get-InvField $a 'Name')
                publisher = (Get-InvField $a 'Publisher')
                origin    = (Get-InvField $a 'Origin')
                decision  = ''
                reason    = ''
            })
        }
    }
    $stale = @(foreach ($id in @($Decisions.Keys)) { if (-not $present.ContainsKey($id)) { $id } })
    return @{ Unclassified = $unclassified.ToArray(); Stale = @($stale | Sort-Object) }
}

function Invoke-InvClassify {
    <#
    .SYNOPSIS
        Writes proposed decision entries for unclassified apps to reports/, for review and merge
        into config/apps-decisions.json.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepoRoot, [string]$Label)
    if (-not $Label) {
        $folders = Get-InvCaptureFolders -RepoRoot $RepoRoot
        if (@($folders).Count -eq 0) { throw 'No captures found under config/inventory.' }
        $Label = @($folders)[-1].Label
    }
    $appsPath = Join-Path $RepoRoot (Join-Path 'config/inventory' (Join-Path $Label 'apps.json'))
    if (-not (Test-Path -LiteralPath $appsPath)) { throw "No apps.json in capture $Label" }
    $apps = Read-InvJsonArray -Path $appsPath
    $result = Get-InvUnclassified -Apps $apps -Decisions (Read-InvDecisions -RepoRoot $RepoRoot)

    $proposedPath = Join-Path $RepoRoot (Join-Path 'reports' "apps-decisions-proposed-$Label.json")
    Write-InvJsonFile -Path $proposedPath -Value @($result.Unclassified)

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("# App classification: $Label")
    $lines.Add('')
    $lines.Add("$(@($apps).Count) apps in the capture; $(@($result.Unclassified).Count) without a decision.")
    $lines.Add('')
    $lines.Add("Fill in ``decision`` (keep, remove or investigate) and ``reason`` for each entry in ``reports/apps-decisions-proposed-$Label.json``, then add the entries to ``config/apps-decisions.json``.")
    $lines.Add('')
    if (@($result.Unclassified).Count -gt 0) {
        $lines.Add('| Name | Publisher | Origin | Id |')
        $lines.Add('| --- | --- | --- | --- |')
        foreach ($u in $result.Unclassified) {
            $lines.Add("| $(Format-InvMdCell $u.name) | $(Format-InvMdCell $u.publisher) | $($u.origin) | $(Format-InvMdCell $u.id) |")
        }
        $lines.Add('')
    }
    if (@($result.Stale).Count -gt 0) {
        $lines.Add('## Decisions for apps no longer installed')
        $lines.Add('')
        foreach ($s in $result.Stale) { $lines.Add("- $(Format-InvMdCell $s)") }
        $lines.Add('')
    }
    $reportPath = Join-Path $RepoRoot (Join-Path 'reports' "classify-$Label.md")
    Write-InvTextFile -Path $reportPath -Text (($lines.ToArray() -join "`n") + "`n")
    return [pscustomobject]@{ Label = $Label; Proposed = $proposedPath; Report = $reportPath; Unclassified = @($result.Unclassified).Count; Stale = @($result.Stale).Count }
}

Export-ModuleMember -Function *-Inv*
