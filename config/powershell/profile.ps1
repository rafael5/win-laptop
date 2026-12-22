# PowerShell 7 profile. Copied by hand to $PROFILE (docs/runbooks/apps.md).

# WinGet's links, re-made where this session cannot follow them (decision 0026). winget run
# in a normal window makes links that an administrator session (every SSH session, an admin
# window) refuses to start: "untrusted mount point", which PowerShell shows as "No application
# is associated with the specified file". A link made here, as administrator, works in both.
# First in the profile: zoxide, below, is started through one of these links.
function Repair-WingetLink {
    param([string]$Folder = (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'))
    foreach ($link in @(Get-ChildItem -LiteralPath $Folder -Filter *.exe -ErrorAction SilentlyContinue)) {
        if ($link.LinkType -ne 'SymbolicLink') { continue }
        try { [System.IO.File]::OpenRead($link.FullName).Dispose() }
        catch {
            # 0x800701C0, "untrusted mount point". A link that fails any other way is left alone.
            $inner = $_.Exception.InnerException
            if ($inner -and $inner.HResult -eq -2147024448) {
                $null = New-Item -ItemType SymbolicLink -Path $link.FullName -Target ([string]$link.Target) -Force
            }
        }
    }
}
Repair-WingetLink

# y: open Yazi; on quit, stay in the folder it was in (q). Q quits without changing folder.
function y {
    $tmp = (New-TemporaryFile).FullName
    yazi $args --cwd-file="$tmp"
    $cwd = Get-Content -Path $tmp -Encoding UTF8
    if ($cwd -and $cwd -ne $PWD.Path) {
        Set-Location -LiteralPath (Resolve-Path -LiteralPath $cwd).Path
    }
    Remove-Item -Path $tmp
}

# Oh My Posh: the prompt shows the folder, git branch and status, and how long the last
# command took (decision 0017). Before zoxide, which must hook the prompt last.
# Not in SSH sessions: Oh My Posh is a Store (MSIX) package, and one started in an SSH
# session can lock the desktop out of it (decision 0019).
if (-not $env:SSH_CONNECTION -and (Get-Command oh-my-posh -ErrorAction SilentlyContinue)) {
    oh-my-posh init pwsh | Invoke-Expression
}

# Terminal-Icons: icons and colours by file type in ls (Get-ChildItem)
if (Get-Module -ListAvailable Terminal-Icons) {
    Import-Module Terminal-Icons
}

# l, la, ll, lla: file lists named as on Linux (ls, ls -a, ls -l, ls -la), drawn by eza
# (decision 0027). ls typed at the prompt is the same list (decision 0031); in a script, a
# pipe or an assignment it is still Get-ChildItem.
# la and lla show dot files, as on Linux, and leave out what only Windows hides: NTUSER.DAT,
# AppData, the old "My Documents" links (decision 0028).
# c clears the screen; cls, cla and cll clear it, then l, la or ll, as on Linux (decision 0030).
if (Get-Command eza -ErrorAction SilentlyContinue) {
    # eza's option that leaves out the names Windows hides, without a leading dot, in the
    # folders about to be listed (the current one when none is named). Nothing when there
    # are none, or when a file is named outright.
    function Get-WindowsHiddenIgnore {
        $paths = @($args | Where-Object { $_ -is [string] -and (Test-Path -LiteralPath $_) })
        $folders = @($paths | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
        if ($paths.Count -eq 0) { $folders = @('.') }
        if ($folders.Count -eq 0) { return }
        $names = @(Get-ChildItem -LiteralPath $folders -Hidden -ErrorAction SilentlyContinue |
                ForEach-Object Name | Where-Object { $_ -notlike '.*' } | Sort-Object -Unique)
        if ($names.Count -eq 0) { return }
        # [ and ] are the only pattern characters a Windows file name can hold.
        '-I'
        ($names | ForEach-Object { $_ -replace '([\[\]])', '[$1]' }) -join '|'
    }
    function l   { eza --icons --group-directories-first @args }
    function la  { $ignore = @(Get-WindowsHiddenIgnore @args); eza -a --icons --group-directories-first @ignore @args }
    function ll  { eza -l --git --icons --group-directories-first @args }
    function lla { $ignore = @(Get-WindowsHiddenIgnore @args); eza -la --git --icons --group-directories-first @ignore @args }
    # lt: the tree. "lt" is two levels deep, "lt 3" three; a folder may follow ("lt 3 docs").
    function lt {
        $levels = 2
        $rest = @($args)
        if ($args.Count -gt 0 -and "$($args[0])" -match '^[0-9]+$') {
            $levels = $args[0]
            $rest = @($args | Select-Object -Skip 1)
        }
        eza -T -L $levels --icons --group-directories-first @rest
    }
    function c   { Clear-Host }
    # cls lists only when typed at the prompt (Runspace). In a script it just clears, as the
    # built-in alias did; the alias has to go, because an alias wins over a function.
    Remove-Item Alias:cls -Force -ErrorAction SilentlyContinue
    function cls { Clear-Host; if ($MyInvocation.CommandOrigin -eq 'Runspace') { l @args } }
    function cla { Clear-Host; la @args }
    function cll { Clear-Host; ll @args }

    # ls: eza when it is a command of its own on a typed line, with Linux options (ls -la).
    # Get-ChildItem when a script calls it, when its output goes anywhere but the screen
    # (ls | ..., $x = ls, (ls).Count), or with Get-ChildItem's own options (ls -Force).
    Remove-Item Alias:ls -Force -ErrorAction SilentlyContinue
    function ls {
        $own = @($args | Where-Object { "$_" -match '^-(Path|LiteralPath|Filter|Include|Exclude|Recurse|Depth|Force|Name|Attributes|FollowSymlink|Directory|File|Hidden|ReadOnly|System|ErrorAction):?$' })
        if ($MyInvocation.CommandOrigin -eq 'Runspace' -and $MyInvocation.PipelineLength -eq 1 -and
            $own.Count -eq 0 -and $MyInvocation.Line -match '(^|;|&&|\|\|)\s*ls(\s|;|$)') {
            $ignore = @(Get-WindowsHiddenIgnore @args)
            # Without a terminal (ssh laptop "ls") eza waits for file names unless a folder is named.
            $here = @(if ([Console]::IsInputRedirected -and -not ($args | Where-Object { "$_" -notlike '-*' })) { '.' })
            eza --icons --group-directories-first @ignore @here @args
        }
        elseif ($MyInvocation.ExpectingInput) { $input | Get-ChildItem @args }
        else { Get-ChildItem @args }
    }

    # .. ... ....: up one, two or three folders, then clear and list, as on Linux
    function ..   { Set-Location ..; Clear-Host; $PWD.Path; l }
    function ...  { Set-Location ..\..; Clear-Host; $PWD.Path; l }
    function .... { Set-Location ..\..\..; Clear-Host; $PWD.Path; l }
}

# The rest of the core shared with Linux (decision 0031). clip.exe, part of Windows, is
# the "clip" of both machines: it copies what is piped to it.
# which: where a command lives, or what an alias or function stands for
function which {
    foreach ($c in @(Get-Command @args)) { if ($c.Source -and $c.CommandType -eq 'Application') { $c.Source } else { "$($c.CommandType) $($c.Name): $($c.Definition)" } }
}
# path: the folders on the Path, one a line
function path { $env:Path -split ';' | Where-Object { $_ } }

# What the x commands below run where Windows has no program for it
# Through the Windows shell: .NET's SendToRecycleBin deletes for good in an SSH session.
function Remove-ToTrash {
    [CmdletBinding()]
    param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Path)
    $bin = (New-Object -ComObject Shell.Application).Namespace(10)
    foreach ($item in @(Resolve-Path -Path $Path | ForEach-Object ProviderPath)) {
        # No progress window (4), no error window (0x400), ask before a delete for good (0x4000)
        $bin.MoveHere($item, 0x4404)
        for ($i = 0; $i -lt 100 -and (Test-Path -LiteralPath $item); $i++) { Start-Sleep -Milliseconds 100 }
        if (Test-Path -LiteralPath $item) { Write-Error "Not moved to the Recycle Bin: $item" }
    }
}
function Get-ListeningPort {
    Get-NetTCPConnection -State Listen | Sort-Object LocalPort, LocalAddress |
        Select-Object LocalPort, LocalAddress, @{ n = 'Program'; e = { (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).Name } }
}
function Get-MyAddress {
    Get-NetIPAddress | Sort-Object InterfaceAlias, AddressFamily |
        Select-Object @{ n = 'Interface'; e = { $_.InterfaceAlias } }, @{ n = 'Address'; e = { $_.IPAddress } }
}

# zoxide: "z <part of folder name>" jumps to a folder you use often, "zi" picks from a list
if (Get-Command zoxide -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (zoxide init powershell | Out-String) })
}

# fzf: Ctrl+T inserts a file picked by fuzzy search, Ctrl+R searches command history
if (Get-Module -ListAvailable PSFzf) {
    Import-Module PSFzf
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
}

# xcheat: the whole core on one screen, the same text as on Linux
function Show-CheatSheet {
    $sheet = @'
LIST    ls l la ll lla lt       (both short, all, long, long+all, tree)
CLEAR   c cls cla cll           (clear; clear then ls, la, ll)
MOVE    .. ... ....             (up 1, 2, 3 folders)
        z docs                  (jump to a visited folder matching "docs")
        zi                      (pick a visited folder from a menu)
        y                       (file browser; q quits into that folder)
FIND    xfind xgrep xpick       (by name, in files, from a piped list)
FILE    xview xedit xopen       (show, edit, open in its default app)
        xfiles xjson xtrash     (same as y, read JSON, delete to the trash)
COPY    path | clip             (any command | clip: copies its output)
        xpaste                  (print what was copied)
SYSTEM  xtop xinfo xdisk xfree  (processes, summary, folder, drives)
NET     xports xip              (listening ports, addresses)
OTHER   xgit xgo                (git screen, same as z)
        which path              (where a command is, the search path)
HELP    x xhelp xcheat          (menu, examples: xhelp tar, this list)

        LINUX                    WINDOWS
rm      to the trash             DELETES FOR GOOD (use xtrash)
cp      asks before overwriting  overwrites
mv      asks before overwriting  overwrites
'@
    $sheet -creplace '(?m)^[A-Z]+', "`e[1m`$0`e[0m"
}

# --- x commands: one guessable prefix for every command-line tool ---------------
# The same names as on Linux (aliases/base-aliases in the zmint repo): change both together.
# To add a tool, add one line to this table. It then works as "x <name>" and
# "x<name>", and shows up in Tab completion and in the picker ("x" + Enter).
$global:XCommands = [ordered]@{
    top   = @{ Run = 'btop';      About = 'Processes and workload: CPU, memory, disk, network' }
    info  = @{ Run = 'fastfetch'; About = 'System summary: hardware, Windows version, uptime' }
    disk  = @{ Run = 'dust';      About = 'What is using disk space in this folder' }
    free  = @{ Run = 'duf';       About = 'Free space on each drive' }
    files = @{ Run = 'y';         About = 'File browser (yazi)' }
    edit  = @{ Run = 'micro';     About = 'Text editor (micro)' }
    find  = @{ Run = 'fd';        About = 'Find files by name' }
    grep  = @{ Run = 'rg';        About = 'Search inside files' }
    view  = @{ Run = 'bat';       About = 'View a file with syntax highlighting' }
    go    = @{ Run = 'z';         About = 'Jump to a folder you use often (zoxide)' }
    pick  = @{ Run = 'fzf';       About = 'Fuzzy-pick from a list piped in' }
    json  = @{ Run = 'jq';        About = 'Query and format JSON' }
    git   = @{ Run = 'lazygit';   About = 'Git screen: stage, commit, push (lazygit)' }
    trash = @{ Run = 'Remove-ToTrash'; About = 'Delete to the Recycle Bin, not for good' }
    open  = @{ Run = 'Start-Process'; About = 'Open a file, folder or address in its default app' }
    paste = @{ Run = 'Get-Clipboard'; About = 'Print the clipboard (clip copies to it)' }
    ports = @{ Run = 'Get-ListeningPort'; About = 'Listening network ports' }
    ip    = @{ Run = 'Get-MyAddress'; About = 'Network addresses of this machine' }
    help  = @{ Run = 'tldr';      About = 'Short examples for a command (tealdeer)' }
    cheat = @{ Run = 'Show-CheatSheet'; About = 'Cheat sheet: every command on one screen' }
}

function x {
    param($_Command)
    if (-not $_Command) {
        $lines = foreach ($k in $global:XCommands.Keys) { '{0,-6} {1}' -f $k, $global:XCommands[$k].About }
        if (Get-Command fzf -ErrorAction SilentlyContinue) {
            $choice = $lines | fzf --height=40% --reverse --prompt='x > '
            if ($choice) { x (($choice -split ' ')[0]) }
        } else {
            $lines
        }
        return
    }
    $entry = $global:XCommands[[string]$_Command]
    if (-not $entry) {
        Write-Host "x: no command named '$_Command'. Available:" -ForegroundColor Yellow
        foreach ($k in $global:XCommands.Keys) { '  {0,-6} {1}' -f $k, $global:XCommands[$k].About }
        return
    }
    if ($MyInvocation.ExpectingInput) { $input | & $entry.Run @args } else { & $entry.Run @args }
}

# The joined forms: xtop, xdisk, xgrep, ...
foreach ($k in $global:XCommands.Keys) {
    $body = 'if ($MyInvocation.ExpectingInput) { $input | x {0} @args } else { x {0} @args }'.Replace('{0}', $k)
    Set-Item -Path "function:global:x$k" -Value ([scriptblock]::Create($body))
}

# "x" + Space + Tab lists only these commands, each with its description
Register-ArgumentCompleter -CommandName x -ParameterName _Command -ScriptBlock {
    param($commandName, $parameterName, $wordToComplete)
    foreach ($k in $global:XCommands.Keys) {
        if ($k -like "$wordToComplete*") {
            [System.Management.Automation.CompletionResult]::new($k, $k, 'ParameterValue', $global:XCommands[$k].About)
        }
    }
}

# Tab shows every match as a menu (arrow keys to move) instead of cycling one at a time
if (Get-Module PSReadLine) {
    Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
}
