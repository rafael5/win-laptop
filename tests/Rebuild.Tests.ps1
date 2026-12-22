#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
<#
    Tests for the rebuild scripts. They touch nothing on the machine: they test the module's
    pure functions, the shape of the config files, and that every step has a documented script.
    Run by hand when wanted (decision 0014): Invoke-Pester tests, on PowerShell 7 and 5.1.
#>

BeforeAll {
    $script:Root = Join-Path $PSScriptRoot '..'
    $script:Scripts = Join-Path $script:Root 'scripts'
    Import-Module (Join-Path (Join-Path $script:Scripts 'modules') 'Rebuild.psm1') -Force
}

Describe 'Get-RbAppPlan' {
    It 'decides per app what to do' {
        $apps = @(
            [pscustomobject]@{ name = 'Git'; source = 'winget'; id = 'Git.Git' }
            [pscustomobject]@{ name = 'PowerShell 7'; source = 'winget'; id = 'Microsoft.PowerShell'; installerType = 'wix' }
            [pscustomobject]@{ name = 'Tailscale'; source = 'winget'; id = 'Tailscale.Tailscale' }
            [pscustomobject]@{ name = 'RustDesk'; source = 'github:rustdesk/rustdesk'; id = '' }
            [pscustomobject]@{ name = 'Ubuntu'; source = 'wsl'; id = '' }
        )
        $plan = Get-RbAppPlan -Apps $apps -InstalledIds @('git.git') -InstalledNames @('Other')
        ($plan | Where-Object Name -eq 'Git').Action | Should -Be 'present'
        ($plan | Where-Object Name -eq 'Tailscale').Action | Should -Be 'install'
        ($plan | Where-Object Name -eq 'RustDesk').Action | Should -Be 'github'
        ($plan | Where-Object Name -eq 'Ubuntu').Action | Should -Be 'other'
        ($plan | Where-Object Name -eq 'PowerShell 7').InstallerType | Should -Be 'wix'
        ($plan | Where-Object Name -eq 'Git').InstallerType | Should -Be ''
    }
}

Describe 'Get-RbAppxRemovalPlan' {
    It 'lists only installed packages, exact name, any case' {
        $list = @([pscustomobject]@{ name = 'Microsoft.BingWeather'; what = 'Weather' }, [pscustomobject]@{ name = 'Microsoft.XboxApp'; what = 'Xbox' })
        $plan = Get-RbAppxRemovalPlan -RemoveList $list -InstalledNames @('microsoft.bingweather', 'Microsoft.XboxAppExtra')
        $plan.Count | Should -Be 1
        $plan[0].What | Should -Be 'Weather'
    }
}

Describe 'Test-RbSettingMatch' {
    It 'compares numbers as numbers, strings exactly, and missing as different' {
        Test-RbSettingMatch -Desired 0 -Current ([int]0) -Type 'DWord' | Should -BeTrue
        Test-RbSettingMatch -Desired 200 -Current ([uint32]200) -Type 'spi' | Should -BeTrue
        Test-RbSettingMatch -Desired '' -Current '' -Type 'String' | Should -BeTrue
        Test-RbSettingMatch -Desired '{A}' -Current '{a}' -Type 'String' | Should -BeFalse
        Test-RbSettingMatch -Desired 0 -Current $null -Type 'DWord' | Should -BeFalse
    }
}

Describe 'Test-RbTailnet' {
    It 'accepts exactly the two Tailscale ranges, either IPv4 form' {
        Test-RbTailnet $RbTailnet | Should -BeTrue
        Test-RbTailnet @('100.64.0.0/255.192.0.0', 'fd7a:115c:a1e0::/48') | Should -BeTrue
        Test-RbTailnet @('Any') | Should -BeFalse
        Test-RbTailnet @('100.64.0.0/10') | Should -BeFalse
        Test-RbTailnet @('100.64.0.0/10', 'fd7a:115c:a1e0::/48', '192.168.1.0/24') | Should -BeFalse
    }
}

Describe 'ConvertTo-RbBase64' {
    It 'encodes UTF-8 text that decodes back unchanged' {
        $text = "Port 2222`nAllowUsers rafael`n"
        $b64 = ConvertTo-RbBase64 $text
        $b64 | Should -Match '^[A-Za-z0-9+/=]+$'
        [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64)) | Should -BeExactly $text
    }
}

Describe 'Get-RbUnexpected' {
    It 'returns what matches no expected pattern, sorted, any case' {
        $expected = @([pscustomobject]@{ match = '22 sshd' }, [pscustomobject]@{ match = '* tailscaled' }, [pscustomobject]@{ match = '[4-6][0-9][0-9][0-9][0-9] svchost' })
        $extra = Get-RbUnexpected -Found @('22 SSHD', '59002 tailscaled', '49666 svchost', '8080 python', '445 System') -Expected $expected
        $extra.Count | Should -Be 2
        $extra[0] | Should -Be '445 System'
        $extra[1] | Should -Be '8080 python'
    }
    It 'returns an empty list when everything is expected or nothing was found' {
        $expected = @([pscustomobject]@{ match = 'rafael' })
        (Get-RbUnexpected -Found @('rafael') -Expected $expected).Count | Should -Be 0
        (Get-RbUnexpected -Found @() -Expected $expected).Count | Should -Be 0
    }
}

Describe 'ConvertFrom-RbWingetUpgrade' {
    It 'returns the package rows between the dashes and the count line' {
        $out = @('   - ', 'Name            Id          Version  Available', '------------------------------------------------',
            'Git             Git.Git     2.47.0   2.48.1', 'Some   App      Some.App    1.0      1.1', '2 upgrades available.', '', '1 package(s) have version numbers that cannot be determined.')
        $rows = ConvertFrom-RbWingetUpgrade $out
        $rows.Count | Should -Be 2
        $rows[0] | Should -Be 'Git  Git.Git  2.47.0  2.48.1'
    }
    It 'returns an empty list when nothing is waiting' {
        (ConvertFrom-RbWingetUpgrade @('No installed package found matching input criteria.')).Count | Should -Be 0
        (ConvertFrom-RbWingetUpgrade @()).Count | Should -Be 0
    }
}

Describe 'Get-RbOldFiles and Remove-RbOldFiles (pc-clean)' {
    BeforeEach {
        $script:Temp = Join-Path $TestDrive ('temp-' + [guid]::NewGuid().ToString('N'))
        $script:Outside = Join-Path $TestDrive ('outside-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $script:Temp 'sub'), $script:Outside | Out-Null
        $old = (Get-Date).AddDays(-30)
        foreach ($f in (Join-Path $script:Temp 'old.tmp'), (Join-Path $script:Temp 'sub\old2.tmp'), (Join-Path $script:Outside 'precious.txt')) {
            Set-Content -Path $f -Value ('x' * 2000)
            (Get-Item $f).LastWriteTime = $old
        }
        Set-Content -Path (Join-Path $script:Temp 'new.tmp') -Value 'x'
        # A junction inside the temp folder that points outside it.
        $null = & cmd.exe /c mklink /J (Join-Path $script:Temp 'link') $script:Outside
    }
    It 'lists only files at least that old, and none behind a link' {
        $names = @(Get-RbOldFiles -Path $script:Temp -Days 7 | ForEach-Object { $_.Name } | Sort-Object)
        $names -join ',' | Should -Be 'old.tmp,old2.tmp'
        $all = Get-RbOldFiles -Path $script:Temp
        $all.Count | Should -Be 3
        $none = Get-RbOldFiles -Path (Join-Path $script:Temp 'missing') -Days 7
        $none.Count | Should -Be 0
    }
    It 'deletes the old files, keeps new ones, and never touches what a link points to' {
        $null = Remove-RbOldFiles -Path $script:Temp -Days 7
        Test-Path (Join-Path $script:Temp 'old.tmp') | Should -BeFalse
        Test-Path (Join-Path $script:Temp 'sub\old2.tmp') | Should -BeFalse
        Test-Path (Join-Path $script:Temp 'new.tmp') | Should -BeTrue
        Test-Path (Join-Path $script:Outside 'precious.txt') | Should -BeTrue
    }
    It 'deletes nothing with -WhatIf' {
        $null = Remove-RbOldFiles -Path $script:Temp -Days 7 -WhatIf
        Test-Path (Join-Path $script:Temp 'old.tmp') | Should -BeTrue
    }
}

Describe 'Health checks' {
    It 'only Upgrade and Clean can change the laptop: no other health script has -Apply' {
        $withApply = @(Get-ChildItem (Join-Path (Join-Path $script:Scripts 'health') '*.ps1') | Where-Object { (Get-Command $_.FullName).Parameters.ContainsKey('Apply') } | ForEach-Object { $_.BaseName } | Sort-Object)
        $withApply -join ',' | Should -Be 'Clean,Upgrade'
    }
    It 'no health script wraps or pipes a list-returning helper directly (the list would arrive as one item)' {
        $bad = @(Get-ChildItem (Join-Path (Join-Path $script:Scripts 'health') '*.ps1') |
                Select-String -Pattern '@\(\s*Get-Rb(Events|OldFiles|Unexpected)\b', '^[^#]*\bGet-Rb(Events|OldFiles|Unexpected)\b[^|#]*\|' |
                ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
        $bad -join ', ' | Should -BeNullOrEmpty
    }
    It 'every command in bin/ runs a script that exists and has a synopsis' {
        $shims = @(Get-ChildItem (Join-Path $script:Root 'bin') -Filter 'pc-*.cmd')
        $shims.Count | Should -BeGreaterThan 0
        foreach ($s in $shims) {
            $line = @(Get-Content $s.FullName | Where-Object { $_ })[0]
            $line | Should -Match '^@powershell\.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0\.\.\\scripts\\[^"]+\.ps1"'
            $file = Join-Path $script:Scripts ($line -replace '^.*\\scripts\\([^"]+)".*$', '$1')
            Test-Path -LiteralPath $file | Should -BeTrue
            (Get-Help $file).Synopsis | Should -Not -BeNullOrEmpty
        }
    }
    It 'settings.json: thresholds are numbers; every expected entry has a match and a what' {
        $s = Get-RbHealthSettings
        foreach ($n in 'eventDays', 'signatureMaxAgeDays', 'quickScanMaxAgeDays', 'updateMaxAgeDays', 'failedSignInsWarn', 'appCrashesWarn', 'stabilityMin', 'tailscaleKeyWarnDays',
            'diskFreeWarnPercent', 'diskFreeFailPercent', 'ssdWearWarnPercent', 'ssdTempWarnC', 'wslSlackWarnGB', 'uptimeWarnDays', 'memoryWarnPercent',
            'cpuWarnPercent', 'batteryMinPercent', 'bootWarnSeconds', 'cleanTempDays') {
            [int]$s.$n | Should -BeGreaterThan 0
        }
        foreach ($list in 'administrators', 'enabledUsers', 'listeners', 'startup', 'tasks', 'services') {
            @($s.$list).Count | Should -BeGreaterThan 0
            foreach ($e in $s.$list) {
                $e.match | Should -Not -BeNullOrEmpty
                $e.what | Should -Not -BeNullOrEmpty
            }
        }
    }
    It 'settings.json: no expected list accepts everything' {
        $s = Get-RbHealthSettings
        foreach ($list in 'administrators', 'enabledUsers', 'listeners', 'startup', 'tasks', 'services') {
            foreach ($e in $s.$list) { 'anything at all' -like $e.match | Should -BeFalse }
        }
    }
}

Describe 'Step scripts' {
    BeforeDiscovery {
        # The step names Invoke-Rebuild.ps1 accepts, minus 'All'.
        $runner = Get-Command (Join-Path (Join-Path (Join-Path $PSScriptRoot '..') 'scripts') 'Invoke-Rebuild.ps1')
        $script:StepNames = @($runner.Parameters['Step'].Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } |
                ForEach-Object { $_.ValidValues } | Where-Object { $_ -ne 'All' })
    }
    It '<_>: has scripts/steps/<_>.ps1 with a synopsis and an -Apply switch' -ForEach $script:StepNames {
        $file = Join-Path (Join-Path $script:Scripts 'steps') "$_.ps1"
        Test-Path -LiteralPath $file | Should -BeTrue
        $cmd = Get-Command $file
        $cmd.Parameters.Keys | Should -Contain 'Apply'
        (Get-Help $file).Synopsis | Should -Match "^Step $_\b"
    }
}

Describe 'Rebuild config files' {
    It 'apps.json: winget apps have IDs' {
        foreach ($a in (Read-RbJsonArray (Join-Path $script:Root 'config/apps.json'))) {
            if ($a.source -eq 'winget') { $a.id | Should -Not -BeNullOrEmpty }
        }
    }
    It 'appx-remove.json never removes the Store, App Installer, Terminal or Calculator' {
        $names = @(Read-RbJsonArray (Join-Path $script:Root 'config/appx-remove.json') | ForEach-Object { $_.name })
        foreach ($keep in 'Microsoft.WindowsStore', 'Microsoft.DesktopAppInstaller', 'Microsoft.WindowsTerminal', 'Microsoft.WindowsCalculator') {
            $names | Should -Not -Contain $keep
        }
    }
    It '<_>: unique IDs, known kinds and types' -ForEach @('config/desktop/settings.json', 'config/hardening/settings.json') {
        $s = Read-RbJsonArray (Join-Path $script:Root $_)
        @($s.id | Sort-Object -Unique).Count | Should -Be @($s).Count
        foreach ($x in $s) {
            $x.kind | Should -BeIn @('registry', 'spi')
            if ($x.kind -eq 'registry') { $x.type | Should -BeIn @('DWord', 'String') }
        }
    }
    It 'hardening never disables a service that SSH, Tailscale, WSL, RustDesk or networking needs' {
        # Keep in step with "Services that are never disabled" in docs/specs/hardening-spec.md.
        $keep = 'sshd', 'Tailscale', 'RustDesk', 'WSLService', 'vmcompute', 'hns', 'HvHost', 'nvagent', 'SharedAccess',
            'iphlpsvc', 'BFE', 'mpssvc', 'Dnscache', 'Dhcp', 'nsi', 'netprofm', 'NlaSvc', 'Wcmsvc', 'WlanSvc',
            'LanmanWorkstation', 'RpcSs', 'RpcEptMapper', 'DcomLaunch', 'Schedule', 'WinHttpAutoProxySvc', 'CryptSvc',
            'EventLog', 'WinDefend', 'wuauserv', 'UsoSvc', 'DoSvc', 'DellClientManagementService'
        $disabled = @(Read-RbJsonArray (Join-Path $script:Root 'config/hardening/settings.json') |
                Where-Object { $_.path -match '\\Services\\([^\\]+)$' -and $_.name -eq 'Start' -and $_.value -eq 4 } |
                ForEach-Object { ($_.path -split '\\')[-1] })
        $disabled.Count | Should -BeGreaterThan 0
        foreach ($s in $disabled) { $s | Should -Not -BeIn $keep }
    }
    It 'sshd configs: keys only, rafael only, no address part in AllowUsers (Windows sshd refuses it)' -ForEach @('config/ssh/sshd_config', 'config/ssh/sshd-wsl.conf') {
        $c = Get-Content -Raw (Join-Path $script:Root $_)
        $c | Should -Match '(?m)^PasswordAuthentication no'
        $c | Should -Match '(?m)^AllowUsers rafael\s*$'
    }
    It 'authorized_keys holds public keys only' {
        foreach ($line in (Get-Content (Join-Path $script:Root 'config/ssh/authorized_keys') | Where-Object { $_ -and $_ -notmatch '^#' })) {
            $line | Should -Match '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-\S+) \S+'
        }
    }
    It 'the answer file is valid XML and holds no password' {
        [xml]$x = Get-Content -Raw (Join-Path $script:Root 'config/install/autounattend.xml')
        $ns = New-Object System.Xml.XmlNamespaceManager($x.NameTable)
        $ns.AddNamespace('u', 'urn:schemas-microsoft-com:unattend')
        $nodes = $x.SelectNodes('//u:LocalAccount/u:Password/u:Value', $ns)
        $nodes.Count | Should -Be 1
        $nodes[0].InnerText | Should -BeNullOrEmpty
    }
}

Describe 'Repair-WingetLink (PowerShell 7 profile, decision 0026)' {
    BeforeAll {
        # The function alone, taken out of the profile without running the rest of it.
        $profilePath = Join-Path (Join-Path (Join-Path $script:Root 'config') 'powershell') 'profile.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $profilePath).Path, [ref]$null, [ref]$null)
        $script:RepairAst = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Repair-WingetLink' }, $false)
        if ($script:RepairAst) { . ([scriptblock]::Create($script:RepairAst.Extent.Text)) }
    }
    It 're-makes a link made without administrator, with the same target, and leaves the others alone' {
        $script:RepairAst | Should -Not -BeNullOrEmpty -Because 'the profile defines Repair-WingetLink'
        if (-not (Test-RbAdmin)) {
            Set-ItResult -Skipped -Because 'only an administrator session (an SSH session, an admin window) refuses such a link'
            return
        }
        $target = Join-Path $env:SystemRoot 'System32\where.exe'
        $normal = Join-Path $TestDrive 'normal.exe'
        $admin = Join-Path $TestDrive 'admin.exe'
        # A link made without administrator, as winget makes one in a normal window.
        $null = & runas.exe /trustlevel:0x20000 "cmd /c mklink $normal $target"
        for ($i = 0; $i -lt 50 -and -not (Test-Path -LiteralPath $normal); $i++) { Start-Sleep -Milliseconds 100 }
        $null = New-Item -ItemType SymbolicLink -Path $admin -Target $target
        $adminWritten = (Get-Item -LiteralPath $admin).LastWriteTimeUtc
        # If this line fails, Windows follows such links again and the repair can go (decision 0026).
        { [System.IO.File]::OpenRead($normal).Dispose() } | Should -Throw -Because 'an administrator session refuses a link made without administrator'

        Repair-WingetLink -Folder $TestDrive

        { [System.IO.File]::OpenRead($normal).Dispose() } | Should -Not -Throw
        [string](Get-Item -LiteralPath $normal).Target | Should -Be $target
        (Get-Item -LiteralPath $admin).LastWriteTimeUtc | Should -Be $adminWritten
    }
}

Describe 'File lists l, la, ll, lla (PowerShell 7 profile, decision 0027)' {
    BeforeAll {
        # The file list functions alone, taken out of the profile without running the rest of it.
        $profilePath = Join-Path (Join-Path (Join-Path $script:Root 'config') 'powershell') 'profile.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $profilePath).Path, [ref]$null, [ref]$null)
        $script:ListAsts = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'l', 'la', 'll', 'lla', 'lt', 'c', 'cls', 'cla', 'cll', 'cl', 'Get-WindowsHiddenIgnore' }, $true))
        foreach ($f in $script:ListAsts) { . ([scriptblock]::Create($f.Extent.Text)) }
        $script:ListDir = Join-Path $TestDrive 'lists'
        $null = New-Item -ItemType Directory -Path $script:ListDir
        Set-Content -LiteralPath (Join-Path $script:ListDir 'seen.txt') -Value 'x'
        Set-Content -LiteralPath (Join-Path $script:ListDir '.hidden') -Value 'x'
    }
    It 'as on Linux: l is ls, la is ls -a, ll is ls -l, lla is ls -la' {
        (@($script:ListAsts | ForEach-Object Name | Where-Object { $_ -in 'l', 'la', 'll', 'lla' } | Sort-Object) -join ' ') | Should -Be 'l la ll lla' -Because 'the profile defines all four'
        if (-not (Get-Command eza -CommandType Application -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'eza is not installed'
            return
        }
        # Piped, eza writes one entry a line, without colours or icons.
        (@(l $script:ListDir) -join '|') | Should -Be 'seen.txt'
        (@(la $script:ListDir) -join '|') | Should -Be '.hidden|seen.txt'
        $long = @(ll $script:ListDir)
        $long.Count | Should -Be 1
        $long[0] | Should -Match '^\S+\s.*\sseen\.txt$'
        $longAll = @(lla $script:ListDir)
        $longAll.Count | Should -Be 2
        $longAll[0] | Should -Match '^\S+\s.*\s\.hidden$'
        $longAll[1] | Should -Match '^\S+\s.*\sseen\.txt$'
    }
    It 'la and lla show dot files, and leave out what only Windows hides (decision 0028)' {
        @($script:ListAsts | ForEach-Object Name) | Should -Contain 'Get-WindowsHiddenIgnore' -Because 'the profile defines it'
        if (-not (Get-Command eza -CommandType Application -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'eza is not installed'
            return
        }
        $dir = Join-Path $TestDrive 'winhidden'
        $null = New-Item -ItemType Directory -Path $dir
        foreach ($name in 'seen.txt', '.dot', '.dothidden', 'NTUSER.DAT', 'odd [1].dat') { Set-Content -LiteralPath (Join-Path $dir $name) -Value 'x' }
        foreach ($name in '.dothidden', 'NTUSER.DAT', 'odd [1].dat') { (Get-Item -LiteralPath (Join-Path $dir $name) -Force).Attributes = 'Hidden' }
        (@(la $dir) -join '|') | Should -Be '.dot|.dothidden|seen.txt'
        $longAll = @(lla $dir)
        $longAll.Count | Should -Be 3
        ($longAll -join '|') | Should -Not -Match 'NTUSER|odd'
        # A folder with nothing of the kind, and a file named outright, are listed as they are.
        (@(la $script:ListDir) -join '|') | Should -Be '.hidden|seen.txt'
        Push-Location -LiteralPath $dir
        try {
            # With no folder named it is the current one; brackets are escaped for eza's pattern.
            (@(Get-WindowsHiddenIgnore) -join ' ') | Should -Be '-I NTUSER.DAT|odd [[]1[]].dat'
            @(Get-WindowsHiddenIgnore 'NTUSER.DAT').Count | Should -Be 0
        }
        finally { Pop-Location }
    }
    It 'lt draws the tree to the depth given: lt 3 is three levels, lt alone is two (decision 0030)' {
        @($script:ListAsts | ForEach-Object Name) | Should -Contain 'lt' -Because 'the profile defines it'
        if (-not (Get-Command eza -CommandType Application -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'eza is not installed'
            return
        }
        $dir = Join-Path $TestDrive 'tree'
        $null = New-Item -ItemType Directory -Path (Join-Path (Join-Path $dir 'levelone') 'leveltwo')
        Set-Content -LiteralPath (Join-Path (Join-Path (Join-Path $dir 'levelone') 'leveltwo') 'levelthree.txt') -Value 'x'
        $one = @(lt 1 $dir) -join '|'
        $one | Should -Match 'levelone'
        $one | Should -Not -Match 'leveltwo'
        $two = @(lt 2 $dir) -join '|'
        $two | Should -Match 'leveltwo'
        $two | Should -Not -Match 'levelthree'
        (@(lt $dir) -join '|') | Should -Be $two
        (@(lt 3 $dir) -join '|') | Should -Match 'levelthree'
    }
    It 'c, cls, cla and cll as on Linux; cls in a script only clears (decision 0030)' {
        (@($script:ListAsts | ForEach-Object Name | Where-Object { $_ -in 'c', 'cl', 'cla', 'cll', 'cls' } | Sort-Object) -join ' ') | Should -Be 'c cla cll cls'
        # A new PowerShell, with Clear-Host and l replaced by words that show what ran.
        $body = ($script:ListAsts | Where-Object Name -eq 'cls').Extent.Text
        $setup = "function Clear-Host { 'cleared' }; function l { 'listed' }; Remove-Item Alias:cls -Force; $body"
        $ps = [powershell]::Create()
        try {
            $null = $ps.AddScript($setup).Invoke()
            $ps.Commands.Clear()
            (@($ps.AddCommand('cls').Invoke()) -join ' ') | Should -Be 'cleared listed' -Because 'it was typed at the prompt'
            $ps.Commands.Clear()
            $script = Join-Path $TestDrive 'uses-cls.ps1'
            Set-Content -LiteralPath $script -Value 'cls'
            (@($ps.AddCommand($script).Invoke()) -join ' ') | Should -Be 'cleared' -Because 'a script called it'
        }
        finally { $ps.Dispose() }
    }
}

Describe 'The core shared with Linux (PowerShell 7 profile, decision 0031)' {
    BeforeAll {
        $profilePath = Join-Path (Join-Path (Join-Path $script:Root 'config') 'powershell') 'profile.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $profilePath).Path, [ref]$null, [ref]$null)
        $script:CoreAsts = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'ls', '..', '...', '....', 'which', 'path', 'Remove-ToTrash', 'Get-ListeningPort', 'Get-MyAddress', 'Show-CheatSheet' }, $true))
        foreach ($f in $script:CoreAsts) { . ([scriptblock]::Create($f.Extent.Text)) }
        $table = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and "$($n.Left)" -eq '$global:XCommands' }, $true)
        $script:XTable = & ([scriptblock]::Create($table.Right.Extent.Text))
    }
    It 'the x table has the same names as on Linux' {
        ($script:XTable.Keys -join ' ') | Should -Be 'top info disk free files edit find grep view go pick json git trash open paste ports ip help cheat'
    }
    It 'xcheat names every x command and no other, and fits 80 columns' {
        $sheet = Show-CheatSheet
        $sheet.Contains("`e[1mLIST`e[0m") | Should -BeTrue -Because 'the categories are bold'
        $named = @([regex]::Matches($sheet, '\bx[a-z]+') | ForEach-Object Value | Sort-Object -Unique)
        ($named -join ' ') | Should -Be (@($script:XTable.Keys | ForEach-Object { "x$_" } | Sort-Object) -join ' ')
        @($sheet -split "`r?`n" | Where-Object Length -ge 80).Count | Should -Be 0
    }
    It 'ls typed at the prompt is the Linux list; piped, assigned, with PowerShell options or in a script it is Get-ChildItem' {
        $body = ($script:CoreAsts | Where-Object Name -eq 'ls').Extent.Text
        $body | Should -Not -BeNullOrEmpty -Because 'the profile defines ls'
        $dir = Join-Path $TestDrive 'ls'
        $null = New-Item -ItemType Directory -Path $dir
        Set-Content -LiteralPath (Join-Path $dir 'seen.txt') -Value 'x'
        $file = Join-Path $TestDrive 'uses-ls.ps1'
        Set-Content -LiteralPath $file -Value "ls '$dir'"
        $setup = "function eza { 'eza ' + (`$args -join ' ') }; function Get-WindowsHiddenIgnore { }; Remove-Item Alias:ls -Force; $body"
        $ps = [powershell]::Create()
        try {
            $null = $ps.AddScript($setup).Invoke()
            $typed = { param($line) $ps.Commands.Clear(); @($ps.AddScript($line).Invoke()) }
            (& $typed 'ls') | Should -BeLike 'eza *'
            (& $typed 'ls -la') | Should -BeLike 'eza * -la'
            (& $typed 'Get-Date | Out-Null; ls') | Should -BeLike 'eza *'
            foreach ($line in "ls '$dir' | Select-Object -First 1", "`$x = ls '$dir'; `$x", "(ls '$dir')", "ls '$dir' -Force", "ls -Recurse '$dir'", "& '$file'") {
                (& $typed $line)[0].Name | Should -Be 'seen.txt' -Because "'$line' must get objects"
            }
        }
        finally { $ps.Dispose() }
    }
    It 'ls answers without a terminal, as in ssh laptop "ls" (eza alone waits for file names)' {
        if (-not (Get-Command eza -CommandType Application -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'eza is not installed'
            return
        }
        $body = ($script:CoreAsts | Where-Object Name -eq 'ls').Extent.Text
        $dir = Join-Path $TestDrive 'no-terminal'
        $null = New-Item -ItemType Directory -Path $dir
        Set-Content -LiteralPath (Join-Path $dir 'seen.txt') -Value 'x'
        $code = "Remove-Item Alias:ls -Force`nfunction Get-WindowsHiddenIgnore { }`n$body`nSet-Location -LiteralPath '$dir'`nls`nls -la"
        $start = [System.Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
        foreach ($a in '-NoLogo', '-NoProfile', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))) { $start.ArgumentList.Add($a) }
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $child = [System.Diagnostics.Process]::Start($start)
        try {
            $child.WaitForExit(10000) | Should -BeTrue -Because 'ls must not wait for input'
            [regex]::Matches($child.StandardOutput.ReadToEnd(), 'seen\.txt').Count | Should -Be 2
        }
        finally { if (-not $child.HasExited) { $child.Kill($true) }; $child.Dispose() }
    }
    It '.., ... and .... go up one, two and three folders' {
        function Clear-Host { }
        function l { }
        $dir = Join-Path $TestDrive 'up'
        $deep = Join-Path (Join-Path (Join-Path $dir 'a') 'b') 'c'
        $null = New-Item -ItemType Directory -Path $deep
        foreach ($case in @(@('..', 'b'), @('...', 'a'), @('....', 'up'))) {
            Push-Location -LiteralPath $deep
            try { $null = & $case[0]; Split-Path -Leaf $PWD.Path | Should -Be $case[1] }
            finally { Pop-Location }
        }
    }
    It 'which names the program, path prints one folder a line' {
        which where.exe | Should -Be (Join-Path $env:SystemRoot 'System32\where.exe')
        @(path) | Should -Contain (Join-Path $env:SystemRoot 'System32')
    }
    It 'xtrash moves files to the Recycle Bin and leaves the rest alone' {
        $name = 'xtrash-test-' + [guid]::NewGuid().ToString('N') + '.txt'
        $file = Join-Path $TestDrive $name
        $keep = Join-Path $TestDrive 'keep.txt'
        Set-Content -LiteralPath $file, $keep -Value 'x'
        Remove-ToTrash $file
        Test-Path -LiteralPath $file | Should -BeFalse
        Test-Path -LiteralPath $keep | Should -BeTrue
        $inBin = @((New-Object -ComObject Shell.Application).Namespace(10).Items() | Where-Object { $_.Name -like "$([IO.Path]::GetFileNameWithoutExtension($name))*" })
        $inBin.Count | Should -Be 1 -Because 'it is in the Recycle Bin, not gone'
        Remove-Item -LiteralPath $inBin[0].Path     # the test's own file only
        { Remove-ToTrash (Join-Path $TestDrive 'nosuch.txt') -ErrorAction Stop } | Should -Throw
    }
    It 'xports and xip answer' {
        @(Get-ListeningPort).Count | Should -BeGreaterThan 0
        @(Get-MyAddress | Where-Object Address -eq '127.0.0.1').Count | Should -Be 1
    }
}
