BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path -Path $script:RepoRoot -ChildPath 'src/AppCompat.ps1')
}

Describe 'Get-MergedAppCompatLayer' {
    It 'creates the Windows compatibility value when none exists' {
        Get-MergedAppCompatLayer -Existing $null | Should -Be '~ DISABLEDXMAXIMIZEDWINDOWEDMODE'
        Get-MergedAppCompatLayer -Existing '   ' | Should -Be '~ DISABLEDXMAXIMIZEDWINDOWEDMODE'
    }

    It 'appends the flag without dropping flags that are already there' {
        Get-MergedAppCompatLayer -Existing '~ HIGHDPIAWARE' | Should -Be '~ HIGHDPIAWARE DISABLEDXMAXIMIZEDWINDOWEDMODE'
    }

    It 'does not duplicate the flag' {
        $once = Get-MergedAppCompatLayer -Existing '~ HIGHDPIAWARE'
        $twice = Get-MergedAppCompatLayer -Existing $once
        $twice | Should -Be $once
        Get-MergedAppCompatLayer -Existing 'DISABLEDXMAXIMIZEDWINDOWEDMODE' | Should -Be 'DISABLEDXMAXIMIZEDWINDOWEDMODE'
        Get-MergedAppCompatLayer -Existing '~ disabledxmaximizedwindowedmode HIGHDPIAWARE' | Should -Be '~ disabledxmaximizedwindowedmode HIGHDPIAWARE'
    }
}
