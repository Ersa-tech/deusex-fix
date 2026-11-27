function Get-CombinedPath {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Parts
    )

    if ($Parts.Count -eq 0) {
        throw 'Get-CombinedPath requires at least one path part.'
    }

    $combined = $Parts[0]
    for ($index = 1; $index -lt $Parts.Count; $index++) {
        $combined = Join-Path -Path $combined -ChildPath $Parts[$index]
    }

    return $combined
}

function Get-DeusExFixStateDirectory {
    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        return Join-Path -Path $env:LOCALAPPDATA -ChildPath 'deusex-fix'
    }

    if (-not [string]::IsNullOrWhiteSpace($env:HOME)) {
        return Get-CombinedPath -Parts @($env:HOME, '.local', 'share', 'deusex-fix')
    }

    return Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'deusex-fix'
}

function Clear-ReadOnlyAttribute {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    $item = Get-Item -LiteralPath $Path -Force
    if ($item.PSIsContainer) {
        return
    }

    if ($item.IsReadOnly) {
        $item.IsReadOnly = $false
    }
}

function Get-FileByName {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Directory)) {
        return $null
    }

    foreach ($item in @(Get-ChildItem -LiteralPath $Directory -Force -File)) {
        if ($item.Name -eq $Name) {
            return $item
        }
    }

    return $null
}

function Get-TextEncoding {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    switch ($Name) {
        'utf8bom' {
            return New-Object System.Text.UTF8Encoding -ArgumentList $true
        }
        'unicode' {
            return New-Object System.Text.UnicodeEncoding -ArgumentList $false, $true
        }
        '1252' {
            try {
                return [System.Text.Encoding]::GetEncoding(1252)
            }
            catch {
                return New-Object System.Text.UTF8Encoding -ArgumentList $false
            }
        }
        default {
            return New-Object System.Text.UTF8Encoding -ArgumentList $false
        }
    }
}

function Read-TextFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $encodingName = 'utf8'
    $offset = 0

    if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) {
        $encodingName = 'utf8bom'
        $offset = 3
    }
    elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 255 -and $bytes[1] -eq 254) {
        $encodingName = 'unicode'
        $offset = 2
    }
    else {
        foreach ($byte in $bytes) {
            if ($byte -gt 127) {
                $encodingName = '1252'
                break
            }
        }
    }

    $encoding = Get-TextEncoding -Name $encodingName
    $text = $encoding.GetString($bytes, $offset, $bytes.Length - $offset)
    $text = $text.TrimStart([char]0xFEFF)

    return [pscustomobject]@{
        Text     = $text
        Encoding = $encodingName
    }
}

function Write-TextFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory = $true)]
        [string]$EncodingName
    )

    $encoding = Get-TextEncoding -Name $EncodingName
    [System.IO.File]::WriteAllText($Path, $Text, $encoding)
}

function Test-DirectoryWritable {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $probe = Join-Path -Path $Path -ChildPath ('.deusex-fix-write-test-' + [guid]::NewGuid().ToString('n'))
    try {
        [System.IO.File]::WriteAllText($probe, 'ok')
        return $true
    }
    catch {
        return $false
    }
    finally {
        if (Test-Path -LiteralPath $probe) {
            Remove-Item -LiteralPath $probe -Force
        }
    }
}

function Get-ElevationMessage {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return @(
        "Cannot write to $Path."
        'This usually means Deus Ex is installed under Program Files.'
        'Close this window, right-click fix.cmd, and choose "Run as administrator".'
        'You can also open an elevated PowerShell window and run deusex-fix.ps1 from there.'
        'The tool does not need administrator rights for any other install location, and the compatibility flag is per-user.'
    ) -join [Environment]::NewLine
}
