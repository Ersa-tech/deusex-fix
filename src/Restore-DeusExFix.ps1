#Requires -Version 5.1
<#
.SYNOPSIS
    Restores the Deus Ex files saved in this backup folder.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param()

$ErrorActionPreference = 'Stop'

function Get-RestorePath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RelativePath
    )

    $path = $PSScriptRoot
    foreach ($part in @($RelativePath -split '[\\/]')) {
        if (-not [string]::IsNullOrWhiteSpace($part)) {
            $path = Join-Path -Path $path -ChildPath $part
        }
    }
    return $path
}

function Clear-RestoreReadOnly {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }
    $item = Get-Item -LiteralPath $Path -Force
    if (-not $item.PSIsContainer -and $item.IsReadOnly) {
        $item.IsReadOnly = $false
    }
}

$manifestPath = Join-Path -Path $PSScriptRoot -ChildPath 'manifest.clixml'
if (-not (Test-Path -LiteralPath $manifestPath)) {
    throw "This backup has no manifest.clixml: $PSScriptRoot"
}

$manifest = Import-Clixml -LiteralPath $manifestPath
$files = @($manifest.Files)
$createdFiles = @($manifest.CreatedFiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
$createdDirectories = @($manifest.CreatedDirectories | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })

Write-Output "Restore Deus Ex from $PSScriptRoot"
Write-Output "Game: $($manifest.GamePath)"
foreach ($file in $files) {
    if ($null -eq $file) {
        continue
    }
    Write-Output "Restore $($file.Source)"
}
foreach ($created in $createdFiles) {
    Write-Output "Delete $created"
}
if ($manifest.AppCompat -and -not [string]::IsNullOrWhiteSpace([string]$manifest.AppCompat.KeyPath)) {
    if ($manifest.AppCompat.Existed) {
        Write-Output "Restore compatibility flag for $($manifest.AppCompat.ValueName)"
    }
    else {
        Write-Output "Remove compatibility flag for $($manifest.AppCompat.ValueName)"
    }
}

if (-not $PSCmdlet.ShouldProcess([string]$manifest.GamePath, 'Restore this Deus Ex backup')) {
    Write-Output 'No files were changed.'
    return
}

foreach ($file in $files) {
    if ($null -eq $file -or [string]::IsNullOrWhiteSpace([string]$file.Source)) {
        continue
    }
    $source = Get-RestorePath -RelativePath ([string]$file.RelativePath)
    if (-not (Test-Path -LiteralPath $source)) {
        throw "Backup is missing $($file.RelativePath). Restore stopped before this file."
    }
    $destinationParent = Split-Path -Path ([string]$file.Source) -Parent
    if (-not (Test-Path -LiteralPath $destinationParent)) {
        New-Item -ItemType Directory -Path $destinationParent -Force | Out-Null
    }
    Clear-RestoreReadOnly -Path ([string]$file.Source)
    Copy-Item -LiteralPath $source -Destination ([string]$file.Source) -Force
}

foreach ($created in $createdFiles) {
    if (Test-Path -LiteralPath $created) {
        Clear-RestoreReadOnly -Path $created
        Remove-Item -LiteralPath $created -Force
    }
}

$directoryList = @($createdDirectories | Sort-Object { ([string]$_).Length } -Descending)
foreach ($directory in $directoryList) {
    if (-not (Test-Path -LiteralPath $directory)) {
        continue
    }
    $remaining = @(Get-ChildItem -LiteralPath $directory -Force)
    if ($remaining.Count -eq 0) {
        Remove-Item -LiteralPath $directory -Force
    }
}

if ($manifest.AppCompat -and -not [string]::IsNullOrWhiteSpace([string]$manifest.AppCompat.KeyPath)) {
    $keyPath = [string]$manifest.AppCompat.KeyPath
    $valueName = [string]$manifest.AppCompat.ValueName
    if (-not [string]::IsNullOrWhiteSpace($valueName)) {
        if ($manifest.AppCompat.Existed) {
            if (-not (Test-Path -LiteralPath $keyPath)) {
                New-Item -Path $keyPath -Force | Out-Null
            }
            $previous = $manifest.AppCompat.Previous
            if ($null -eq $previous) {
                $previous = ''
            }
            New-ItemProperty -LiteralPath $keyPath -Name $valueName -Value ([string]$previous) -PropertyType String -Force | Out-Null
        }
        elseif (Test-Path -LiteralPath $keyPath) {
            $key = Get-Item -LiteralPath $keyPath
            foreach ($name in @($key.GetValueNames())) {
                if ($name -eq $valueName) {
                    Remove-ItemProperty -LiteralPath $keyPath -Name $name
                    break
                }
            }
        }
    }
}

Write-Output 'Restore finished. Steam still has the original Deus Ex files if this was the backup from before the first fix.'
