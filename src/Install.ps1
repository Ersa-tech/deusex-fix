function Expand-ZipArchiveSafe {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (-not (Test-Path -LiteralPath $Destination)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    }

    $root = [System.IO.Path]::GetFullPath($Destination)
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $archive.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) {
                continue
            }

            $parts = @($entry.FullName -split '[\\/]' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($parts.Count -eq 0) {
                continue
            }

            foreach ($part in $parts) {
                if ($part -eq '..' -or $part -eq '.' -or $part.Contains(':') -or $part.StartsWith('\\')) {
                    throw "Archive entry escapes the destination: $($entry.FullName)"
                }
            }

            $target = $root
            foreach ($part in $parts) {
                $target = Join-Path -Path $target -ChildPath $part
            }
            $target = [System.IO.Path]::GetFullPath($target)
            $prefix = $root.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
            if (-not $target.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Archive entry escapes the destination: $($entry.FullName)"
            }

            $parent = Split-Path -Path $target -Parent
            if (-not (Test-Path -LiteralPath $parent)) {
                New-Item -ItemType Directory -Path $parent -Force | Out-Null
            }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
        }
    }
    finally {
        $archive.Dispose()
    }
}

function Get-NamedFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory,

        [Parameter(Mandatory = $true)]
        [string]$Pattern
    )

    if (-not (Test-Path -LiteralPath $Directory)) {
        return $null
    }

    foreach ($item in @(Get-ChildItem -LiteralPath $Directory -Recurse -File -Force)) {
        if ($item.Name -match $Pattern) {
            return $item
        }
    }
    return $null
}

function Install-KentieLauncher {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string]$SystemDirectory
    )

    $launcher = Get-NamedFile -Directory $SourceDirectory -Pattern '(?i)^deusexe\.exe$'
    if ($null -eq $launcher) {
        $launcher = Get-NamedFile -Directory $SourceDirectory -Pattern '(?i)^deusex\.exe$'
    }
    if ($null -eq $launcher) {
        throw 'The Kentie archive does not contain deusex.exe. Nothing was installed from it.'
    }

    $package = Get-NamedFile -Directory $SourceDirectory -Pattern '(?i)^deusexe\.u$'
    if ($null -eq $package) {
        throw 'The Kentie archive does not contain DeusExe.u. Nothing was installed from it.'
    }

    $stock = Join-Path -Path $SystemDirectory -ChildPath 'DeusEx.exe'
    $original = Join-Path -Path $SystemDirectory -ChildPath 'DeusEx.exe.orig'
    if (-not (Test-Path -LiteralPath $stock) -and -not (Test-Path -LiteralPath $original)) {
        throw "System\DeusEx.exe is missing from $SystemDirectory."
    }

    if (-not (Test-Path -LiteralPath $original)) {
        Clear-ReadOnlyAttribute -Path $stock
        Move-Item -LiteralPath $stock -Destination $original
    }

    $installed = Join-Path -Path $SystemDirectory -ChildPath 'DeusEx.exe'
    if (Test-Path -LiteralPath $installed) {
        Clear-ReadOnlyAttribute -Path $installed
    }
    Copy-Item -LiteralPath $launcher.FullName -Destination $installed -Force

    $packageDestination = Join-Path -Path $SystemDirectory -ChildPath 'DeusExe.u'
    if (Test-Path -LiteralPath $packageDestination) {
        Clear-ReadOnlyAttribute -Path $packageDestination
    }
    Copy-Item -LiteralPath $package.FullName -Destination $packageDestination -Force
}

function Install-OpenGlDriver {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string]$SystemDirectory
    )

    $names = @('OpenGLDrv.dll', 'OpenGLDrv.int', 'OpenGLDrv.txt')
    foreach ($name in $names) {
        $source = Get-NamedFile -Directory $SourceDirectory -Pattern ('(?i)^' + [regex]::Escape($name) + '$')
        if ($null -eq $source) {
            throw "The OpenGLDrv archive does not contain $name. Nothing from this archive was left half-installed beyond files already copied."
        }
        $destination = Join-Path -Path $SystemDirectory -ChildPath $name
        if (Test-Path -LiteralPath $destination) {
            Clear-ReadOnlyAttribute -Path $destination
        }
        Copy-Item -LiteralPath $source.FullName -Destination $destination -Force
    }
}

function Get-RunningDeusExProcess {
    $found = New-Object System.Collections.ArrayList
    foreach ($name in @('DeusEx')) {
        foreach ($process in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            [void]$found.Add($process)
        }
    }
    return @($found | Sort-Object -Property Id -Unique)
}
