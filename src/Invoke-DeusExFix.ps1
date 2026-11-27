function Get-DefaultUserSystemPath {
    $documents = [Environment]::GetFolderPath('MyDocuments')
    if ([string]::IsNullOrWhiteSpace($documents)) {
        throw 'Could not resolve the Documents folder. Re-run and pass -UserSystemPath.'
    }
    return Get-CombinedPath -Parts @($documents, 'Deus Ex', 'System')
}

function Add-BackupEntry {
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.ArrayList]$List,

        [string]$Source,

        [Parameter(Mandatory = $true)]
        [string]$RelativePath
    )

    if ([string]::IsNullOrWhiteSpace($Source) -or -not (Test-Path -LiteralPath $Source)) {
        return
    }

    [void]$List.Add([pscustomobject]@{
            Source       = [System.IO.Path]::GetFullPath($Source)
            RelativePath = $RelativePath
        })
}

function Add-CreatedPath {
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.List[string]]$List,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (Test-Path -LiteralPath $Path) {
        return
    }

    $full = [System.IO.Path]::GetFullPath($Path)
    $root = [System.IO.Path]::GetPathRoot($full)
    if (-not [string]::IsNullOrWhiteSpace($root)) {
        $trimmed = $full.TrimEnd('\', '/')
        $trimmedRoot = $root.TrimEnd('\', '/')
        if ($trimmed -eq $trimmedRoot) {
            return
        }
    }

    $List.Add($full)
}

function Get-UndoBackupDirectory {
    param(
        [string]$BackupRoot,
        [switch]$Latest
    )

    $root = $BackupRoot
    if ([string]::IsNullOrWhiteSpace($root)) {
        $pointer = Join-Path -Path (Get-DeusExFixStateDirectory) -ChildPath 'last-backup.txt'
        if (Test-Path -LiteralPath $pointer) {
            $last = (Read-TextFile -Path $pointer).Text.Trim()
            if (-not [string]::IsNullOrWhiteSpace($last)) {
                $parent = Split-Path -Path $last -Parent
                if (-not [string]::IsNullOrWhiteSpace($parent)) {
                    $root = $parent
                }
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($root)) {
        $root = Join-Path -Path (Get-DeusExFixStateDirectory) -ChildPath 'backups'
    }
    if (-not (Test-Path -LiteralPath $root)) {
        throw "No deusex-fix backup was found in $root."
    }

    $directories = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { Test-Path -LiteralPath (Join-Path -Path $_.FullName -ChildPath 'manifest.clixml') } |
            Sort-Object -Property Name)
    if ($directories.Count -eq 0) {
        throw "No deusex-fix backup was found in $root."
    }
    if ($Latest) {
        return $directories[$directories.Count - 1].FullName
    }
    return $directories[0].FullName
}

function Invoke-DeusExFix {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$GamePath,
        [string]$UserSystemPath,
        [int]$Width,
        [int]$Height,
        [int]$RefreshRate,
        [string]$BackupRoot,
        [string]$CacheDirectory,
        [switch]$Undo,
        [switch]$Latest
    )

    if ($Undo) {
        $chosen = Get-UndoBackupDirectory -BackupRoot $BackupRoot -Latest:$Latest
        $restore = Join-Path -Path $chosen -ChildPath 'Restore-DeusExFix.ps1'
        if (-not (Test-Path -LiteralPath $restore)) {
            throw "The backup at $chosen has no Restore-DeusExFix.ps1."
        }
        & $restore -WhatIf:$WhatIfPreference
        return
    }

    $running = @(Get-RunningDeusExProcess)
    if ($running.Count -gt 0) {
        throw 'Deus Ex is running (DeusEx.exe). Close the game, then run deusex-fix again.'
    }

    if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
        $resolvedGame = Resolve-ExplicitGamePath -GamePath $GamePath
    }
    else {
        $resolvedGame = Find-DeusExGamePath
    }

    $systemPath = Join-Path -Path $resolvedGame -ChildPath 'System'
    $exePath = [System.IO.Path]::GetFullPath((Join-Path -Path $systemPath -ChildPath 'DeusEx.exe'))
    $iniPath = Join-Path -Path $systemPath -ChildPath 'DeusEx.ini'
    if (-not (Test-Path -LiteralPath $iniPath)) {
        throw "DeusEx.ini was not found in $systemPath. The Deus Ex install looks incomplete."
    }

    $systemRead = Read-TextFile -Path $iniPath
    if ($systemRead.Text -notmatch '(?m)^\s*\[Engine\.Engine\]') {
        throw "DeusEx.ini does not contain [Engine.Engine]: $iniPath"
    }

    if ([string]::IsNullOrWhiteSpace($UserSystemPath)) {
        $UserSystemPath = Get-DefaultUserSystemPath
    }
    else {
        $UserSystemPath = [System.IO.Path]::GetFullPath($UserSystemPath)
    }

    $display = Resolve-RequestedDisplayMode -Width $Width -Height $Height -RefreshRate $RefreshRate -BoundParameters $PSBoundParameters
    $changes = Get-DeusExIniChangeSet -Width $display.Width -Height $display.Height -FpsLimit $display.RefreshRate
    $systemEdits = @(Get-IniEditDescription -Content $systemRead.Text -Updates $changes.Updates -Minimums $changes.Minimums)

    $userIniPath = Join-Path -Path $UserSystemPath -ChildPath 'DeusEx.ini'
    $userIniExists = Test-Path -LiteralPath $userIniPath
    $userEdits = @()
    if ($userIniExists) {
        $userEdits = @(Get-IniEditDescription -Content (Read-TextFile -Path $userIniPath).Text -Updates $changes.Updates -Minimums $changes.Minimums)
    }

    $compat = Get-AppCompatLayerState -ExePath $exePath
    $mergedLayers = Get-MergedAppCompatLayer -Existing $compat.Value
    $pins = Get-DeusExDownload
    $originalExe = Join-Path -Path $systemPath -ChildPath 'DeusEx.exe.orig'
    $systemUserIni = Join-Path -Path $systemPath -ChildPath 'User.ini'
    $userUserIni = Join-Path -Path $UserSystemPath -ChildPath 'User.ini'

    if ([string]::IsNullOrWhiteSpace($BackupRoot)) {
        $BackupRoot = Join-Path -Path (Get-DeusExFixStateDirectory) -ChildPath 'backups'
    }
    if ([string]::IsNullOrWhiteSpace($CacheDirectory)) {
        $CacheDirectory = Join-Path -Path (Get-DeusExFixStateDirectory) -ChildPath 'cache'
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupDirectory = Join-Path -Path $BackupRoot -ChildPath $stamp
    if (Test-Path -LiteralPath $backupDirectory) {
        $backupDirectory = Join-Path -Path $BackupRoot -ChildPath ($stamp + '-' + (Get-Date -Format 'fff'))
    }

    $plan = New-Object System.Collections.Generic.List[string]
    $plan.Add('deusex-fix')
    $plan.Add('Deus Ex GOTY, Steam app 6910, patch 1.112fm.')
    $plan.Add("Game: $resolvedGame")
    $plan.Add("System: $systemPath")
    $plan.Add("Documents: $UserSystemPath")
    $plan.Add("Display: $($display.Width)x$($display.Height) at $($display.RefreshRate) Hz ($($display.Source))")
    $plan.Add("FPS limit: $($display.RefreshRate)")
    $plan.Add("Backup: $backupDirectory")
    $plan.Add('')
    $plan.Add("Download: $($pins.Kentie.Name)")
    $plan.Add("URL: $($pins.Kentie.Url)")
    $plan.Add("Size: $($pins.Kentie.Size)")
    $plan.Add("SHA256: $($pins.Kentie.Sha256)")
    $plan.Add("Download: $($pins.OpenGl.Name)")
    $plan.Add("URL: $($pins.OpenGl.Url)")
    $plan.Add("Size: $($pins.OpenGl.Size)")
    $plan.Add("SHA256: $($pins.OpenGl.Sha256)")
    $plan.Add('')
    if (Test-Path -LiteralPath $originalExe) {
        $plan.Add('Keep the existing DeusEx.exe.orig and install Kentie''s launcher as DeusEx.exe again.')
    }
    else {
        $plan.Add('Rename stock DeusEx.exe to DeusEx.exe.orig.')
    }
    $plan.Add('Install Kentie''s launcher as System\DeusEx.exe and copy DeusExe.u beside it.')
    $plan.Add('Install System\OpenGLDrv.dll, OpenGLDrv.int, and OpenGLDrv.txt.')
    $plan.Add('')
    $plan.Add('Update System\DeusEx.ini')
    foreach ($edit in $systemEdits) {
        $plan.Add("  $edit")
    }
    $plan.Add('')
    if ($userIniExists) {
        $plan.Add('Update Documents DeusEx.ini')
        foreach ($edit in $userEdits) {
            $plan.Add("  $edit")
        }
    }
    else {
        $plan.Add('Create Documents DeusEx.ini from the updated System ini.')
    }
    if ((Test-Path -LiteralPath $systemUserIni) -and -not (Test-Path -LiteralPath $userUserIni)) {
        $plan.Add('Copy System\User.ini into the Documents System folder.')
    }
    elseif (Test-Path -LiteralPath $userUserIni) {
        $plan.Add('Leave the existing Documents User.ini in place.')
    }
    else {
        $plan.Add('System\User.ini is missing, so it will not be copied.')
    }
    $plan.Add('')
    if ($compat.Readable) {
        $plan.Add("Set HKCU AppCompatFlags Layers for $exePath")
        $plan.Add("  $mergedLayers")
    }
    else {
        $plan.Add('Set HKCU AppCompatFlags Layers to include DISABLEDXMAXIMIZEDWINDOWEDMODE.')
        $plan.Add('The registry could not be read in this session. A real run on Windows writes the per-user flag.')
    }
    $plan.Add('')
    $plan.Add('If System is not writable, the real run stops and asks you to re-run as administrator.')
    $plan.Add("Write undo script: $(Join-Path -Path $backupDirectory -ChildPath 'Restore-DeusExFix.ps1')")

    foreach ($line in @($plan)) {
        Write-Output $line
    }

    if (-not $PSCmdlet.ShouldProcess($resolvedGame, 'Apply the Deus Ex Windows 10/11 fix')) {
        Write-Output 'No files were changed.'
        return
    }

    if (-not (Test-DirectoryWritable -Path $systemPath)) {
        throw (Get-ElevationMessage -Path $systemPath)
    }

    $kentieZip = Get-OfficialDownload -Pin $pins.Kentie -CacheDirectory $CacheDirectory
    $openGlZip = Get-OfficialDownload -Pin $pins.OpenGl -CacheDirectory $CacheDirectory

    $backupFiles = New-Object System.Collections.ArrayList
    foreach ($name in @('DeusEx.exe', 'DeusEx.exe.orig', 'DeusExe.u', 'DeusEx.ini', 'User.ini', 'OpenGLDrv.dll', 'OpenGLDrv.int', 'OpenGLDrv.txt')) {
        $existing = Get-FileByName -Directory $systemPath -Name $name
        if ($null -ne $existing) {
            Add-BackupEntry -List $backupFiles -Source $existing.FullName -RelativePath ("game/System/$($existing.Name)")
        }
    }
    if (Test-Path -LiteralPath $UserSystemPath) {
        foreach ($documentFile in @(Get-ChildItem -LiteralPath $UserSystemPath -Recurse -File -Force)) {
            $rootFull = [System.IO.Path]::GetFullPath($UserSystemPath)
            $prefix = $rootFull.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
            $relative = $documentFile.FullName.Substring($prefix.Length) -replace '\\', '/'
            Add-BackupEntry -List $backupFiles -Source $documentFile.FullName -RelativePath ("documents/$relative")
        }
    }

    $createdFiles = New-Object System.Collections.Generic.List[string]
    $createdDirectories = New-Object System.Collections.Generic.List[string]
    foreach ($name in @('DeusEx.exe.orig', 'DeusExe.u', 'OpenGLDrv.dll', 'OpenGLDrv.int', 'OpenGLDrv.txt')) {
        Add-CreatedPath -List $createdFiles -Path (Join-Path -Path $systemPath -ChildPath $name)
    }
    $userRoot = Split-Path -Path $UserSystemPath -Parent
    Add-CreatedPath -List $createdDirectories -Path $userRoot
    Add-CreatedPath -List $createdDirectories -Path $UserSystemPath
    Add-CreatedPath -List $createdFiles -Path $userIniPath
    if (Test-Path -LiteralPath $systemUserIni) {
        Add-CreatedPath -List $createdFiles -Path $userUserIni
    }

    $appCompatManifest = [pscustomobject]@{
        KeyPath   = $compat.KeyPath
        ValueName = $compat.ValueName
        Existed   = [bool]$compat.Existed
        Previous  = $compat.Value
    }

    $backupParams = @{
        BackupDirectory     = $backupDirectory
        Files               = @($backupFiles)
        CreatedFiles        = @($createdFiles)
        CreatedDirectories  = @($createdDirectories)
        AppCompat           = $appCompatManifest
        GamePath            = $resolvedGame
        SystemPath          = $systemPath
        UserSystemPath      = $UserSystemPath
        RestoreScriptSource = (Join-Path -Path $PSScriptRoot -ChildPath 'Restore-DeusExFix.ps1')
    }
    Save-DeusExBackup @backupParams

    $tempRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('deusex-fix-' + [guid]::NewGuid().ToString('n'))
    try {
        try {
            $kentieDirectory = Join-Path -Path $tempRoot -ChildPath 'kentie'
            $openGlDirectory = Join-Path -Path $tempRoot -ChildPath 'opengl'
            Expand-ZipArchiveSafe -ZipPath $kentieZip -Destination $kentieDirectory
            Expand-ZipArchiveSafe -ZipPath $openGlZip -Destination $openGlDirectory
            Install-KentieLauncher -SourceDirectory $kentieDirectory -SystemDirectory $systemPath
            Install-OpenGlDriver -SourceDirectory $openGlDirectory -SystemDirectory $systemPath
            Update-DeusExIniFile -Path $iniPath -Updates $changes.Updates -Minimums $changes.Minimums
            if (-not (Test-Path -LiteralPath $UserSystemPath)) {
                New-Item -ItemType Directory -Path $UserSystemPath -Force | Out-Null
            }
            if ($userIniExists) {
                Update-DeusExIniFile -Path $userIniPath -Updates $changes.Updates -Minimums $changes.Minimums
            }
            else {
                Copy-Item -LiteralPath $iniPath -Destination $userIniPath -Force
            }
            if ((Test-Path -LiteralPath $systemUserIni) -and -not (Test-Path -LiteralPath $userUserIni)) {
                Copy-Item -LiteralPath $systemUserIni -Destination $userUserIni -Force
            }
            Set-AppCompatLayer -KeyPath $compat.KeyPath -ValueName $compat.ValueName -Value $mergedLayers
        }
        catch {
            throw "The fix stopped. Files already changed can be put back from $backupDirectory. $($_.Exception.Message)"
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force
        }
    }

    $stateDirectory = Get-DeusExFixStateDirectory
    if (-not (Test-Path -LiteralPath $stateDirectory)) {
        New-Item -ItemType Directory -Path $stateDirectory -Force | Out-Null
    }
    $pointerEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
    [System.IO.File]::WriteAllText((Join-Path -Path $stateDirectory -ChildPath 'last-backup.txt'), $backupDirectory, $pointerEncoding)

    Write-Output ''
    Write-Output 'Done. Launch Deus Ex from Steam.'
    Write-Output "Undo this run: $(Join-Path -Path $backupDirectory -ChildPath 'undo.cmd')"
    Write-Output 'undo.cmd next to fix.cmd restores the oldest backup, from before the first fix.'
    Write-Output 'Steam "Verify integrity of game files" puts the stock exe and renderer back. Run deusex-fix again after that.'
}
