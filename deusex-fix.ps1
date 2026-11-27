#Requires -Version 5.1
<#
.SYNOPSIS
    Fixes the Deus Ex GOTY launch loop on Windows 10 and 11.

.DESCRIPTION
    Installs Kentie's Deus Exe v8.1 and Hanfling's OpenGL renderer for patch
    1.112fm, points DeusEx.ini at that renderer in borderless fullscreen, and
    sets the DISABLEDXMAXIMIZEDWINDOWEDMODE compatibility flag. Downloads are
    checked against pinned sizes and SHA256 hashes. Re-running is safe.
    -WhatIf prints the plan and does not change the game.

.PARAMETER GamePath
    Deus Ex install folder, or its System folder. When omitted, the tool reads
    Steam's libraryfolders.vdf and appmanifest_6910.acf.

.PARAMETER UserSystemPath
    Folder that receives the Documents copy of DeusEx.ini. The default is
    Documents\Deus Ex\System.

.PARAMETER Width
    Desktop width. Pass it together with -Height and -RefreshRate.

.PARAMETER Height
    Desktop height.

.PARAMETER RefreshRate
    Desktop refresh rate. FPSLimit is this value rounded to the nearest integer.

.PARAMETER BackupRoot
    Folder that will contain timestamped backups. The default is
    %LOCALAPPDATA%\deusex-fix\backups.

.PARAMETER CacheDirectory
    Folder for the pinned zip downloads.

.PARAMETER Undo
    Restore a backup. By default this is the oldest snapshot, from before the
    first fix. -Latest restores only the newest snapshot.

.PARAMETER Latest
    With -Undo, restore the newest backup instead of the oldest.
#>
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

$ErrorActionPreference = 'Stop'
$sourceRoot = Join-Path -Path $PSScriptRoot -ChildPath 'src'
. (Join-Path -Path $sourceRoot -ChildPath 'Common.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'ValveKeyValues.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'IniFile.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'AppCompat.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'Display.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'Downloads.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'Install.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'Backup.ps1')
. (Join-Path -Path $sourceRoot -ChildPath 'Invoke-DeusExFix.ps1')

try {
    Invoke-DeusExFix @PSBoundParameters
}
catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    if ([string]::IsNullOrEmpty($MyInvocation.Line)) {
        exit 1
    }
    throw
}
