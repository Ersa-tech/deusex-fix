BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $script:Entry = Join-Path -Path $script:RepoRoot -ChildPath 'deusex-fix.ps1'
}

Describe 'deusex-fix -WhatIf' {
    It 'prints the planned fix and does not change the fixture install' {
        $game = Join-Path -Path $TestDrive -ChildPath 'Deus Ex'
        $docs = Join-Path -Path $TestDrive -ChildPath 'Documents/Deus Ex/System'
        $backup = Join-Path -Path $TestDrive -ChildPath 'backups'
        $cache = Join-Path -Path $TestDrive -ChildPath 'cache'
        Copy-Item -LiteralPath (Join-Path -Path $script:RepoRoot -ChildPath 'tests/fixtures/install') -Destination $game -Recurse

        $exe = Join-Path -Path $game -ChildPath 'System/DeusEx.exe'
        $ini = Join-Path -Path $game -ChildPath 'System/DeusEx.ini'
        $beforeExe = (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash
        $beforeIni = (Get-FileHash -Algorithm SHA256 -LiteralPath $ini).Hash

        $output = & $script:Entry -GamePath $game -UserSystemPath $docs -BackupRoot $backup -CacheDirectory $cache -Width 2560 -Height 1440 -RefreshRate 165 -WhatIf | Out-String

        $output | Should -Match 'deusex-fix'
        $output | Should -Match '2560x1440 at 165 Hz'
        $output | Should -Match 'FPS limit: 165'
        $output | Should -Match 'https://kentie.net/article/dxguide/files/DeusExe-v8\.1\.zip'
        $output | Should -Match '490761E8F3B59AB04826C72055432A9337326AE9AC7EAD3BDA4325A527A450E1'
        $output | Should -Match '122198'
        $output | Should -Match 'https://coding\.hanfling\.de/opengldrv/release/OpenGLDrv-DeusEx-1112fm-20261029\.zip'
        $output | Should -Match 'D591D67B9D6E732459D179738F0EBF46BDFAB101782728D5A758E4D07E714A3A'
        $output | Should -Match '1892665'
        $output | Should -Match 'DeusEx\.exe\.orig'
        $output | Should -Match 'OpenGLDrv\.OpenGLRenderDevice'
        $output | Should -Match 'OpenGLDrv\.OpenGLWindowsClient'
        $output | Should -Match 'UseDirectDraw=False'
        $output | Should -Match 'StartupFullscreen=True'
        $output | Should -Match 'BorderlessFullscreenWindow=True'
        $output | Should -Match 'FPSLimit=165'
        $output | Should -Match 'UseAutoFOV=True'
        $output | Should -Match 'DISABLEDXMAXIMIZEDWINDOWEDMODE'
        $output | Should -Match 'No files were changed\.'

        (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash | Should -Be $beforeExe
        (Get-FileHash -Algorithm SHA256 -LiteralPath $ini).Hash | Should -Be $beforeIni
        Test-Path -LiteralPath $backup | Should -BeFalse
        Test-Path -LiteralPath $cache | Should -BeFalse
        Test-Path -LiteralPath $docs | Should -BeFalse
        Test-Path -LiteralPath (Join-Path -Path $game -ChildPath 'System/DeusEx.exe.orig') | Should -BeFalse
    }
}
