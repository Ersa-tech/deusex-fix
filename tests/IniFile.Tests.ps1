BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/Common.ps1')
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/IniFile.ps1')
    $script:FixtureIni = Get-Content -LiteralPath (Join-Path -Path $script:RepoRoot -ChildPath 'tests/fixtures/install/System/DeusEx.ini') -Raw
    $script:Changes = Get-DeusExIniChangeSet -Width 2560 -Height 1440 -FpsLimit 165
}

Describe 'Update-IniContent' {
    It 'points the engine at Hanfling OpenGL and leaves the stock DirectDraw flag alone' {
        $updated = Update-IniContent -Content $script:FixtureIni -Updates $script:Changes.Updates -Minimums $script:Changes.Minimums

        Get-IniValue -Content $updated -Section 'Engine.Engine' -Key 'GameRenderDevice' | Should -Be 'OpenGLDrv.OpenGLRenderDevice'
        Get-IniValue -Content $updated -Section 'Engine.Engine' -Key 'WindowedRenderDevice' | Should -Be 'OpenGLDrv.OpenGLRenderDevice'
        Get-IniValue -Content $updated -Section 'Engine.Engine' -Key 'Render' | Should -Be 'OpenGLDrv.OpenGLRender'
        Get-IniValue -Content $updated -Section 'Engine.Engine' -Key 'ViewportManager' | Should -Be 'OpenGLDrv.OpenGLWindowsClient'
        Get-IniValue -Content $updated -Section 'WinDrv.WindowsClient' -Key 'UseDirectDraw' | Should -Be 'True'
        Get-IniValue -Content $updated -Section 'OpenGLDrv.OpenGLWindowsClient' -Key 'UseDirectDraw' | Should -Be 'False'
        Get-IniValue -Content $updated -Section 'WinDrv.WindowsClient' -Key 'FullscreenViewportX' | Should -Be '2560'
        Get-IniValue -Content $updated -Section 'WinDrv.WindowsClient' -Key 'FullscreenViewportY' | Should -Be '1440'
        Get-IniValue -Content $updated -Section 'WinDrv.WindowsClient' -Key 'FullscreenColorBits' | Should -Be '32'
        Get-IniValue -Content $updated -Section 'WinDrv.WindowsClient' -Key 'StartupFullscreen' | Should -Be 'True'
        Get-IniValue -Content $updated -Section 'WinDrv.WindowsClient' -Key 'BorderlessFullscreenWindow' | Should -Be 'True'
        Get-IniValue -Content $updated -Section 'OpenGLDrv.OpenGLWindowsClient' -Key 'BorderlessFullscreenWindow' | Should -Be 'True'
        Get-IniValue -Content $updated -Section 'DeusExe' -Key 'FPSLimit' | Should -Be '165'
        Get-IniValue -Content $updated -Section 'DeusExe' -Key 'UseAutoFOV' | Should -Be 'True'
        Get-IniValue -Content $updated -Section 'D3DDrv.D3DRenderDevice' -Key 'DetailTextures' | Should -Be 'True'
        $updated | Should -Match '(?m)^; Deus Ex configuration fixture'
    }

    It 'is idempotent and does not duplicate keys' {
        $once = Update-IniContent -Content $script:FixtureIni -Updates $script:Changes.Updates -Minimums $script:Changes.Minimums
        $twice = Update-IniContent -Content $once -Updates $script:Changes.Updates -Minimums $script:Changes.Minimums

        $twice | Should -Be $once
        ([regex]::Matches($twice, 'GameRenderDevice=')).Count | Should -Be 1
        ([regex]::Matches($twice, [regex]::Escape('[OpenGLDrv.OpenGLWindowsClient]'))).Count | Should -Be 1
        ([regex]::Matches($twice, [regex]::Escape('[DeusExe]'))).Count | Should -Be 1
    }

    It 'raises FirstRun to 1100 only when Kentie would treat the ini as a first launch' {
        $low = "[FirstRun]`r`nFirstRun=1099`r`n"
        $raised = Update-IniContent -Content $low -Updates $script:Changes.Updates -Minimums $script:Changes.Minimums
        Get-IniValue -Content $raised -Section 'FirstRun' -Key 'FirstRun' | Should -Be '1100'

        $kept = Update-IniContent -Content $script:FixtureIni -Updates $script:Changes.Updates -Minimums $script:Changes.Minimums
        Get-IniValue -Content $kept -Section 'FirstRun' -Key 'FirstRun' | Should -Be '1112'
    }

    It 'keeps CRLF line endings from the original ini' {
        $crlf = "[Engine.Engine]`r`nGameRenderDevice=D3DDrv.D3DRenderDevice`r`n"
        $updated = Update-IniContent -Content $crlf -Updates $script:Changes.Updates -Minimums $script:Changes.Minimums
        $updated | Should -Match "`r`n"
        $updated | Should -Not -Match "(?<!`r)`n"
    }
}

Describe 'ConvertTo-FpsLimit' {
    BeforeAll {
        . (Join-Path -Path $script:RepoRoot -ChildPath 'src/Display.ps1')
    }

    It 'rounds a fractional refresh rate' {
        ConvertTo-FpsLimit -RefreshRate 59.94 | Should -Be 60
        ConvertTo-FpsLimit -RefreshRate 144 | Should -Be 144
        ConvertTo-FpsLimit -RefreshRate 119.6 | Should -Be 120
    }

    It 'rejects an unknown refresh rate' {
        { ConvertTo-FpsLimit -RefreshRate 1 } | Should -Throw
    }
}
