#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
# Tests for scripts/modules/Inventory.psm1 (pure functions; no system state is read or changed).
# Note: module functions return arrays with a leading comma, so assign results to a variable
# before counting or piping them.

BeforeAll {
    Import-Module (Join-Path (Join-Path (Join-Path (Join-Path $PSScriptRoot '..') 'scripts') 'modules') 'Inventory.psm1') -Force
}

Describe 'Protect-InvText' {
    It 'redacts GitHub tokens' {
        Protect-InvText -Text 'token is ghp_abcdefghijklmnopqrstuvwxyz0123456789 ok' |
            Should -Be 'token is <redacted> ok'
    }
    It 'redacts fine-grained GitHub tokens' {
        Protect-InvText -Text 'github_pat_11ABCDEFG0123456789_abcdefghijklmnop' | Should -Be '<redacted>'
    }
    It 'redacts Tailscale auth keys' {
        Protect-InvText -Text 'tailscale up --authkey tskey-auth-kAbCdEf123-XYZ' | Should -Match '<redacted>'
        Protect-InvText -Text 'tailscale up --authkey tskey-auth-kAbCdEf123-XYZ' | Should -Not -Match 'tskey-'
    }
    It 'redacts the password in a URL' {
        Protect-InvText -Text 'https://user:hunter2@example.com/repo.git' | Should -Be 'https://user:<redacted>@example.com/repo.git'
    }
    It 'redacts key=value secrets' {
        Protect-InvText -Text 'app.exe password=hunter2 --verbose' | Should -Be 'app.exe password=<redacted> --verbose'
    }
    It 'redacts --password arguments' {
        Protect-InvText -Text 'tool.exe --password hunter2 --user bob' | Should -Be 'tool.exe --password <redacted> --user bob'
    }
    It 'redacts long key-like strings' {
        Protect-InvText -Text 'KEY=A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0' | Should -Match '<redacted>'
    }
    It 'leaves ordinary paths and command lines alone' {
        $cmd = '"C:\Program Files\Tailscale\tailscaled.exe" -port 41641'
        Protect-InvText -Text $cmd | Should -BeExactly $cmd
    }
    It 'leaves GUIDs alone' {
        $g = '{d48179be-ec20-11d1-b6b8-00c04fa372a7}'
        Protect-InvText -Text $g | Should -BeExactly $g
    }
    It 'passes null and empty through' {
        Protect-InvText -Text '' | Should -BeNullOrEmpty
        Protect-InvText -Text $null | Should -BeNullOrEmpty
    }
}

Describe 'Protect-InvNamedValue' {
    It 'redacts the whole value when the name looks secret' {
        Protect-InvNamedValue -Name 'GITHUB_TOKEN' -Value 'anything' | Should -Be '<redacted>'
        Protect-InvNamedValue -Name 'DB_PASSWORD' -Value 'anything' | Should -Be '<redacted>'
    }
    It 'keeps ordinary values' {
        Protect-InvNamedValue -Name 'TEMP' -Value 'C:\Users\r\AppData\Local\Temp' | Should -Be 'C:\Users\r\AppData\Local\Temp'
    }
    It 'still redacts secret-looking parts of ordinary names' {
        Protect-InvNamedValue -Name 'GIT_REMOTE' -Value 'https://me:s3cret@github.com/x' | Should -Be 'https://me:<redacted>@github.com/x'
    }
}

Describe 'ConvertTo-InvEnvItems' {
    It 'splits PATH into entries and redacts secret variables' {
        $vars = [ordered]@{ Path = 'C:\a;C:\b;;'; API_TOKEN = 'abc'; HOME = 'C:\Users\r' }
        $items = ConvertTo-InvEnvItems -Variables $vars -Scope 'user'
        $path = $items | Where-Object { $_.Name -eq 'Path' }
        $path.Entries | Should -Be @('C:\a', 'C:\b')
        $path.Value | Should -BeNullOrEmpty
        ($items | Where-Object { $_.Name -eq 'API_TOKEN' }).Value | Should -Be '<redacted>'
        ($items | Where-Object { $_.Name -eq 'HOME' }).Value | Should -Be 'C:\Users\r'
    }
}

Describe 'ConvertTo-InvJsonText' {
    It 'writes keys in insertion order with 2-space indent' {
        $text = ConvertTo-InvJsonText -Value ([ordered]@{ b = 1; a = 'x' })
        $text | Should -BeExactly "{`n  `"b`": 1,`n  `"a`": `"x`"`n}"
    }
    It 'escapes quotes, backslashes and control characters' {
        ConvertTo-InvJsonText -Value ("a`"b\c`n`t" + [char]1) | Should -BeExactly '"a\"b\\c\n\t\u0001"'
    }
    It 'writes empty arrays and objects' {
        ConvertTo-InvJsonText -Value @() | Should -BeExactly '[]'
        ConvertTo-InvJsonText -Value ([ordered]@{}) | Should -BeExactly '{}'
    }
    It 'keeps a one-element array as an array' {
        ConvertTo-InvJsonText -Value @('only') -Compress | Should -BeExactly '["only"]'
    }
    It 'writes booleans, null and numbers' {
        ConvertTo-InvJsonText -Value ([ordered]@{ t = $true; f = $false; n = $null; i = 42; d = 1.5 }) -Compress |
            Should -BeExactly '{"t":true,"f":false,"n":null,"i":42,"d":1.5}'
    }
    It 'round-trips through ConvertFrom-Json' {
        $obj = [ordered]@{ Name = 'Git'; Sources = @('registry', 'winget'); Nested = [ordered]@{ x = 1 } }
        $back = ConvertTo-InvJsonText -Value $obj | ConvertFrom-Json
        $back.Name | Should -Be 'Git'
        @($back.Sources) | Should -Be @('registry', 'winget')
        $back.Nested.x | Should -Be 1
    }
    It 'serialises objects read back from JSON the same way' {
        $obj = [ordered]@{ Id = 'a'; Version = '1.0' }
        $text = ConvertTo-InvJsonText -Value $obj
        ConvertTo-InvJsonText -Value ($text | ConvertFrom-Json) | Should -BeExactly $text
    }
}

Describe 'Get-InvSortedItems and Get-InvUniqueItems' {
    It 'sorts by key fields regardless of input order' {
        $a = @(
            [ordered]@{ Id = 'b'; V = 1 },
            [ordered]@{ Id = 'a'; V = 2 },
            [ordered]@{ Id = 'c'; V = 3 }
        )
        $sorted = Get-InvSortedItems -Items $a -Key @('Id')
        @($sorted | ForEach-Object { $_.Id }) | Should -Be @('a', 'b', 'c')
        $sorted2 = Get-InvSortedItems -Items @($a[2], $a[0], $a[1]) -Key @('Id')
        (ConvertTo-InvJsonText -Value $sorted2) | Should -BeExactly (ConvertTo-InvJsonText -Value $sorted)
    }
    It 'orders items with equal keys deterministically' {
        $x = [ordered]@{ Id = 'same'; V = 1 }
        $y = [ordered]@{ Id = 'same'; V = 2 }
        $one = ConvertTo-InvJsonText -Value (Get-InvSortedItems -Items @($x, $y) -Key @('Id'))
        $two = ConvertTo-InvJsonText -Value (Get-InvSortedItems -Items @($y, $x) -Key @('Id'))
        $one | Should -BeExactly $two
    }
    It 'drops exact duplicates only' {
        $items = @([ordered]@{ A = 1 }, [ordered]@{ A = 1 }, [ordered]@{ A = 2 })
        (Get-InvUniqueItems -Items $items).Count | Should -Be 2
    }
}

Describe 'Get-InvNormalizedName' {
    It 'ignores case, versions, architecture and parentheses' {
        Get-InvNormalizedName 'Mozilla Firefox (x64 en-US)' | Should -Be 'mozilla firefox'
        Get-InvNormalizedName 'Git version 2.47.1' | Should -Be 'git version'
        Get-InvNormalizedName 'Python 3.12.4 (64-bit)' | Should -Be 'python'
        Get-InvNormalizedName '7-Zip 24.08 (x64)' | Should -Be '7 zip'
    }
    It 'returns empty for blank names' {
        Get-InvNormalizedName '' | Should -Be ''
    }
}

Describe 'Get-InvPublisherName' {
    It 'reads O= or CN= from certificate subjects' {
        Get-InvPublisherName 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US' | Should -Be 'Microsoft Corporation'
        Get-InvPublisherName 'CN=5E5A2B4C-1234' | Should -Be '5E5A2B4C-1234'
        Get-InvPublisherName 'Mozilla' | Should -Be 'Mozilla'
    }
}

Describe 'Merge-InvApps' {
    BeforeAll {
        $winget = @(
            [ordered]@{ Id = 'Git.Git'; Name = 'Git'; Version = '2.47.1'; Source = 'winget' },
            [ordered]@{ Id = 'Mozilla.Firefox'; Name = 'Mozilla Firefox (x64 en-US)'; Version = '133.0'; Source = 'winget' }
        )
        $programs = @(
            [ordered]@{ Name = 'Git'; Version = '2.47.1'; Publisher = 'The Git Development Community'; Scope = 'machine'; View = '64-bit'; KeyName = 'Git_is1' },
            [ordered]@{ Name = 'Mozilla Firefox (x64 en-US)'; Version = '133.0'; Publisher = 'Mozilla'; Scope = 'machine'; View = '64-bit'; KeyName = 'Mozilla Firefox' },
            [ordered]@{ Name = 'Vendor Tool 1.2'; Version = '1.2'; Publisher = 'Vendor Inc.'; Scope = 'machine'; View = '64-bit'; KeyName = '{GUID-1}' },
            [ordered]@{ Name = 'Vendor Tool 1.2'; Version = '1.2'; Publisher = 'Vendor Inc.'; Scope = 'machine'; View = '32-bit'; KeyName = '{GUID-2}' }
        )
        $appx = @(
            [ordered]@{ Name = 'Microsoft.WindowsCalculator'; Version = '11.2'; Publisher = 'CN=Microsoft Corporation, O=Microsoft Corporation'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' },
            [ordered]@{ Name = 'Microsoft.VCLibs.140.00'; Version = '14.0'; Publisher = 'CN=Microsoft Corporation'; IsFramework = $true; NonRemovable = $false; SignatureKind = 'Store' },
            [ordered]@{ Name = 'Microsoft.Windows.ShellExperienceHost'; Version = '10.0'; Publisher = 'CN=Microsoft Windows'; IsFramework = $false; NonRemovable = $true; SignatureKind = 'System' }
        )
        $apps = Merge-InvApps -Winget $winget -Programs $programs -Appx $appx
    }
    It 'links registry programs to winget packages by name' {
        $git = $apps | Where-Object { $_.Id -eq 'winget:Git.Git' }
        $git.Sources | Should -Be @('registry', 'winget')
        $git.Publisher | Should -Be 'The Git Development Community'
    }
    It 'lists programs without a winget match once, as manual installs' {
        $manual = @($apps | Where-Object { $_.Origin -eq 'manual' })
        $manual.Count | Should -Be 1
        $manual[0].Id | Should -Be 'manual:vendor inc|vendor tool'
    }
    It 'includes removable Store apps but not frameworks or system packages' {
        @($apps | Where-Object { $_.Origin -eq 'appx' } | ForEach-Object { $_.Id }) | Should -Be @('appx:Microsoft.WindowsCalculator')
    }
    It 'returns apps sorted by Id' {
        $ids = @($apps | ForEach-Object { $_.Id })
        $sortedIds = [string[]]$ids.Clone()
        [Array]::Sort($sortedIds, [System.StringComparer]::Ordinal)
        $ids | Should -Be $sortedIds
    }
}

Describe 'Compare-InvCategory' {
    It 'reports added, removed, updated and changed items' {
        $from = @(
            [ordered]@{ Id = 'a'; Version = '1.0'; Path = 'x' },
            [ordered]@{ Id = 'b'; Version = '1.0'; Path = 'x' },
            [ordered]@{ Id = 'c'; Version = '1.0'; Path = 'x' }
        )
        $to = @(
            [ordered]@{ Id = 'a'; Version = '1.0'; Path = 'x' },
            [ordered]@{ Id = 'b'; Version = '2.0'; Path = 'y' },
            [ordered]@{ Id = 'd'; Version = '1.0'; Path = 'x' }
        )
        $changes = Compare-InvCategory -From $from -To $to -Key @('Id')
        @($changes | Where-Object { $_.Change -eq 'Added' }).Key | Should -Be 'd'
        @($changes | Where-Object { $_.Change -eq 'Removed' }).Key | Should -Be 'c'
        $upd = @($changes | Where-Object { $_.Change -eq 'Updated' })
        $upd.Count | Should -Be 1
        $upd[0].Old | Should -Be '"1.0"'
        $upd[0].New | Should -Be '"2.0"'
        @($changes | Where-Object { $_.Change -eq 'Changed' }).Field | Should -Be 'Path'
    }
    It 'finds nothing when both sides are identical' {
        $items = @([ordered]@{ Id = 'a'; Version = '1' })
        $changes = Compare-InvCategory -From $items -To $items -Key @('Id')
        $changes.Count | Should -Be 0
    }
    It 'compares items read back from JSON with live items' {
        $live = @([ordered]@{ Id = 'a'; Version = '1'; Sources = @('winget') })
        $read = (ConvertTo-InvJsonText -Value $live) | ConvertFrom-Json
        $changes = Compare-InvCategory -From @($read) -To $live -Key @('Id')
        $changes.Count | Should -Be 0
    }
    It 'handles several items with the same key as sets' {
        $from = @([ordered]@{ Id = 'x'; Version = '1' }, [ordered]@{ Id = 'x'; Version = '2' })
        $to = @([ordered]@{ Id = 'x'; Version = '2' }, [ordered]@{ Id = 'x'; Version = '3' })
        $changes = Compare-InvCategory -From $from -To $to -Key @('Id')
        @($changes | Where-Object { $_.Change -eq 'Removed' }).Count | Should -Be 1
        @($changes | Where-Object { $_.Change -eq 'Added' }).Count | Should -Be 1
    }
    It 'reports an app installed then removed between captures' {
        $first = @([ordered]@{ Id = 'winget:Git.Git'; Version = '1' })
        $second = @([ordered]@{ Id = 'winget:Git.Git'; Version = '1' }, [ordered]@{ Id = 'winget:Tool'; Version = '1' })
        $third = $first
        $installed = Compare-InvCategory -From $first -To $second -Key @('Id')
        @($installed | Where-Object { $_.Change -eq 'Added' }).Count | Should -Be 1
        $removed = Compare-InvCategory -From $second -To $third -Key @('Id')
        @($removed | Where-Object { $_.Change -eq 'Removed' }).Count | Should -Be 1
    }
}

Describe 'ConvertFrom-InvWslList' {
    It 'parses wsl --list --verbose output' {
        $lines = @(
            '  NAME            STATE           VERSION',
            '* Ubuntu-24.04    Running         2',
            '  Ubuntu-test     Stopped         2'
        )
        $d = ConvertFrom-InvWslList -Lines $lines
        $d.Count | Should -Be 2
        $d[0].Name | Should -Be 'Ubuntu-24.04'
        $d[0].IsDefault | Should -BeTrue
        $d[0].State | Should -Be 'Running'
        $d[1].IsDefault | Should -BeFalse
        $d[1].Version | Should -Be 2
    }
    It 'strips NUL characters from UTF-16 output' {
        $line = (('* Ubuntu-24.04    Stopped    2').ToCharArray() | ForEach-Object { "$_`0" }) -join ''
        (ConvertFrom-InvWslList -Lines @($line))[0].Name | Should -Be 'Ubuntu-24.04'
    }
    It 'returns nothing when there are no distros' {
        (ConvertFrom-InvWslList -Lines @('Windows Subsystem for Linux has no installed distributions.')).Count | Should -Be 0
    }
}

Describe 'ConvertFrom-InvExtensionFolderNames' {
    It 'parses extension folder names including platform suffixes' {
        $e = ConvertFrom-InvExtensionFolderNames -Names @('ms-python.python-2024.1.0-win32-x64', 'GitHub.copilot-1.250.0', '.obsolete', 'extensions.json') -Editor 'vscode' -Side 'windows'
        $e.Count | Should -Be 2
        $e[0].Id | Should -Be 'ms-python.python'
        $e[0].Version | Should -Be '2024.1.0-win32-x64'
        $e[1].Id | Should -Be 'github.copilot'
    }
}

Describe 'Get-InvLinesAfterSentinel' {
    It 'drops lines a shell profile prints before the sentinel' {
        $lines = @('lsd exists; aliasing ls->lsd', '__INV_BEGIN__', 'go version go1.25.4 linux/amd64')
        $out = Get-InvLinesAfterSentinel -Lines $lines
        $out | Should -Be @('go version go1.25.4 linux/amd64')
    }
    It 'returns nothing when the sentinel is missing' {
        $out = Get-InvLinesAfterSentinel -Lines @('noise')
        $out.Count | Should -Be 0
    }
}

Describe 'ConvertFrom-InvVSCodeExtensionsJson' {
    It 'lists installed extensions from extensions.json' {
        $text = '[{"identifier":{"id":"GitHub.copilot"},"version":"1.250.0"},{"identifier":{"id":"ms-python.python"},"version":"2024.1.0"}]'
        $e = ConvertFrom-InvVSCodeExtensionsJson -Text $text -Editor 'vscode' -Side 'windows'
        $e.Count | Should -Be 2
        $e[0].Id | Should -Be 'github.copilot'
        $e[1].Version | Should -Be '2024.1.0'
    }
    It 'returns null for empty or invalid text' {
        ConvertFrom-InvVSCodeExtensionsJson -Text '' -Editor 'vscode' -Side 'wsl' | Should -BeNullOrEmpty
        ConvertFrom-InvVSCodeExtensionsJson -Text 'not json' -Editor 'vscode' -Side 'wsl' | Should -BeNullOrEmpty
    }
}

Describe 'Get-InvExePath' {
    It 'handles quoted paths' {
        Get-InvExePath '"C:\Program Files\App\app.exe" --service' | Should -Be 'C:\Program Files\App\app.exe'
    }
    It 'handles unquoted paths with spaces' {
        Get-InvExePath 'C:\Program Files\App\app.exe -k' | Should -Be 'C:\Program Files\App\app.exe'
    }
    It 'returns null for empty input' {
        Get-InvExePath '' | Should -BeNullOrEmpty
    }
}

Describe 'Get-InvUnclassified' {
    It 'lists apps without a valid decision and decisions for missing apps' {
        $apps = @(
            [ordered]@{ Id = 'winget:A'; Name = 'A'; Publisher = 'P'; Origin = 'winget' },
            [ordered]@{ Id = 'winget:B'; Name = 'B'; Publisher = 'P'; Origin = 'winget' },
            [ordered]@{ Id = 'winget:C'; Name = 'C'; Publisher = 'P'; Origin = 'winget' }
        )
        $decisions = @{
            'winget:A'    = [pscustomobject]@{ id = 'winget:A'; decision = 'keep'; reason = 'needed' }
            'winget:B'    = [pscustomobject]@{ id = 'winget:B'; decision = ''; reason = '' }
            'winget:Gone' = [pscustomobject]@{ id = 'winget:Gone'; decision = 'remove'; reason = 'old' }
        }
        $r = Get-InvUnclassified -Apps $apps -Decisions $decisions
        @($r.Unclassified | ForEach-Object { $_.id }) | Should -Be @('winget:B', 'winget:C')
        $r.Stale | Should -Be @('winget:Gone')
    }
}

Describe 'Read-InvJsonArray' {
    BeforeAll {
        $dir = Join-Path ([System.IO.Path]::GetTempPath()) ('inv-test-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
    }
    AfterAll { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    It 'returns an array for zero, one and many elements' {
        $p0 = Join-Path $dir 'zero.json'; Write-InvJsonFile -Path $p0 -Value @()
        $p1 = Join-Path $dir 'one.json';  Write-InvJsonFile -Path $p1 -Value @([ordered]@{ Id = 'a' })
        $p2 = Join-Path $dir 'two.json';  Write-InvJsonFile -Path $p2 -Value @([ordered]@{ Id = 'a' }, [ordered]@{ Id = 'b' })
        $r0 = Read-InvJsonArray -Path $p0; $r0.GetType().Name | Should -Be 'Object[]'; $r0.Count | Should -Be 0
        $r1 = Read-InvJsonArray -Path $p1; $r1.Count | Should -Be 1; $r1[0].Id | Should -Be 'a'
        $r2 = Read-InvJsonArray -Path $p2; $r2.Count | Should -Be 2
    }
    It 'writes UTF-8 without a byte-order mark and with LF endings' {
        $p = Join-Path $dir 'enc.json'
        Write-InvJsonFile -Path $p -Value ([ordered]@{ Name = 'Caf' + [char]0x00E9 })
        $bytes = [System.IO.File]::ReadAllBytes($p)
        $bytes[0] | Should -Be ([byte][char]'{')
        ([System.Text.Encoding]::UTF8.GetString($bytes)) | Should -Not -Match "`r"
    }
}

Describe 'End-to-end diff and classify on sample captures' {
    BeforeAll {
        $repo = Join-Path ([System.IO.Path]::GetTempPath()) ('inv-repo-' + [guid]::NewGuid().ToString('N'))
        foreach ($label in @('2026-12-01', '2026-12-08')) {
            New-Item -ItemType Directory -Path (Join-Path $repo "config/inventory/$label") -Force | Out-Null
        }
        New-Item -ItemType Directory -Path (Join-Path $repo 'reports') -Force | Out-Null
        $a1 = @([ordered]@{ Id = 'winget:Git.Git'; Name = 'Git'; Publisher = $null; Version = '2.47.0'; Origin = 'winget'; Sources = @('winget') })
        $a2 = @(
            [ordered]@{ Id = 'winget:Git.Git'; Name = 'Git'; Publisher = $null; Version = '2.47.1'; Origin = 'winget'; Sources = @('winget') },
            [ordered]@{ Id = 'manual:x|tool'; Name = 'Tool'; Publisher = 'X'; Version = '1'; Origin = 'manual'; Sources = @('registry') }
        )
        Write-InvJsonFile -Path (Join-Path $repo 'config/inventory/2026-12-01/apps.json') -Value $a1
        Write-InvJsonFile -Path (Join-Path $repo 'config/inventory/2026-12-08/apps.json') -Value $a2
        Write-InvJsonFile -Path (Join-Path $repo 'config/inventory/2026-12-01/manifest.json') -Value ([ordered]@{ Label = '2026-12-01'; CapturedUtc = '2026-12-01T10:00:00Z' })
        Write-InvJsonFile -Path (Join-Path $repo 'config/inventory/2026-12-08/manifest.json') -Value ([ordered]@{ Label = '2026-12-08'; CapturedUtc = '2026-12-08T10:00:00Z' })
        Write-InvJsonFile -Path (Join-Path $repo 'config/apps-decisions.json') -Value @([ordered]@{ id = 'winget:Git.Git'; name = 'Git'; decision = 'keep'; reason = 'source control' })
    }
    AfterAll { Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }

    It 'writes a diff report flagging the new app for review' {
        $r = Invoke-InvDiff -RepoRoot $repo
        $r.From | Should -Be '2026-12-01'
        $r.To | Should -Be '2026-12-08'
        $text = Get-Content -LiteralPath $r.Report -Raw
        $text | Should -Match 'New app without a decision: Tool'
        $text | Should -Match 'Updated'
    }
    It 'proposes decisions only for unclassified apps' {
        $r = Invoke-InvClassify -RepoRoot $repo -Label '2026-12-08'
        $r.Unclassified | Should -Be 1
        $proposed = Read-InvJsonArray -Path $r.Proposed
        $proposed[0].id | Should -Be 'manual:x|tool'
    }
}
