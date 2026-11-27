$script:DeusExAppCompatFlag = 'DISABLEDXMAXIMIZEDWINDOWEDMODE'
$script:DeusExAppCompatKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'

function Get-DeusExAppCompatFlag {
    return $script:DeusExAppCompatFlag
}

function Get-DeusExAppCompatKey {
    return $script:DeusExAppCompatKey
}

function Get-MergedAppCompatLayer {
    param(
        [AllowNull()]
        [string]$Existing,

        [string]$Flag = ''
    )

    if ([string]::IsNullOrWhiteSpace($Flag)) {
        $Flag = Get-DeusExAppCompatFlag
    }

    if ([string]::IsNullOrWhiteSpace($Existing)) {
        return '~ ' + $Flag
    }

    $parts = @($Existing -split '\s+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    foreach ($part in $parts) {
        if ($part -eq $Flag) {
            return ($parts -join ' ')
        }
    }

    return (($parts + $Flag) -join ' ')
}

function Get-AppCompatLayerState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExePath
    )

    $keyPath = Get-DeusExAppCompatKey
    $state = [pscustomobject]@{
        KeyPath   = $keyPath
        ValueName = $ExePath
        Existed   = $false
        Value     = $null
        Readable  = $true
    }

    try {
        if (-not (Test-Path -LiteralPath $keyPath)) {
            return $state
        }

        $key = Get-Item -LiteralPath $keyPath
        foreach ($name in @($key.GetValueNames())) {
            if ($name -eq $ExePath) {
                $state.ValueName = $name
                $state.Existed = $true
                $existing = $key.GetValue($name)
                if ($null -ne $existing) {
                    $state.Value = [string]$existing
                }
                return $state
            }
        }
    }
    catch {
        $state.Readable = $false
    }

    return $state
}

function Set-AppCompatLayer {
    param(
        [Parameter(Mandatory = $true)]
        [string]$KeyPath,

        [Parameter(Mandatory = $true)]
        [string]$ValueName,

        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    try {
        if (-not (Test-Path -LiteralPath $KeyPath)) {
            New-Item -Path $KeyPath -Force | Out-Null
        }
        New-ItemProperty -LiteralPath $KeyPath -Name $ValueName -Value $Value -PropertyType String -Force | Out-Null
    }
    catch {
        throw "Could not set the per-user compatibility flag for $ValueName. $($_.Exception.Message)"
    }
}

function Restore-AppCompatLayer {
    param(
        [Parameter(Mandatory = $true)]
        $AppCompat
    )

    if ($null -eq $AppCompat -or [string]::IsNullOrWhiteSpace([string]$AppCompat.KeyPath)) {
        return
    }

    $keyPath = [string]$AppCompat.KeyPath
    $valueName = [string]$AppCompat.ValueName
    if ([string]::IsNullOrWhiteSpace($valueName)) {
        return
    }

    if (-not (Test-Path -LiteralPath $keyPath)) {
        if (-not $AppCompat.Existed) {
            return
        }
        throw "Cannot restore the compatibility flag because $keyPath does not exist."
    }

    if ($AppCompat.Existed) {
        Set-AppCompatLayer -KeyPath $keyPath -ValueName $valueName -Value ([string]$AppCompat.Previous)
        return
    }

    $key = Get-Item -LiteralPath $keyPath
    $match = $null
    foreach ($name in @($key.GetValueNames())) {
        if ($name -eq $valueName) {
            $match = $name
            break
        }
    }
    if ($null -ne $match) {
        Remove-ItemProperty -LiteralPath $keyPath -Name $match
    }
}
