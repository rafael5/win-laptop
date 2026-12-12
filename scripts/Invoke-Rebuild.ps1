#Requires -Version 5.1
<#
.SYNOPSIS
    Rebuilds the laptop from the repo after a clean install of Windows 11 Pro.
    See docs/specs/rebuild-module.md and docs/runbooks/clean-install-windows-11.md.

.DESCRIPTION
    Each step first reports what it would change (audit). Nothing changes without -Apply.

    Apps        Installs config/apps.json (winget; RustDesk from GitHub, digest-checked) and
                removes the Store packages in config/appx-remove.json.            Admin.
    Firmware    Dell Command | Update: lists, then applies, BIOS and driver updates. Admin.
    Desktop     Desktop settings from config/desktop/settings.json, StartAllBack settings and
                the Rainmeter layout from config/desktop/. HKLM settings need admin.
                -Export saves StartAllBack's settings and the Rainmeter layout into the repo.
    Terminal    Merges config/terminal/settings.json into Windows Terminal's settings.
    VSCode      Installs the VS Code extensions in config/vscode/extensions.json.
    Wsl         WSL platform, .wslconfig, Ubuntu-24.04, /etc/wsl.conf, then the vista-forge
                VistA setup inside Ubuntu (Docker, toolkit, disposable VistA).     Admin.
    VistaForge  Installs the latest vista-forge toolkit on Windows with its own installer
                (checksum-checked; adds the VS Code extensions).

    Logs go to %ProgramData%\win-laptop\logs.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Apps            # audit: what would change
.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply     # make the changes
.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Desktop -Export # save StartAllBack and Rainmeter settings to config/desktop
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Apps', 'Firmware', 'Desktop', 'Terminal', 'VSCode', 'Wsl', 'VistaForge')]
    [string]$Step,

    [switch]$Apply,

    # Desktop only: save StartAllBack's settings and the Rainmeter layout into config/desktop.
    [switch]$Export,

    [string]$WslDistro = 'Ubuntu-24.04',

    # Wsl only: options passed to setup-wsl-vista-dev.sh, such as '--port 9431'.
    [string]$VistaSetupArgs = '',

    # VistaForge only: install this release (such as 0.1.18) instead of the newest.
    [string]$ToolkitVersion = '',

    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$onWindows = ($PSVersionTable.PSEdition -eq 'Desktop') -or ((Test-Path variable:IsWindows) -and $IsWindows)
if (-not $onWindows) { throw 'This script runs on Windows only.' }

Import-Module (Join-Path $PSScriptRoot 'modules\Rebuild.psm1') -Force

$toolkitRaw = 'https://raw.githubusercontent.com/vista-forge/toolkit-releases/main'
$isAdmin = Test-RbAdmin
$mode = 'audit'
if ($Apply) { $mode = 'apply' }
if ($Export) { $mode = 'export' }

function Write-Section([string]$Text) { Write-Output ''; Write-Output "== $Text" }
function Write-Item([string]$State, [string]$Text) { Write-Output ('  [{0}] {1}' -f $State, $Text) }
function Assert-Admin([string]$Why) {
    if (-not $isAdmin) { throw "This needs an administrator window: $Why. Open Windows Terminal with Run as administrator and run the same command." }
}

$logDir = Join-Path $env:ProgramData 'win-laptop\logs'
$transcript = $false
try {
    if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    Start-Transcript -Path (Join-Path $logDir ('rebuild-{0}-{1}-{2}.log' -f $Step.ToLowerInvariant(), $mode, (Get-Date -Format 'yyyyMMdd-HHmmss'))) | Out-Null
    $transcript = $true
}
catch { Write-Warning "Could not start a log transcript: $($_.Exception.Message)" }

try {
    if ($Export -and $Step -ne 'Desktop') { throw '-Export is only for -Step Desktop.' }
    if ($Export -and $Apply) { throw 'Give -Export or -Apply, not both.' }
    Write-Output ("Invoke-Rebuild: step {0}, {1}{2}" -f $Step, $mode, $(if ($mode -eq 'audit') { ' (nothing is changed; add -Apply to change it)' } else { '' }))

    switch ($Step) {

        # -------------------------------------------------------------------
        'Apps' {
            if ($Apply) { Assert-Admin 'installing apps for all users and removing Store packages' }
            $apps = Read-RbJsonArray -Path (Join-Path $RepoRoot 'config\apps.json')
            $plan = Get-RbAppPlan -Apps $apps -InstalledIds (Get-RbWingetInstalledIds) -InstalledNames (Get-RbInstalledProgramNames)

            Write-Section 'Apps (config/apps.json)'
            foreach ($p in $plan) {
                $what = $p.Name
                if ($p.Id) { $what += " [$($p.Id)]" }
                switch ($p.Action) {
                    'present' { Write-Item 'ok' $what }
                    'install' { Write-Item 'install' $what }
                    'github' { Write-Item 'install' "$what from $($p.Source)" }
                    default { Write-Item 'other' "$what : $($p.Source) (another step)" }
                }
            }

            $removeList = Read-RbJsonArray -Path (Join-Path $RepoRoot 'config\appx-remove.json')
            if ($isAdmin) {
                $installedAppx = @(Get-AppxPackage -AllUsers | ForEach-Object { $_.Name }) +
                                 @(Get-AppxProvisionedPackage -Online | ForEach-Object { $_.DisplayName })
            }
            else {
                $installedAppx = @(Get-AppxPackage | ForEach-Object { $_.Name })
                Write-Output '  (not elevated: Store packages listed for this user only)'
            }
            $appxPlan = Get-RbAppxRemovalPlan -RemoveList $removeList -InstalledNames @($installedAppx | Sort-Object -Unique)
            Write-Section 'Bundled Store apps to remove (config/appx-remove.json)'
            if ($appxPlan.Count -eq 0) { Write-Item 'ok' 'none installed' }
            foreach ($x in $appxPlan) { Write-Item 'remove' "$($x.Name) ($($x.What))" }

            if ($Apply) {
                foreach ($p in @($plan | Where-Object { $_.Action -eq 'install' })) {
                    Write-Output "Installing $($p.Name) with winget..."
                    $r = Invoke-RbNative -FilePath 'winget' -Arguments @('install', '--id', $p.Id, '--exact', '--source', 'winget', '--silent',
                        '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
                    if ($r.ExitCode -ne 0) { Write-Warning "winget could not install $($p.Id) (exit $($r.ExitCode)): $(($r.Output | Select-Object -Last 3) -join ' ')" }
                }
                foreach ($p in @($plan | Where-Object { $_.Action -eq 'github' })) {
                    if ($p.Name -ne 'RustDesk') { Write-Warning "No GitHub installer rule for $($p.Name)"; continue }
                    $rel = Get-RbGitHubLatestRelease -Repo 'rustdesk/rustdesk'
                    $asset = Select-RbReleaseAsset -Assets $rel.assets -Pattern '^rustdesk-[0-9.]+-x86_64\.msi$'
                    if ($null -eq $asset) { Write-Warning "RustDesk $($rel.tag_name) has no x86_64 .msi; install it by hand."; continue }
                    $msi = Join-Path ([System.IO.Path]::GetTempPath()) $asset.name
                    Save-RbDownload -Uri $asset.browser_download_url -OutFile $msi
                    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $msi).Hash
                    $digest = $null
                    if ($asset.PSObject.Properties['digest']) { $digest = [string]$asset.digest }
                    if (-not (Test-RbDigestMatch -Digest $digest -Sha256 $hash)) {
                        Remove-Item -LiteralPath $msi -Force
                        throw "RustDesk download $($asset.name) does not match GitHub's digest ($digest vs sha256:$hash); nothing was installed."
                    }
                    Write-Output "Installing $($asset.name) (sha256 matches GitHub's digest)..."
                    $r = Invoke-RbNative -FilePath 'msiexec.exe' -Arguments @('/i', $msi, '/qn', '/norestart')
                    Remove-Item -LiteralPath $msi -Force -ErrorAction SilentlyContinue
                    if ($r.ExitCode -notin @(0, 3010)) { Write-Warning "RustDesk installer exit code $($r.ExitCode)" }
                }
                foreach ($x in $appxPlan) {
                    Write-Output "Removing $($x.Name)..."
                    try {
                        Get-AppxPackage -AllUsers -Name $x.Name | Remove-AppxPackage -AllUsers -ErrorAction Stop
                        Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -eq $x.Name } |
                            ForEach-Object { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Stop | Out-Null }
                    }
                    catch { Write-Warning "Could not remove $($x.Name): $($_.Exception.Message)" }
                }
                Write-Output 'Apps step applied. Run it again without -Apply to check.'
            }
        }

        # -------------------------------------------------------------------
        'Firmware' {
            Assert-Admin 'Dell Command | Update needs administrator rights'
            $dcu = @('C:\Program Files\Dell\CommandUpdate\dcu-cli.exe', 'C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe') |
                Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
            if (-not $dcu) { throw 'Dell Command | Update is not installed: run -Step Apps -Apply first.' }
            Write-Section 'Dell updates available'
            $scan = Invoke-RbNative -FilePath $dcu -Arguments @('/scan')
            $scan.Output | ForEach-Object { Write-Output "  $_" }
            if ($Apply) {
                # BitLocker, if on, is suspended for one restart so a BIOS update does not ask for the recovery key.
                Write-Output 'Applying updates (no automatic restart)...'
                $r = Invoke-RbNative -FilePath $dcu -Arguments @('/applyUpdates', '-reboot=disable', '-autoSuspendBitLocker=enable')
                $r.Output | ForEach-Object { Write-Output "  $_" }
                switch ($r.ExitCode) {
                    0 { Write-Output 'Updates applied.' }
                    1 { Write-Output 'Updates applied; restart Windows to finish.' }
                    5 { Write-Output 'Updates applied; restart Windows to finish.' }
                    500 { Write-Output 'No updates to apply.' }
                    default { Write-Warning "dcu-cli exit code $($r.ExitCode)" }
                }
            }
        }

        # -------------------------------------------------------------------
        'Desktop' {
            $desktopDir = Join-Path $RepoRoot 'config\desktop'
            $sabFile = Join-Path $desktopDir 'startallback.reg'
            $rmRepo = Join-Path $desktopDir 'rainmeter\Rainmeter.ini'
            $rmLive = Join-Path $env:APPDATA 'Rainmeter\Rainmeter.ini'

            if ($Export) {
                Write-Section 'Export to config/desktop'
                $sabKey = Get-RbRegistryKey -Path 'HKCU\Software\StartIsBack'
                if ($null -ne $sabKey) {
                    $sabKey.Close()
                    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('rb-sab-' + [guid]::NewGuid().ToString('N') + '.reg')
                    $r = Invoke-RbNative -FilePath 'reg.exe' -Arguments @('export', 'HKCU\Software\StartIsBack', $tmp, '/y')
                    if ($r.ExitCode -ne 0) { throw "reg export failed: $($r.Output -join ' ')" }
                    $safe = ConvertTo-RbSafeRegExport -Text ([System.IO.File]::ReadAllText($tmp, [System.Text.Encoding]::Unicode))
                    Remove-Item -LiteralPath $tmp -Force
                    Write-RbTextFile -Path $sabFile -Text ($safe.Text.TrimEnd() + "`r`n") -Crlf
                    Write-Item 'saved' 'StartAllBack settings -> config/desktop/startallback.reg'
                    foreach ($n in $safe.Removed) { Write-Item 'left out' "value '$n' (might hold a licence or personal data)" }
                }
                else { Write-Item 'skip' 'StartAllBack is not set up for this user' }
                if (Test-Path -LiteralPath $rmLive) {
                    $ini = [System.IO.File]::ReadAllText($rmLive) -split "`r?`n" | Where-Object { $_ -notmatch '^SkinPath=' }
                    Write-RbTextFile -Path $rmRepo -Text (($ini -join "`r`n").TrimEnd() + "`r`n") -Crlf
                    Write-Item 'saved' 'Rainmeter layout -> config/desktop/rainmeter/Rainmeter.ini (SkinPath left out)'
                }
                else { Write-Item 'skip' 'no Rainmeter.ini for this user' }
                Write-Output 'Review the files with git diff before committing.'
                break
            }

            $settings = Read-RbJsonArray -Path (Join-Path $desktopDir 'settings.json')
            Write-Section 'Desktop settings (config/desktop/settings.json)'
            $todo = New-Object System.Collections.Generic.List[object]
            foreach ($s in $settings) {
                $type = 'spi'
                if ($s.kind -eq 'registry') { $type = [string]$s.type }
                $cur = $null
                try { $cur = Get-RbSettingValue -Setting $s } catch { $cur = $null }
                if (Test-RbSettingMatch -Desired $s.value -Current $cur -Type $type) { Write-Item 'ok' "$($s.id) $($s.setting)" }
                else {
                    $shown = $cur
                    if ($null -eq $cur) { $shown = 'not set' } elseif ([string]$cur -eq '') { $shown = '(empty)' }
                    $want = $s.value
                    if ([string]$want -eq '') { $want = '(empty)' }
                    Write-Item 'change' "$($s.id) $($s.setting): $shown -> $want"
                    $todo.Add($s)
                }
            }
            $sabInstalled = Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'StartAllBack')
            Write-Section 'StartAllBack (Windows 10 Start menu and taskbar at the top)'
            if (-not $sabInstalled) { Write-Item 'missing' 'StartAllBack is not installed: run -Step Apps -Apply first' }
            elseif (Test-Path -LiteralPath $sabFile) { Write-Item 'import' 'config/desktop/startallback.reg' }
            else { Write-Item 'by hand' 'no saved settings yet: set it up once (taskbar at top, small icons), then run -Step Desktop -Export' }
            Write-Section 'Rainmeter layout'
            $rmRunning = @(Get-Process -Name 'Rainmeter' -ErrorAction SilentlyContinue).Count -gt 0
            $rmState = 'skip'
            if (-not (Test-Path -LiteralPath $rmRepo)) { Write-Item 'skip' 'no layout in config/desktop/rainmeter' }
            elseif ((Test-Path -LiteralPath $rmLive) -and ([System.IO.File]::ReadAllText($rmLive).Trim() -eq [System.IO.File]::ReadAllText($rmRepo).Trim())) { Write-Item 'ok' 'layout matches the repo' }
            elseif ($rmRunning) { Write-Item 'blocked' 'Rainmeter is running and would overwrite the layout on exit: quit Rainmeter, then apply' }
            else { Write-Item 'copy' "config/desktop/rainmeter/Rainmeter.ini -> $rmLive"; $rmState = 'copy' }

            if ($Apply) {
                $needAdmin = @($todo | Where-Object { $_.kind -eq 'registry' -and ([string]$_.path).StartsWith('HKLM', [StringComparison]::OrdinalIgnoreCase) })
                if ($needAdmin.Count -gt 0) { Assert-Admin "$($needAdmin.Count) setting(s) are machine-wide (HKLM)" }
                foreach ($s in $todo) { Write-RbSettingValue -Setting $s; Write-Output "  set $($s.id)" }
                if ($sabInstalled -and (Test-Path -LiteralPath $sabFile)) {
                    # The repo keeps the export as ASCII; reg.exe reads version 5 files as UTF-16, so import a UTF-16 copy.
                    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('rb-sab-' + [guid]::NewGuid().ToString('N') + '.reg')
                    [System.IO.File]::WriteAllText($tmp, [System.IO.File]::ReadAllText($sabFile), [System.Text.Encoding]::Unicode)
                    $r = Invoke-RbNative -FilePath 'reg.exe' -Arguments @('import', $tmp)
                    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
                    if ($r.ExitCode -ne 0) { Write-Warning "reg import failed: $($r.Output -join ' ')" } else { Write-Output '  imported StartAllBack settings' }
                }
                if ($rmState -eq 'copy') {
                    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $rmLive)
                    Copy-Item -LiteralPath $rmRepo -Destination $rmLive -Force
                    Write-Output '  copied the Rainmeter layout'
                }
                Write-Output 'Desktop step applied. Sign out and back in (or restart Explorer) to see every change.'
            }
        }

        # -------------------------------------------------------------------
        'Terminal' {
            $wtSettings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
            $managed = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'config\terminal\settings.json')))
            Write-Section 'Windows Terminal settings (config/terminal/settings.json)'
            $current = [pscustomobject]@{}
            if (Test-Path -LiteralPath $wtSettings) { $current = ConvertFrom-RbJsonc -Text ([System.IO.File]::ReadAllText($wtSettings)) }
            else { Write-Item 'new' "$wtSettings does not exist yet (open Terminal once, or it is created now)" }
            $changed = ConvertTo-RbMergedObject -Target $current -Managed $managed
            if ($changed.Count -eq 0) { Write-Item 'ok' 'all managed settings match' }
            foreach ($c in $changed) { Write-Item 'change' $c }
            if ($Apply -and $changed.Count -gt 0) {
                if (Test-Path -LiteralPath $wtSettings) { Copy-Item -LiteralPath $wtSettings -Destination ($wtSettings + '.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
                Write-RbTextFile -Path $wtSettings -Text ((ConvertTo-Json -InputObject $current -Depth 20) + "`n")
                Write-Output "Terminal settings written (the old file was kept beside it as .bak-<time>)."
            }
        }

        # -------------------------------------------------------------------
        'VSCode' {
            $code = Find-RbVSCodeCli
            if (-not $code) { throw 'VS Code is not installed where its installers put it: run -Step Apps -Apply first.' }
            $want = Read-RbJsonArray -Path (Join-Path $RepoRoot 'config\vscode\extensions.json')
            $have = @((Invoke-RbNative -FilePath $code -Arguments @('--list-extensions')).Output | ForEach-Object { $_.Trim().ToLowerInvariant() })
            Write-Section 'VS Code extensions (config/vscode/extensions.json)'
            $missing = @()
            foreach ($e in $want) {
                if ($have -contains ([string]$e.id).ToLowerInvariant()) { Write-Item 'ok' $e.id }
                else { Write-Item 'install' "$($e.id) ($($e.why))"; $missing += [string]$e.id }
            }
            Write-Output '  (the vista-forge extensions come with -Step VistaForge)'
            if ($Apply) {
                foreach ($id in $missing) {
                    $r = Invoke-RbNative -FilePath $code -Arguments @('--install-extension', $id)
                    if ($r.ExitCode -ne 0) { Write-Warning "Could not install ${id}: $($r.Output -join ' ')" } else { Write-Output "  installed $id" }
                }
            }
        }

        # -------------------------------------------------------------------
        'Wsl' {
            if ($Apply) { Assert-Admin 'turning on the WSL platform and installing a distro' }
            Write-Section 'WSL platform'
            $vmp = $null
            if ($isAdmin) { $vmp = Get-WindowsOptionalFeature -Online -FeatureName 'VirtualMachinePlatform' -ErrorAction SilentlyContinue }
            $wslExe = Join-Path $env:SystemRoot 'System32\wsl.exe'
            $platformOn = ($null -ne $vmp -and $vmp.State -eq 'Enabled')
            if ($null -eq $vmp) { Write-Item '?' 'Virtual Machine Platform state needs an administrator window to read' }
            elseif ($platformOn) { Write-Item 'ok' 'Virtual Machine Platform is on' }
            else { Write-Item 'enable' 'Virtual Machine Platform (wsl --install --no-distribution; restart needed)' }

            $total = [int][math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
            $cpus = [int]((Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum)
            $wslConfigPath = Join-Path $env:USERPROFILE '.wslconfig'
            $wantConfig = Get-RbWslConfigText -TotalMemoryGB $total -LogicalProcessors $cpus
            $haveConfig = $null
            if (Test-Path -LiteralPath $wslConfigPath) { $haveConfig = [System.IO.File]::ReadAllText($wslConfigPath) }
            Write-Section ".wslconfig ($total GB memory, $cpus processors)"
            if ($haveConfig -eq $wantConfig) { Write-Item 'ok' $wslConfigPath } else { Write-Item 'write' $wslConfigPath; ($wantConfig.TrimEnd() -split "`r`n") | ForEach-Object { Write-Output "      $_" } }

            $distros = Get-RbWslDistros
            $hasDistro = $distros -contains $WslDistro
            Write-Section "Distro $WslDistro"
            if ($hasDistro) { Write-Item 'ok' 'installed' } else { Write-Item 'install' "wsl --install -d $WslDistro (asks you for a Linux user name and password)" }

            $wantConf = ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'config\wsl\wsl.conf')) -replace "`r`n", "`n")
            $haveConf = $null
            if ($hasDistro) {
                $r = Invoke-RbNative -FilePath $wslExe -Arguments @('-d', $WslDistro, '-u', 'root', '--exec', 'cat', '/etc/wsl.conf')
                if ($r.ExitCode -eq 0) { $haveConf = (($r.Output -join "`n").TrimEnd() + "`n") }
            }
            if ($haveConf -eq $wantConf) { Write-Item 'ok' '/etc/wsl.conf matches config/wsl/wsl.conf' } else { Write-Item 'write' '/etc/wsl.conf from config/wsl/wsl.conf' }

            $vistaReady = $false
            if ($hasDistro) {
                $r = Invoke-RbNative -FilePath $wslExe -Arguments @('-d', $WslDistro, '--exec', 'bash', '-lc', 'docker image inspect vehu-dev:ready')
                $vistaReady = ($r.ExitCode -eq 0)
            }
            Write-Section 'VistA (vista-forge setup-wsl-vista-dev.sh)'
            if ($vistaReady) { Write-Item 'ok' 'vehu-dev:ready image is there (the setup leaves a finished install alone)' }
            else { Write-Item 'run' "setup-wsl-vista-dev.sh $VistaSetupArgs inside $WslDistro (Docker, toolkit, disposable VistA; sudo asks for your Linux password; about 9 GB download)" }

            if ($Apply) {
                if ($null -ne $vmp -and -not $platformOn) {
                    $null = Invoke-RbNative -FilePath $wslExe -Arguments @('--install', '--no-distribution') -Interactive
                    Write-Output 'Restart Windows, then run this step again with -Apply.'
                    break
                }
                if ($haveConfig -ne $wantConfig) {
                    Write-RbTextFile -Path $wslConfigPath -Text $wantConfig -Crlf
                    Write-Output "  wrote $wslConfigPath"
                    if ($hasDistro) { $null = Invoke-RbNative -FilePath $wslExe -Arguments @('--shutdown') }
                }
                if (-not $hasDistro) {
                    Write-Output "Installing $WslDistro. Choose your Linux user name and password when asked, then type exit to come back here."
                    $null = Invoke-RbNative -FilePath $wslExe -Arguments @('--install', '-d', $WslDistro) -Interactive
                    if (-not ((Get-RbWslDistros) -contains $WslDistro)) { throw "$WslDistro is not registered yet. Finish its first start (user name and password), then run this step again." }
                }
                if ($haveConf -ne $wantConf) {
                    # Sent base64-encoded: quotes and line endings survive wsl.exe on 5.1 and 7.
                    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($wantConf))
                    $r = Invoke-RbNative -FilePath $wslExe -Arguments @('-d', $WslDistro, '-u', 'root', '--exec', 'bash', '-c', "echo $b64 | base64 -d > /etc/wsl.conf")
                    if ($r.ExitCode -ne 0) { throw "Could not write /etc/wsl.conf: $($r.Output -join ' ')" }
                    $null = Invoke-RbNative -FilePath $wslExe -Arguments @('--terminate', $WslDistro)
                    Write-Output '  wrote /etc/wsl.conf and restarted the distro'
                }
                # Let Ubuntu's disk file shrink when space is freed (toolkit's WINDOWS-VISTA-DEV.md).
                $null = Invoke-RbNative -FilePath $wslExe -Arguments @('--terminate', $WslDistro)
                $r = Invoke-RbNative -FilePath $wslExe -Arguments @('--manage', $WslDistro, '--set-sparse', 'true')
                if ($r.ExitCode -ne 0) { Write-Warning "Could not make the disk sparse (not needed to work): $($r.Output -join ' ')" }
                if (-not $vistaReady) {
                    Write-Output 'Running the vista-forge VistA setup inside Ubuntu. sudo asks for your Linux password.'
                    $cmd = "curl -fsSL $toolkitRaw/setup-wsl-vista-dev.sh | bash"
                    if ($VistaSetupArgs) { $cmd = "curl -fsSL $toolkitRaw/setup-wsl-vista-dev.sh | bash -s -- $VistaSetupArgs" }
                    $r = Invoke-RbNative -FilePath $wslExe -Arguments @('-d', $WslDistro, '--cd', '~', '--exec', 'bash', '-lc', $cmd) -Interactive
                    if ($r.ExitCode -ne 0) { throw "The VistA setup stopped (exit $($r.ExitCode)). Its message says why; running this step again carries on from there." }
                }
                Write-Output 'Wsl step applied.'
            }
        }

        # -------------------------------------------------------------------
        'VistaForge' {
            $rel = Get-RbGitHubLatestRelease -Repo 'vista-forge/toolkit-releases'
            $latest = ([string]$rel.tag_name).TrimStart('v')
            $target = $latest
            if ($ToolkitVersion) { $target = $ToolkitVersion.TrimStart('v') }
            $dir = Join-Path $env:LOCALAPPDATA 'vista-forge-toolkit'
            $installed = @()
            if (Test-Path -LiteralPath $dir) { $installed = @(Get-ChildItem -LiteralPath $dir -Directory | Where-Object { $_.Name -match '^\d' } | ForEach-Object { $_.Name }) }
            Write-Section 'vista-forge toolkit on Windows'
            Write-Output "  newest release: $latest; installed: $(if ($installed.Count) { $installed -join ', ' } else { 'none' })"
            if ($installed -contains $target) { Write-Item 'ok' "$target is installed (re-run with -Apply to reinstall its VS Code extensions)" }
            else { Write-Item 'install' "$target with the toolkit's install-windows.ps1 (checks SHA256SUMS, puts m and v on your Path, adds VS Code extensions)" }
            if ($Apply) {
                if ($isAdmin) { Write-Output '  (elevated window: the toolkit still installs for this user only, into %LOCALAPPDATA%)' }
                $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('install-windows-' + [guid]::NewGuid().ToString('N') + '.ps1')
                Save-RbDownload -Uri "$toolkitRaw/install-windows.ps1" -OutFile $tmp
                try {
                    if ($ToolkitVersion) { & $tmp -Version $target } else { & $tmp }
                }
                finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
            }
        }
    }
}
finally {
    if ($transcript) { Stop-Transcript | Out-Null }
}
