function Copy-BackupFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Source,

        [Parameter(Mandatory = $true)]
        [string]$BackupDirectory,

        [Parameter(Mandatory = $true)]
        [string]$RelativePath
    )

    $destination = $BackupDirectory
    foreach ($part in @($RelativePath -split '[\\/]')) {
        if (-not [string]::IsNullOrWhiteSpace($part)) {
            $destination = Join-Path -Path $destination -ChildPath $part
        }
    }

    $parent = Split-Path -Path $destination -Parent
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Copy-Item -LiteralPath $Source -Destination $destination -Force
}

function Save-DeusExBackup {
    param(
        [Parameter(Mandatory = $true)]
        [string]$BackupDirectory,

        [Parameter(Mandatory = $true)]
        [object[]]$Files,

        [string[]]$CreatedFiles,
        [string[]]$CreatedDirectories,

        $AppCompat,

        [Parameter(Mandatory = $true)]
        [string]$GamePath,

        [Parameter(Mandatory = $true)]
        [string]$SystemPath,

        [Parameter(Mandatory = $true)]
        [string]$UserSystemPath,

        [Parameter(Mandatory = $true)]
        [string]$RestoreScriptSource
    )

    if (-not (Test-Path -LiteralPath $BackupDirectory)) {
        New-Item -ItemType Directory -Path $BackupDirectory -Force | Out-Null
    }

    foreach ($file in @($Files)) {
        Copy-BackupFile -Source $file.Source -BackupDirectory $BackupDirectory -RelativePath $file.RelativePath
    }

    $manifest = [pscustomobject]@{
        Version            = 1
        CreatedUtc         = [datetime]::UtcNow.ToString('o')
        GamePath           = $GamePath
        SystemPath         = $SystemPath
        UserSystemPath     = $UserSystemPath
        Files              = @($Files)
        CreatedFiles       = @($CreatedFiles)
        CreatedDirectories = @($CreatedDirectories)
        AppCompat          = $AppCompat
    }

    $manifestPath = Join-Path -Path $BackupDirectory -ChildPath 'manifest.clixml'
    Export-Clixml -LiteralPath $manifestPath -InputObject $manifest -Depth 6

    Copy-Item -LiteralPath $RestoreScriptSource -Destination (Join-Path -Path $BackupDirectory -ChildPath 'Restore-DeusExFix.ps1') -Force

    $undoCmd = @"
@echo off
setlocal
cd /d "%~dp0"
echo %cmdcmdline% | find /i "%~f0" >nul
set DOUBLECLICK=%ERRORLEVEL%
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Restore-DeusExFix.ps1" %*
set ERR=%ERRORLEVEL%
if "%DOUBLECLICK%"=="0" pause
exit /b %ERR%
"@
    $undoCmd = $undoCmd -replace "(?<!`r)`n", "`r`n"
    $undoEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    [System.IO.File]::WriteAllText((Join-Path -Path $BackupDirectory -ChildPath 'undo.cmd'), $undoCmd, $undoEncoding)

    $note = @(
        'deusex-fix backup'
        "Created (UTC): $($manifest.CreatedUtc)"
        "Game: $GamePath"
        ''
        'This folder is a snapshot of the files the tool was about to change.'
        'Restore it by double-clicking undo.cmd in this folder,'
        'or by running Restore-DeusExFix.ps1 from PowerShell.'
        ''
        'undo.cmd in the deusex-fix folder restores the oldest snapshot,'
        'which is the copy from before the first successful run.'
    ) -join "`r`n"
    $noteEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    [System.IO.File]::WriteAllText((Join-Path -Path $BackupDirectory -ChildPath 'BACKUP.txt'), $note, $noteEncoding)
}
