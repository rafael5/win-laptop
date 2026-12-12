#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Tests for the pure functions in scripts/modules/Rebuild.psm1 (no system state is read or changed),
# plus checks that the rebuild config files parse and are consistent.

BeforeAll {
    $script:Root = Join-Path $PSScriptRoot '..'
    Import-Module (Join-Path (Join-Path (Join-Path $script:Root 'scripts') 'modules') 'Rebuild.psm1') -Force
}

Describe 'Get-RbAppPlan' {
    BeforeAll {
        $script:Apps = @(
            [pscustomobject]@{ name = 'Git'; source = 'winget'; id = 'Git.Git' }
            [pscustomobject]@{ name = 'Tailscale'; source = 'winget'; id = 'Tailscale.Tailscale' }
            [pscustomobject]@{ name = 'RustDesk'; source = 'github:rustdesk/rustdesk releases'; id = '' }
            [pscustomobject]@{ name = 'Ubuntu 24.04 (WSL)'; source = 'wsl --install -d Ubuntu-24.04'; id = '' }
        )
    }
    It 'marks winget apps present or to install, ignoring case' {
        $plan = Get-RbAppPlan -Apps $script:Apps -InstalledIds @('git.git') -InstalledNames @()
        ($plan | Where-Object Name -eq 'Git').Action | Should -Be 'present'
        ($plan | Where-Object Name -eq 'Tailscale').Action | Should -Be 'install'
    }
    It 'finds GitHub apps by installed program name' {
        $plan = Get-RbAppPlan -Apps $script:Apps -InstalledIds @() -InstalledNames @('RustDesk')
        ($plan | Where-Object Name -eq 'RustDesk').Action | Should -Be 'present'
        $plan2 = Get-RbAppPlan -Apps $script:Apps -InstalledIds @() -InstalledNames @('Other')
        ($plan2 | Where-Object Name -eq 'RustDesk').Action | Should -Be 'github'
    }
    It 'leaves other sources to other steps' {
        $plan = Get-RbAppPlan -Apps $script:Apps -InstalledIds @() -InstalledNames @()
        ($plan | Where-Object Name -like 'Ubuntu*').Action | Should -Be 'other'
    }
    It 'returns one entry per app' {
        $plan = Get-RbAppPlan -Apps $script:Apps -InstalledIds @() -InstalledNames @()
        $plan.Count | Should -Be 4
    }
}

Describe 'Get-RbAppxRemovalPlan' {
    It 'lists only installed packages, matching names exactly and ignoring case' {
        $list = @(
            [pscustomobject]@{ name = 'Microsoft.BingWeather'; what = 'Weather' }
            [pscustomobject]@{ name = 'Microsoft.XboxApp'; what = 'Xbox' }
        )
        $plan = Get-RbAppxRemovalPlan -RemoveList $list -InstalledNames @('microsoft.bingweather', 'Microsoft.XboxAppExtra', 'Microsoft.WindowsCalculator')
        $plan.Count | Should -Be 1
        $plan[0].Name | Should -Be 'microsoft.bingweather'
        $plan[0].What | Should -Be 'Weather'
    }
    It 'returns an empty array when nothing matches' {
        $plan = Get-RbAppxRemovalPlan -RemoveList @([pscustomobject]@{ name = 'A'; what = 'a' }) -InstalledNames @('B')
        $plan.Count | Should -Be 0
    }
}

Describe 'Test-RbSettingMatch' {
    It 'compares DWORDs as numbers' {
        Test-RbSettingMatch -Desired 0 -Current ([int]0) -Type 'DWord' | Should -BeTrue
        Test-RbSettingMatch -Desired 1 -Current ([int]0) -Type 'DWord' | Should -BeFalse
    }
    It 'compares SPI values as numbers' {
        Test-RbSettingMatch -Desired 500 -Current ([uint32]500) -Type 'spi' | Should -BeTrue
    }
    It 'treats a missing value as different' {
        Test-RbSettingMatch -Desired 0 -Current $null -Type 'DWord' | Should -BeFalse
        Test-RbSettingMatch -Desired '' -Current $null -Type 'String' | Should -BeFalse
    }
    It 'compares strings exactly' {
        Test-RbSettingMatch -Desired '{ABC}' -Current '{ABC}' -Type 'String' | Should -BeTrue
        Test-RbSettingMatch -Desired '{ABC}' -Current '{abc}' -Type 'String' | Should -BeFalse
        Test-RbSettingMatch -Desired '' -Current '' -Type 'String' | Should -BeTrue
    }
}

Describe 'Get-RbWslConfigText' {
    It 'gives half the memory and all but two processors on a 32 GB, 8-thread laptop' {
        $t = Get-RbWslConfigText -TotalMemoryGB 32 -LogicalProcessors 8
        $t | Should -Match 'memory=16GB'
        $t | Should -Match 'processors=6'
        $t | Should -Match 'networkingMode=mirrored'
        $t | Should -Match 'vmIdleTimeout=-1'
        $t | Should -Match 'firewall=true'
    }
    It 'gives at least 8 GB but leaves Windows 4 GB' {
        Get-RbWslConfigText -TotalMemoryGB 12 -LogicalProcessors 4 | Should -Match 'memory=8GB'
        Get-RbWslConfigText -TotalMemoryGB 8 -LogicalProcessors 4 | Should -Match 'memory=4GB'
    }
    It 'keeps at least two processors where there are few' {
        Get-RbWslConfigText -TotalMemoryGB 16 -LogicalProcessors 2 | Should -Match 'processors=2'
    }
    It 'uses Windows line endings and starts with a comment' {
        $t = Get-RbWslConfigText -TotalMemoryGB 32 -LogicalProcessors 8
        $t | Should -Match "`r`n"
        $t | Should -Match '^#'
    }
}

Describe 'Select-RbReleaseAsset and Test-RbDigestMatch' {
    It 'picks the matching asset' {
        $assets = @(
            [pscustomobject]@{ name = 'rustdesk-1.4.4-aarch64.msi' }
            [pscustomobject]@{ name = 'rustdesk-1.4.4-x86_64.msi' }
            [pscustomobject]@{ name = 'rustdesk-1.4.4-x86_64.exe' }
        )
        (Select-RbReleaseAsset -Assets $assets -Pattern '^rustdesk-[0-9.]+-x86_64\.msi$').name | Should -Be 'rustdesk-1.4.4-x86_64.msi'
        Select-RbReleaseAsset -Assets $assets -Pattern '^nothing$' | Should -BeNullOrEmpty
    }
    It 'matches a sha256 digest regardless of case' {
        $h = 'AB' * 32
        Test-RbDigestMatch -Digest ('sha256:' + $h.ToLower()) -Sha256 $h | Should -BeTrue
    }
    It 'rejects a different hash, a missing digest or another algorithm' {
        $h = 'ab' * 32
        Test-RbDigestMatch -Digest ('sha256:' + ('cd' * 32)) -Sha256 $h | Should -BeFalse
        Test-RbDigestMatch -Digest $null -Sha256 $h | Should -BeFalse
        Test-RbDigestMatch -Digest ('sha1:' + $h) -Sha256 $h | Should -BeFalse
    }
}

Describe 'ConvertTo-RbSafeRegExport' {
    It 'removes licence-like values and keeps the rest' {
        $reg = @(
            'Windows Registry Editor Version 5.00'
            ''
            '[HKEY_CURRENT_USER\Software\StartIsBack]'
            '"TaskbarLargerIcons"=dword:00000000'
            '"LicenseKey"="ABCD-EFGH"'
            '"SettingsVersion"=dword:00000005'
            '"OwnerEmail"="me@example.com"'
        ) -join "`r`n"
        $r = ConvertTo-RbSafeRegExport -Text $reg
        $r.Text | Should -Match 'TaskbarLargerIcons'
        $r.Text | Should -Match 'SettingsVersion'
        $r.Text | Should -Not -Match 'ABCD-EFGH'
        $r.Text | Should -Not -Match 'example.com'
        $r.Removed | Should -Contain 'LicenseKey'
        $r.Removed | Should -Contain 'OwnerEmail'
    }
    It 'drops every line of a removed multi-line value' {
        $reg = @(
            '[HKEY_CURRENT_USER\Software\StartIsBack]'
            '"Serial"=hex:01,02,\'
            '  03,04,\'
            '  05'
            '"Kept"=dword:00000001'
        ) -join "`r`n"
        $r = ConvertTo-RbSafeRegExport -Text $reg
        $r.Text | Should -Not -Match '03,04'
        $r.Text | Should -Not -Match '^\s+05'
        $r.Text | Should -Match '"Kept"'
    }
}

Describe 'ConvertTo-RbMergedObject' {
    It 'sets nested keys named with a dot and reports changes' {
        $target = [pscustomobject]@{ theme = 'light'; profiles = [pscustomobject]@{ list = @(1, 2) } }
        $managed = [pscustomobject]@{ theme = 'dark'; 'profiles.defaults' = [pscustomobject]@{ historySize = 50000 } }
        $changed = ConvertTo-RbMergedObject -Target $target -Managed $managed
        $changed | Should -Contain 'theme'
        $changed | Should -Contain 'profiles.defaults'
        $target.theme | Should -Be 'dark'
        $target.profiles.defaults.historySize | Should -Be 50000
        @($target.profiles.list).Count | Should -Be 2
    }
    It 'reports nothing when the values already match' {
        $target = [pscustomobject]@{ theme = 'dark'; copyOnSelect = $true }
        $managed = [pscustomobject]@{ theme = 'dark'; copyOnSelect = $true }
        $changed = ConvertTo-RbMergedObject -Target $target -Managed $managed
        $changed.Count | Should -Be 0
    }
    It 'creates missing parent objects' {
        $target = [pscustomobject]@{}
        $managed = [pscustomobject]@{ 'a.b' = 1 }
        $null = ConvertTo-RbMergedObject -Target $target -Managed $managed
        $target.a.b | Should -Be 1
    }
}

Describe 'ConvertFrom-RbJsonc' {
    It 'ignores whole-line comments' {
        $o = ConvertFrom-RbJsonc -Text "{`n  // a comment`n  `"theme`": `"dark`"`n}"
        $o.theme | Should -Be 'dark'
    }
}

Describe 'Rebuild config files' {
    It 'apps.json lists winget apps with IDs and every app with a purpose' {
        $apps = Read-RbJsonArray -Path (Join-Path $script:Root 'config/apps.json')
        $apps.Count | Should -BeGreaterThan 0
        foreach ($a in $apps) {
            $a.purpose | Should -Not -BeNullOrEmpty
            if ($a.source -eq 'winget') { $a.id | Should -Not -BeNullOrEmpty }
        }
    }
    It 'appx-remove.json has unique names' {
        $list = Read-RbJsonArray -Path (Join-Path $script:Root 'config/appx-remove.json')
        $names = @($list | ForEach-Object { $_.name.ToLowerInvariant() })
        @($names | Sort-Object -Unique).Count | Should -Be $names.Count
    }
    It 'appx-remove.json never removes the Store, App Installer, Terminal or Calculator' {
        $list = Read-RbJsonArray -Path (Join-Path $script:Root 'config/appx-remove.json')
        $names = @($list | ForEach-Object { $_.name })
        foreach ($keep in 'Microsoft.WindowsStore', 'Microsoft.DesktopAppInstaller', 'Microsoft.WindowsTerminal', 'Microsoft.WindowsCalculator') {
            $names | Should -Not -Contain $keep
        }
    }
    It 'desktop settings have unique IDs and a valid kind' {
        $s = Read-RbJsonArray -Path (Join-Path $script:Root 'config/desktop/settings.json')
        $ids = @($s | ForEach-Object { $_.id })
        @($ids | Sort-Object -Unique).Count | Should -Be $ids.Count
        foreach ($x in $s) {
            $x.kind | Should -BeIn @('registry', 'spi')
            if ($x.kind -eq 'registry') {
                $x.path | Should -Match '^(HKCU|HKLM)\\'
                $x.type | Should -BeIn @('DWord', 'QWord', 'String', 'ExpandString')
            }
        }
    }
    It 'terminal and VS Code config parse' {
        { ConvertFrom-Json -InputObject (Get-Content -Raw (Join-Path $script:Root 'config/terminal/settings.json')) } | Should -Not -Throw
        (Read-RbJsonArray -Path (Join-Path $script:Root 'config/vscode/extensions.json')).Count | Should -BeGreaterThan 0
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
