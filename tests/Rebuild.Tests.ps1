#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Tests for scripts/modules/Rebuild.psm1 (pure functions) and the rebuild config files.

BeforeAll {
    $script:Root = Join-Path $PSScriptRoot '..'
    Import-Module (Join-Path (Join-Path (Join-Path $script:Root 'scripts') 'modules') 'Rebuild.psm1') -Force
}

Describe 'Get-RbAppPlan' {
    It 'decides per app what to do' {
        $apps = @(
            [pscustomobject]@{ name = 'Git'; source = 'winget'; id = 'Git.Git' }
            [pscustomobject]@{ name = 'Tailscale'; source = 'winget'; id = 'Tailscale.Tailscale' }
            [pscustomobject]@{ name = 'RustDesk'; source = 'github:rustdesk/rustdesk'; id = '' }
            [pscustomobject]@{ name = 'Ubuntu'; source = 'wsl'; id = '' }
        )
        $plan = Get-RbAppPlan -Apps $apps -InstalledIds @('git.git') -InstalledNames @('Other')
        ($plan | Where-Object Name -eq 'Git').Action | Should -Be 'present'
        ($plan | Where-Object Name -eq 'Tailscale').Action | Should -Be 'install'
        ($plan | Where-Object Name -eq 'RustDesk').Action | Should -Be 'github'
        ($plan | Where-Object Name -eq 'Ubuntu').Action | Should -Be 'other'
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
    It 'the answer file is valid XML and holds no password' {
        [xml]$x = Get-Content -Raw (Join-Path $script:Root 'config/install/autounattend.xml')
        $ns = New-Object System.Xml.XmlNamespaceManager($x.NameTable)
        $ns.AddNamespace('u', 'urn:schemas-microsoft-com:unattend')
        $nodes = $x.SelectNodes('//u:LocalAccount/u:Password/u:Value', $ns)
        $nodes.Count | Should -Be 1
        $nodes[0].InnerText | Should -BeNullOrEmpty
    }
}
