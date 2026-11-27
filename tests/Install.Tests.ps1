BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/Common.ps1')
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/Downloads.ps1')
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/Install.ps1')
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/Backup.ps1')
}

Describe 'Get-DeusExDownload' {
    It 'pins the official Kentie and Hanfling archives' {
        $pins = Get-DeusExDownload
        $pins.Kentie.Url | Should -Be 'https://kentie.net/article/dxguide/files/DeusExe-v8.1.zip'
        $pins.Kentie.Size | Should -Be 122198
        $pins.Kentie.Sha256 | Should -Be '490761E8F3B59AB04826C72055432A9337326AE9AC7EAD3BDA4325A527A450E1'
        $pins.OpenGl.Url | Should -Be 'https://coding.hanfling.de/opengldrv/release/OpenGLDrv-DeusEx-1112fm-20261029.zip'
        $pins.OpenGl.Size | Should -Be 1892665
        $pins.OpenGl.Sha256 | Should -Be 'D591D67B9D6E732459D179738F0EBF46BDFAB101782728D5A758E4D07E714A3A'
    }
}

Describe 'Resolve-PinnedFile' {
    It 'deletes a file whose hash does not match the pin' {
        $path = Join-Path -Path $TestDrive -ChildPath 'bad.bin'
        Set-Content -LiteralPath $path -Value 'not-the-archive' -NoNewline
        { Resolve-PinnedFile -Path $path -ExpectedSize 15 -ExpectedSha256 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' } | Should -Throw
        Test-Path -LiteralPath $path | Should -BeFalse
    }
}

Describe 'Expand-ZipArchiveSafe' {
    It 'rejects an archive entry that escapes the destination' {
        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zipPath = Join-Path -Path $TestDrive -ChildPath 'slip.zip'
        $archive = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $entry = $archive.CreateEntry('../evil.txt')
            $writer = New-Object System.IO.StreamWriter ($entry.Open())
            $writer.Write('nope')
            $writer.Dispose()
        }
        finally {
            $archive.Dispose()
        }

        $destination = Join-Path -Path $TestDrive -ChildPath 'unzipped'
        { Expand-ZipArchiveSafe -ZipPath $zipPath -Destination $destination } | Should -Throw
        Test-Path -LiteralPath (Join-Path -Path $TestDrive -ChildPath 'evil.txt') | Should -BeFalse
    }
}

Describe 'Install-KentieLauncher' {
    It 'preserves the stock executable and can be run again' {
        $source = Join-Path -Path $TestDrive -ChildPath 'kentie'
        $system = Join-Path -Path $TestDrive -ChildPath 'System'
        New-Item -ItemType Directory -Path $source -Force | Out-Null
        New-Item -ItemType Directory -Path $system -Force | Out-Null
        Set-Content -LiteralPath (Join-Path -Path $source -ChildPath 'deusex.exe') -Value 'KENTIE' -NoNewline
        Set-Content -LiteralPath (Join-Path -Path $source -ChildPath 'DeusExe.u') -Value 'PACKAGE' -NoNewline
        Set-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusEx.exe') -Value 'STOCK' -NoNewline

        Install-KentieLauncher -SourceDirectory $source -SystemDirectory $system
        Get-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusEx.exe') -Raw | Should -Be 'KENTIE'
        Get-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusEx.exe.orig') -Raw | Should -Be 'STOCK'
        Get-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusExe.u') -Raw | Should -Be 'PACKAGE'

        Set-Content -LiteralPath (Join-Path -Path $source -ChildPath 'deusex.exe') -Value 'KENTIE2' -NoNewline
        Install-KentieLauncher -SourceDirectory $source -SystemDirectory $system
        Get-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusEx.exe') -Raw | Should -Be 'KENTIE2'
        Get-Content -LiteralPath (Join-Path -Path $system -ChildPath 'DeusEx.exe.orig') -Raw | Should -Be 'STOCK'
    }
}

Describe 'Save-DeusExBackup' {
    It 'restores files and deletes files the fix created' {
        $game = Join-Path -Path $TestDrive -ChildPath 'game'
        $system = Join-Path -Path $game -ChildPath 'System'
        New-Item -ItemType Directory -Path $system -Force | Out-Null
        $exe = Join-Path -Path $system -ChildPath 'DeusEx.exe'
        Set-Content -LiteralPath $exe -Value 'STOCK' -NoNewline
        $created = Join-Path -Path $system -ChildPath 'DeusExe.u'

        $backup = Join-Path -Path $TestDrive -ChildPath 'backup-20260101-000000'
        $files = @([pscustomobject]@{
                Source       = $exe
                RelativePath = 'game/System/DeusEx.exe'
            })
        Save-DeusExBackup -BackupDirectory $backup -Files $files -CreatedFiles @($created) -CreatedDirectories @() -AppCompat $null -GamePath $game -SystemPath $system -UserSystemPath (Join-Path -Path $TestDrive -ChildPath 'docs') -RestoreScriptSource (Join-Path -Path $script:RepoRoot -ChildPath 'src/Restore-DeusExFix.ps1')

        Set-Content -LiteralPath $exe -Value 'PATCHED' -NoNewline
        Set-Content -LiteralPath $created -Value 'PACKAGE' -NoNewline
        & (Join-Path -Path $backup -ChildPath 'Restore-DeusExFix.ps1')
        Get-Content -LiteralPath $exe -Raw | Should -Be 'STOCK'
        Test-Path -LiteralPath $created | Should -BeFalse
    }
}
