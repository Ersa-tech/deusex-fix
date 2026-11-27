BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/Common.ps1')
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/ValveKeyValues.ps1')
    $script:FixtureRoot = Join-Path -Path $script:RepoRoot -ChildPath 'tests/fixtures/steam'
}

Describe 'Get-SteamLibrary' {
    It 'reads a modern libraryfolders.vdf fixture' {
        $text = Get-Content -LiteralPath (Join-Path -Path $script:FixtureRoot -ChildPath 'libraryfolders.vdf') -Raw
        $libraries = @(Get-SteamLibrary -Root (Read-ValveKeyValue -Text $text))

        $libraries.Count | Should -Be 2
        $libraries[0].Path | Should -Be 'C:\Program Files (x86)\Steam'
        $libraries[0].AppIds | Should -Be @('228980')
        $libraries[1].Path | Should -Be 'D:\SteamLibrary'
        $libraries[1].AppIds | Should -Contain '6910'
        $libraries[1].AppIds | Should -Contain '730'
    }

    It 'reads a legacy LibraryFolders fixture and ignores the statistics keys' {
        $text = Get-Content -LiteralPath (Join-Path -Path $script:FixtureRoot -ChildPath 'libraryfolders-legacy.vdf') -Raw
        $libraries = @(Get-SteamLibrary -Root (Read-ValveKeyValue -Text $text))

        $libraries.Count | Should -Be 2
        $libraries[0].Path | Should -Be 'E:\Games\Steam'
        $libraries[1].Path | Should -Be 'F:\Steam'
        $libraries[0].AppIds.Count | Should -Be 0
    }
}

Describe 'Get-AppManifestInstallDirectory' {
    It 'reads installdir from the appmanifest fixture' {
        $text = Get-Content -LiteralPath (Join-Path -Path $script:FixtureRoot -ChildPath 'appmanifest_6910.acf') -Raw
        Get-AppManifestInstallDirectory -Text $text | Should -Be 'Deus Ex'
    }
}

Describe 'Find-DeusExGamePath' {
    It 'resolves app 6910 from a libraryfolders file and an appmanifest fixture' {
        $library = Join-Path -Path $TestDrive -ChildPath 'SteamLibrary'
        $steamApps = Join-Path -Path $library -ChildPath 'steamapps'
        $system = Join-Path -Path $steamApps -ChildPath 'common/Deus Ex/System'
        New-Item -ItemType Directory -Path $system -Force | Out-Null
        Set-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusEx.exe') -Value 'fixture' -NoNewline
        Copy-Item -LiteralPath (Join-Path -Path $script:FixtureRoot -ChildPath 'appmanifest_6910.acf') -Destination (Join-Path -Path $steamApps -ChildPath 'appmanifest_6910.acf')

        $other = Join-Path -Path $TestDrive -ChildPath 'OtherLibrary'
        New-Item -ItemType Directory -Path (Join-Path -Path $other -ChildPath 'steamapps') -Force | Out-Null

        $vdfPath = Join-Path -Path $TestDrive -ChildPath 'libraryfolders.vdf'
        $escapedMain = $library.Replace('\', '\\')
        $escapedOther = $other.Replace('\', '\\')
        $vdfLines = @(
            '"libraryfolders"',
            '{',
            '    "0"',
            '    {',
            "        `"path`" `"$escapedOther`"",
            '        "apps"',
            '        {',
            '            "730" "1"',
            '        }',
            '    }',
            '    "1"',
            '    {',
            "        `"path`" `"$escapedMain`"",
            '        "apps"',
            '        {',
            '            "6910" "100"',
            '        }',
            '    }',
            '}'
        )
        Set-Content -LiteralPath $vdfPath -Value $vdfLines

        $found = Find-DeusExGamePath -LibraryFoldersPath $vdfPath
        $found | Should -Be ([System.IO.Path]::GetFullPath((Join-Path -Path $steamApps -ChildPath 'common/Deus Ex')))
    }

    It 'accepts -GamePath pointed at the System folder' {
        $game = Join-Path -Path $TestDrive -ChildPath 'Deus Ex'
        $system = Join-Path -Path $game -ChildPath 'System'
        New-Item -ItemType Directory -Path $system -Force | Out-Null
        Set-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusEx.exe') -Value 'fixture' -NoNewline

        Find-DeusExGamePath -GamePath $system | Should -Be ([System.IO.Path]::GetFullPath($game))
    }

    It 'refuses a folder that does not contain DeusEx.exe' {
        $empty = Join-Path -Path $TestDrive -ChildPath 'empty'
        New-Item -ItemType Directory -Path $empty -Force | Out-Null
        { Find-DeusExGamePath -GamePath $empty } | Should -Throw
    }
}
