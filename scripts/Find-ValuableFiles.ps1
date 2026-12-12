#Requires -Version 5.1
<#
.SYNOPSIS
    Read-only scan for files and settings worth keeping that are NOT already safe in
    Google Drive, OneDrive, Proton Drive or a pushed git repository.

.DESCRIPTION
    Reports, without changing anything or reading file contents:
      1. Git repos (Windows and WSL) with uncommitted changes, unpushed commits, stashes or no remote
      2. Keys, certificates, password databases and VPN configs (paths only)
      3. Documents, photos, media, archives and loose code outside cloud folders and git repos
      4. Large files (virtual disks, ISOs, videos)
      5. App settings worth keeping (PowerShell profile, VS Code, Windows Terminal, Git, SSH, browsers...)
      6. Folders at the root of C: that aren't part of Windows

    Output: a Markdown summary and a CSV of every flagged file, in a folder on your Desktop.
    Not written to the repo, because it lists personal file names.

.EXAMPLE
    .\scripts\Find-ValuableFiles.ps1

.EXAMPLE
    .\scripts\Find-ValuableFiles.ps1 -WslDistro Ubuntu -LargeFileMB 200
#>
[CmdletBinding()]
param(
    [string]$Root = $env:USERPROFILE,
    [string]$OutDir = (Join-Path ([Environment]::GetFolderPath('Desktop')) ('keep-scan-' + (Get-Date -Format 'yyyyMMdd-HHmm'))),
    [string]$WslDistro = 'Ubuntu',
    [switch]$SkipWsl,
    [int]$LargeFileMB = 100
)

$ErrorActionPreference = 'Continue'
$onWindows = ($PSVersionTable.PSEdition -eq 'Desktop') -or ((Test-Path variable:IsWindows) -and $IsWindows)
if (-not $onWindows) { throw 'This script runs on Windows only.' }
$started = Get-Date

# ---------------------------------------------------------------------------
# What counts as what
# ---------------------------------------------------------------------------

$sensitiveExt = @('.kdbx', '.kdb', '.pfx', '.p12', '.pem', '.key', '.ppk', '.gpg', '.asc', '.ovpn', '.keystore', '.jks', '.p8', '.cer', '.crt')
$sensitiveNames = @('id_rsa', 'id_ed25519', 'id_ecdsa', 'id_dsa', '.env', 'wallet.dat', 'credentials', 'credentials.json', '.netrc', '.pgpass')

$kinds = [ordered]@{
    'document' = @('.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.pdf', '.txt', '.md', '.rtf', '.odt', '.ods', '.odp', '.csv', '.tex', '.one', '.pages', '.numbers', '.key')
    'photo'    = @('.jpg', '.jpeg', '.png', '.heic', '.gif', '.tif', '.tiff', '.bmp', '.webp', '.raw', '.cr2', '.cr3', '.nef', '.arw', '.dng', '.psd', '.ai', '.svg')
    'video'    = @('.mp4', '.mov', '.mkv', '.avi', '.wmv', '.m4v', '.webm')
    'audio'    = @('.mp3', '.m4a', '.flac', '.wav', '.aac', '.ogg', '.wma')
    'archive'  = @('.zip', '.7z', '.rar', '.tar', '.gz', '.tgz', '.bz2', '.xz')
    'ebook'    = @('.epub', '.mobi', '.azw3', '.djvu')
    'code'     = @('.ps1', '.psm1', '.sh', '.py', '.go', '.ts', '.js', '.m', '.mumps', '.sql', '.r', '.ipynb', '.java', '.c', '.cpp', '.cs', '.rs', '.yaml', '.yml', '.toml', '.ini', '.conf')
    'vm-disk'  = @('.vhd', '.vhdx', '.vdi', '.vmdk', '.qcow2', '.iso', '.img', '.ova')
}
$extToKind = @{}
foreach ($k in $kinds.Keys) { foreach ($e in $kinds[$k]) { if (-not $extToKind.ContainsKey($e)) { $extToKind[$e] = $k } } }

# Folder names never worth scanning (caches, tools, dependencies).
$skipNames = @('node_modules', '.git', '.cache', '.npm', '.nuget', '.gradle', '.m2', '.cargo', '.rustup', '.vscode-server',
               '__pycache__', '.venv', 'venv', '.tox', '.terraform', 'bower_components', '.yarn', '.pnpm-store',
               'scoop', '.docker', '.minikube', '.ollama', '.dotnet', '.android', '$Recycle.Bin')
# Whole subtrees of the profile handled separately (app data) or never useful.
$skipRel = @('AppData', '.vscode\extensions', '.vscode-oss\extensions', 'MicrosoftEdgeBackups', 'Searches', 'Links', 'Contacts', 'Favorites', 'Saved Games', '3D Objects')

# ---------------------------------------------------------------------------
# Cloud-synced folders
# ---------------------------------------------------------------------------

$cloudRoots = New-Object System.Collections.Generic.List[string]
foreach ($p in @($env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial)) { if ($p -and (Test-Path -LiteralPath $p)) { $cloudRoots.Add($p) } }
foreach ($n in @('My Drive', 'Google Drive', 'Proton Drive', 'OneDrive', 'Dropbox', 'Box')) {
    $p = Join-Path $Root $n
    if (Test-Path -LiteralPath $p) { $cloudRoots.Add($p) }
}
foreach ($d in @(Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'Proton Drive*' -or $_.Name -like 'OneDrive*' })) {
    if (-not $cloudRoots.Contains($d.FullName)) { $cloudRoots.Add($d.FullName) }
}
$googleDriveLetters = @()
try {
    $googleDriveLetters = @(Get-Volume -ErrorAction Stop | Where-Object { $_.FileSystemLabel -match 'Google Drive' -and $_.DriveLetter } | ForEach-Object { "$($_.DriveLetter):\" })
}
catch { Write-Verbose "Could not list volumes: $($_.Exception.Message)" }

function Test-UnderAny {
    param([string]$Path, [System.Collections.Generic.List[string]]$Roots)
    foreach ($r in $Roots) {
        if ($Path.StartsWith($r.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) -or $Path -ieq $r) { return $true }
    }
    return $false
}

# ---------------------------------------------------------------------------
# Walk the profile once
# ---------------------------------------------------------------------------

$files = New-Object System.Collections.Generic.List[object]
$repos = New-Object System.Collections.Generic.List[string]
$cloudSkipped = @{}
$errors = 0
$largeBytes = [int64]$LargeFileMB * 1MB

$stack = New-Object System.Collections.Generic.Stack[string]
$stack.Push($Root)
while ($stack.Count -gt 0) {
    $dir = $stack.Pop()
    $rel = ''
    if ($dir.Length -gt $Root.Length) { $rel = $dir.Substring($Root.Length).TrimStart('\') }
    if ($rel -and ($skipRel | Where-Object { $rel -ieq $_ -or $rel.StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) })) { continue }
    if (Test-UnderAny -Path $dir -Roots $cloudRoots) { $cloudSkipped[$dir] = $true; continue }

    try { $info = New-Object System.IO.DirectoryInfo($dir); $entries = $info.GetFileSystemInfos() }
    catch { $errors++; continue }

    if ($entries | Where-Object { $_.Name -eq '.git' }) {
        $repos.Add($dir)
        continue   # repo contents are judged by git status, not file by file
    }

    foreach ($e in $entries) {
        if ($e.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }   # junctions, symlinks, cloud placeholders
        if ($e -is [System.IO.DirectoryInfo]) {
            if ($skipNames -contains $e.Name) { continue }
            $stack.Push($e.FullName)
            continue
        }
        $ext = $e.Extension.ToLowerInvariant()
        $name = $e.Name.ToLowerInvariant()
        $kind = $null
        $isKeyFile = ($name -like 'id_*') -and ($dir -like '*\.ssh')
        if (($sensitiveExt -contains $ext) -or ($sensitiveNames -contains $name) -or $isKeyFile) { $kind = 'SENSITIVE' }
        elseif ($extToKind.ContainsKey($ext)) { $kind = $extToKind[$ext] }
        $isLarge = $e.Length -ge $largeBytes
        if (-not $kind -and -not $isLarge) { continue }
        if (-not $kind) { $kind = 'large-other' }
        $files.Add([pscustomobject]@{
            Kind     = $kind
            SizeMB   = [math]::Round($e.Length / 1MB, 1)
            Modified = $e.LastWriteTime.ToString('yyyy-MM-dd')
            Folder   = $dir
            Name     = $e.Name
            Large    = $isLarge
        })
    }
}

# ---------------------------------------------------------------------------
# Git repos on Windows
# ---------------------------------------------------------------------------

$git = Get-Command git -ErrorAction SilentlyContinue
$repoRows = New-Object System.Collections.Generic.List[object]
foreach ($r in $repos) {
    $row = [ordered]@{ Where = 'Windows'; Path = $r; Remote = ''; Uncommitted = ''; Unpushed = ''; Stashes = ''; Verdict = '' }
    if ($git) {
        $remote = (& git -C $r remote 2>$null | Select-Object -First 1)
        $row.Remote = $(if ($remote) { $remote } else { 'none' })
        $row.Uncommitted = @(& git -C $r status --porcelain 2>$null).Count
        $row.Stashes = @(& git -C $r stash list 2>$null).Count
        $unpushed = & git -C $r rev-list --count '@{u}..HEAD' 2>$null
        $row.Unpushed = $(if ($LASTEXITCODE -eq 0 -and $unpushed) { [int]$unpushed } else { 'no upstream' })
    }
    else { $row.Remote = 'git not found' }
    $safe = ($row.Remote -ne 'none') -and ($row.Uncommitted -eq 0) -and ($row.Stashes -eq 0) -and ($row.Unpushed -eq 0)
    $row.Verdict = $(if ($safe) { 'safe' } else { 'CHECK' })
    $repoRows.Add([pscustomobject]$row)
}

# ---------------------------------------------------------------------------
# Git repos inside WSL (run with WSL's own git)
# ---------------------------------------------------------------------------

$wslNote = $null
if (-not $SkipWsl) {
    $wsl = Join-Path $env:SystemRoot 'System32\wsl.exe'
    if (Test-Path -LiteralPath $wsl) {
        $bash = @'
echo __SCAN_BEGIN__
find ~ -maxdepth 6 \( -name node_modules -o -name .cache -o -name .vscode-server \) -prune -o -name .git -type d -print 2>/dev/null | while read g; do
  d=$(dirname "$g")
  r=$(git -C "$d" remote 2>/dev/null | head -n 1); [ -z "$r" ] && r=none
  u=$(git -C "$d" status --porcelain 2>/dev/null | wc -l)
  s=$(git -C "$d" stash list 2>/dev/null | wc -l)
  p=$(git -C "$d" rev-list --count @{u}..HEAD 2>/dev/null || echo "no upstream")
  echo "$d|$r|$u|$s|$p"
done
'@
        # Pass the script base64-encoded: Windows PowerShell 5.1 mangles embedded quotes in native
        # arguments, and piping text to wsl.exe adds Windows line endings that break bash.
        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes(($bash -replace "`r`n", "`n")))
        $prev = [Console]::OutputEncoding
        try {
            [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
            $out = & $wsl -d $WslDistro --exec bash -lc ('echo ' + $b64 + ' | base64 -d | bash') 2>$null
        }
        finally { [Console]::OutputEncoding = $prev }
        $begun = $false
        foreach ($line in @($out)) {
            if (-not $begun) { if (([string]$line).Trim() -eq '__SCAN_BEGIN__') { $begun = $true }; continue }
            $p = ([string]$line).Split('|')
            if ($p.Count -lt 5) { continue }
            $unp = $p[4].Trim()
            $safe = ($p[1] -ne 'none') -and ($p[2].Trim() -eq '0') -and ($p[3].Trim() -eq '0') -and ($unp -eq '0')
            $repoRows.Add([pscustomobject]@{
                Where = "WSL ($WslDistro)"; Path = $p[0]; Remote = $p[1]; Uncommitted = $p[2].Trim()
                Stashes = $p[3].Trim(); Unpushed = $unp; Verdict = $(if ($safe) { 'safe' } else { 'CHECK' })
            })
        }
        if (-not $begun) { $wslNote = "Could not read repos inside WSL distro '$WslDistro'." }
        # Files in the WSL home that aren't in repos are not scanned; an in-place upgrade keeps WSL intact.
    }
    else { $wslNote = 'WSL not installed.' }
}

# ---------------------------------------------------------------------------
# App settings worth keeping
# ---------------------------------------------------------------------------

$appData = $env:APPDATA
$localApp = $env:LOCALAPPDATA
$settingsChecks = [ordered]@{
    'PowerShell profile (5.1)'          = (Join-Path $Root 'Documents\WindowsPowerShell')
    'PowerShell profile (7)'            = (Join-Path $Root 'Documents\PowerShell')
    'Windows Terminal settings'         = (Join-Path $localApp 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json')
    'VS Code user settings & snippets'  = (Join-Path $appData 'Code\User')
    'Git global config'                 = (Join-Path $Root '.gitconfig')
    'SSH folder (keys, config)'         = (Join-Path $Root '.ssh')
    'GnuPG keys'                        = (Join-Path $appData 'gnupg')
    'Rainmeter settings'                = (Join-Path $appData 'Rainmeter')
    'Rainmeter skins'                   = (Join-Path $Root 'Documents\Rainmeter')
    'Firefox profiles (bookmarks, passwords)'        = (Join-Path $appData 'Mozilla\Firefox\Profiles')
    'Chrome profile (bookmarks, passwords)'          = (Join-Path $localApp 'Google\Chrome\User Data\Default')
    'Edge profile (bookmarks, passwords)'            = (Join-Path $localApp 'Microsoft\Edge\User Data\Default')
    'Thunderbird profiles'              = (Join-Path $appData 'Thunderbird\Profiles')
    'Docker Desktop data'               = (Join-Path $localApp 'Docker')
    'VirtualBox VMs'                    = (Join-Path $Root 'VirtualBox VMs')
    'Plex Media Server data'            = (Join-Path $localApp 'Plex Media Server')
    'Ollama models'                     = (Join-Path $Root '.ollama')
    'Sticky Notes'                      = (Join-Path $localApp 'Packages\Microsoft.MicrosoftStickyNotes_8wekyb3d8bbwe\LocalState')
}
function Get-SizeMB {
    param([string]$Path)
    try {
        if (Test-Path -LiteralPath $Path -PathType Leaf) { return [math]::Round((Get-Item -LiteralPath $Path -Force).Length / 1MB, 1) }
        $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        return [math]::Round([double]$sum / 1MB, 1)
    }
    catch { return $null }
}
$settingsRows = foreach ($k in $settingsChecks.Keys) {
    $p = $settingsChecks[$k]
    if ($p -and (Test-Path -LiteralPath $p)) { [pscustomobject]@{ Item = $k; Path = $p; SizeMB = (Get-SizeMB $p) } }
}

# Firefox profiles individually, so a profile about to be uninstalled (e.g. Nightly) is visible.
$firefoxProfiles = @()
$ffRoot = Join-Path $appData 'Mozilla\Firefox\Profiles'
if (Test-Path -LiteralPath $ffRoot) {
    $firefoxProfiles = @(Get-ChildItem -LiteralPath $ffRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        [pscustomobject]@{ Profile = $_.Name; HasBookmarks = (Test-Path (Join-Path $_.FullName 'places.sqlite')); HasPasswords = (Test-Path (Join-Path $_.FullName 'logins.json')) }
    })
}

# ---------------------------------------------------------------------------
# Folders at the root of C: that aren't Windows'
# ---------------------------------------------------------------------------

$standard = @('Windows', 'Program Files', 'Program Files (x86)', 'ProgramData', 'Users', 'PerfLogs', 'Recovery', 'System Volume Information',
              '$Recycle.Bin', '$WinREAgent', '$SysReset', '$Windows.~BT', '$Windows.~WS', 'Config.Msi', 'Documents and Settings',
              'OneDriveTemp', 'Intel', 'Dell', 'Drivers', 'MSOCache', 'inetpub', 'ESD', 'Windows.old', 'XboxGames', 'tmp', 'temp')
$rootFolders = @(Get-ChildItem -LiteralPath 'C:\' -Directory -Force -ErrorAction SilentlyContinue |
    Where-Object { $standard -notcontains $_.Name -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) } |
    ForEach-Object { [pscustomobject]@{ Folder = $_.FullName; SizeMB = (Get-SizeMB $_.FullName) } })

# ---------------------------------------------------------------------------
# Write the report
# ---------------------------------------------------------------------------

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$csvPath = Join-Path $OutDir 'flagged-files.csv'
$files | Sort-Object Kind, Folder, Name | Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding UTF8

$md = New-Object System.Collections.Generic.List[string]
$md.Add("# Files worth keeping: scan of $Root")
$md.Add('')
$md.Add("Scanned $(Get-Date -Format 'yyyy-MM-dd HH:mm') in $([math]::Round(((Get-Date) - $started).TotalSeconds)) s. Read-only; no file contents were read.")
$md.Add('')
$md.Add('Skipped as already backed up: ' + $(if ($cloudRoots.Count -or $googleDriveLetters.Count) { (@($cloudRoots) + $googleDriveLetters) -join '; ' } else { 'no cloud folders found' }))
$md.Add('')

$check = @($repoRows | Where-Object { $_.Verdict -eq 'CHECK' })
$md.Add("## 1. Git repos ($($repoRows.Count) found, $($check.Count) need a look)")
$md.Add('')
if ($wslNote) { $md.Add("Note: $wslNote"); $md.Add('') }
if ($check.Count -gt 0) {
    $md.Add('| Where | Path | Remote | Uncommitted files | Unpushed commits | Stashes |')
    $md.Add('| --- | --- | --- | --- | --- | --- |')
    foreach ($r in $check) { $md.Add("| $($r.Where) | $($r.Path) | $($r.Remote) | $($r.Uncommitted) | $($r.Unpushed) | $($r.Stashes) |") }
}
else { $md.Add('All repos are committed and pushed.') }
$md.Add('')

$sens = @($files | Where-Object { $_.Kind -eq 'SENSITIVE' })
$md.Add("## 2. Keys, certificates, password databases ($($sens.Count))")
$md.Add('')
$md.Add('Keep these somewhere safe (password manager or encrypted USB). Never commit them to git.')
$md.Add('')
foreach ($s in $sens) { $md.Add("- $($s.Folder)\$($s.Name) ($($s.Modified))") }
$md.Add('')

$md.Add('## 3. Personal files outside cloud folders and git repos, by folder')
$md.Add('')
$byFolder = $files | Where-Object { $_.Kind -ne 'SENSITIVE' } | Group-Object Folder | ForEach-Object {
    [pscustomobject]@{
        Folder = $_.Name
        Files  = $_.Count
        SizeMB = [math]::Round(($_.Group | Measure-Object SizeMB -Sum).Sum, 1)
        Kinds  = (($_.Group | Group-Object Kind | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', ')
        Newest = ($_.Group | Sort-Object Modified -Descending | Select-Object -First 1).Modified
    }
} | Sort-Object SizeMB -Descending
$md.Add('| Folder | Files | Size MB | Kinds | Newest |')
$md.Add('| --- | --- | --- | --- | --- |')
foreach ($f in @($byFolder | Select-Object -First 60)) { $md.Add("| $($f.Folder) | $($f.Files) | $($f.SizeMB) | $($f.Kinds) | $($f.Newest) |") }
if (@($byFolder).Count -gt 60) { $md.Add(''); $md.Add("$(@($byFolder).Count - 60) more folders in flagged-files.csv.") }
$md.Add('')

$large = @($files | Where-Object { $_.Large } | Sort-Object SizeMB -Descending)
$md.Add("## 4. Large files (over $LargeFileMB MB): $($large.Count)")
$md.Add('')
foreach ($l in @($large | Select-Object -First 40)) { $md.Add("- $($l.SizeMB) MB - $($l.Folder)\$($l.Name)") }
$md.Add('')

$md.Add('## 5. App settings worth keeping')
$md.Add('')
$md.Add('| Item | Path | Size MB |')
$md.Add('| --- | --- | --- |')
foreach ($s in @($settingsRows)) { $md.Add("| $($s.Item) | $($s.Path) | $($s.SizeMB) |") }
if ($firefoxProfiles.Count -gt 0) {
    $md.Add('')
    $md.Add('Firefox profiles (export bookmarks and passwords from any profile you are about to remove, e.g. Nightly):')
    $md.Add('')
    foreach ($p in $firefoxProfiles) { $md.Add("- $($p.Profile): bookmarks $($p.HasBookmarks), saved passwords $($p.HasPasswords)") }
}
$md.Add('')

$md.Add("## 6. Folders at the root of C: that aren't part of Windows ($($rootFolders.Count))")
$md.Add('')
foreach ($r in $rootFolders) { $md.Add("- $($r.Folder) ($($r.SizeMB) MB)") }
$md.Add('')
if ($errors -gt 0) { $md.Add("$errors folders could not be read (access denied); run as administrator to include them.") }

$mdPath = Join-Path $OutDir 'summary.md'
[System.IO.File]::WriteAllText($mdPath, (($md.ToArray() -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))

Write-Output "Summary: $mdPath"
Write-Output "All flagged files: $csvPath"
Write-Output ("Repos needing a look: {0}  Sensitive files: {1}  Large files: {2}" -f $check.Count, $sens.Count, $large.Count)
