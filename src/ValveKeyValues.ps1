function Get-VdfToken {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $tokens = New-Object System.Collections.Generic.List[string]
    $length = $Text.Length
    $index = 0

    while ($index -lt $length) {
        $char = $Text[$index]
        if ($char -eq ' ' -or $char -eq "`t" -or $char -eq "`r" -or $char -eq "`n") {
            $index++
            continue
        }

        if ($char -eq '/' -and ($index + 1) -lt $length -and $Text[$index + 1] -eq '/') {
            while ($index -lt $length -and $Text[$index] -ne "`n") {
                $index++
            }
            continue
        }

        if ($char -eq '{' -or $char -eq '}') {
            $tokens.Add([string]$char)
            $index++
            continue
        }

        if ($char -eq '"') {
            $index++
            $builder = New-Object System.Text.StringBuilder
            $closed = $false
            while ($index -lt $length) {
                $next = $Text[$index]
                if ($next -eq '\') {
                    if (($index + 1) -ge $length) {
                        throw 'A Valve KeyValues string ends with a dangling backslash.'
                    }
                    $escaped = $Text[$index + 1]
                    if ($escaped -eq 'n') {
                        [void]$builder.Append("`n")
                    }
                    elseif ($escaped -eq 't') {
                        [void]$builder.Append("`t")
                    }
                    else {
                        [void]$builder.Append($escaped)
                    }
                    $index += 2
                    continue
                }
                if ($next -eq '"') {
                    $index++
                    $closed = $true
                    break
                }
                [void]$builder.Append($next)
                $index++
            }
            if (-not $closed) {
                throw 'A Valve KeyValues string is missing its closing quote.'
            }
            $tokens.Add($builder.ToString())
            continue
        }

        $start = $index
        while ($index -lt $length) {
            $bare = $Text[$index]
            if ($bare -eq ' ' -or $bare -eq "`t" -or $bare -eq "`r" -or $bare -eq "`n" -or $bare -eq '"' -or $bare -eq '{' -or $bare -eq '}') {
                break
            }
            $index++
        }
            $tokens.Add($Text.Substring($start, $index - $start))
    }

    return ,$tokens
}

function Read-VdfMap {
    param(
        $Tokens,

        [Parameter(Mandatory = $true)]
        [ref]$Index,

        [Parameter(Mandatory = $true)]
        [bool]$StopAtBrace
    )

    $map = New-Object System.Collections.Specialized.OrderedDictionary
    while ($Index.Value -lt $Tokens.Count) {
        $token = $Tokens[$Index.Value]
        if ($token -eq '}') {
        if ($StopAtBrace) {
            $Index.Value++
            return ,$map
        }
        throw 'Valve KeyValues has an unexpected }.'
        }
        if ($token -eq '{') {
            throw 'Valve KeyValues has an unexpected {.'
        }

        $Index.Value++
        if ($Index.Value -ge $Tokens.Count) {
            throw "Valve KeyValues key '$token' has no value."
        }

        $valueToken = $Tokens[$Index.Value]
        if ($valueToken -eq '{') {
            $Index.Value++
            $map[$token] = Read-VdfMap -Tokens $Tokens -Index $Index -StopAtBrace $true
        }
        else {
            $map[$token] = $valueToken
            $Index.Value++
        }
    }

    if ($StopAtBrace) {
        throw 'Valve KeyValues object is missing a closing }.'
    }

    return ,$map
}

function Read-ValveKeyValue {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $tokens = Get-VdfToken -Text $Text
    $index = 0
    return Read-VdfMap -Tokens $tokens -Index ([ref]$index) -StopAtBrace $false
}

function Test-VdfMap {
    param($Value)
    return $Value -is [System.Collections.IDictionary]
}

function Get-VdfChild {
    param(
        $Map,
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if (-not (Test-VdfMap -Value $Map)) {
        return $null
    }

    foreach ($key in @($Map.Keys)) {
        if ([string]$key -eq $Name) {
            return $Map[$key]
        }
    }

    return $null
}

function Get-SteamLibrary {
    param(
        [Parameter(Mandatory = $true)]
        $Root
    )

    $folders = Get-VdfChild -Map $Root -Name 'libraryfolders'
    if ($null -eq $folders) {
        $folders = $Root
    }

    $records = New-Object System.Collections.ArrayList
    foreach ($key in @($folders.Keys)) {
        $value = $folders[$key]
        if (Test-VdfMap -Value $value) {
            $path = Get-VdfChild -Map $value -Name 'path'
            if ([string]::IsNullOrWhiteSpace([string]$path)) {
                continue
            }
            $appIds = New-Object System.Collections.Generic.List[string]
            $apps = Get-VdfChild -Map $value -Name 'apps'
            if (Test-VdfMap -Value $apps) {
                foreach ($appId in @($apps.Keys)) {
                    $appIds.Add([string]$appId)
                }
            }
            [void]$records.Add([pscustomobject]@{
                    Path   = ([string]$path).Trim().TrimEnd('\', '/')
                    AppIds = @($appIds)
                })
            continue
        }

        if ($key -match '^\d+$' -and -not [string]::IsNullOrWhiteSpace([string]$value)) {
            [void]$records.Add([pscustomobject]@{
                    Path   = ([string]$value).Trim().TrimEnd('\', '/')
                    AppIds = @()
                })
        }
    }

    return @($records)
}

function Get-AppManifestInstallDirectory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Text
    )

    $root = Read-ValveKeyValue -Text $Text
    $state = Get-VdfChild -Map $root -Name 'AppState'
    $installDir = Get-VdfChild -Map $state -Name 'installdir'
    if ([string]::IsNullOrWhiteSpace([string]$installDir)) {
        throw 'appmanifest_6910.acf has no AppState/installdir value.'
    }

    return [string]$installDir
}

function Resolve-ExplicitGamePath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$GamePath
    )

    if (-not (Test-Path -LiteralPath $GamePath)) {
        throw "Game path does not exist: $GamePath"
    }

    $full = [System.IO.Path]::GetFullPath($GamePath)
    $systemExe = Get-CombinedPath -Parts @($full, 'System', 'DeusEx.exe')
    if (Test-Path -LiteralPath $systemExe) {
        return $full
    }

    $leaf = Split-Path -Path $full -Leaf
    $exeHere = Join-Path -Path $full -ChildPath 'DeusEx.exe'
    if ($leaf -eq 'System' -and (Test-Path -LiteralPath $exeHere)) {
        return (Split-Path -Path $full -Parent)
    }

    throw "No DeusEx.exe under '$GamePath'. Pass the Deus Ex folder (the one that contains System), or pass that System folder."
}

function Get-LibrarySteamAppsPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$LibraryPath
    )

    $trimmed = $LibraryPath.TrimEnd('\', '/')
    $leaf = Split-Path -Path $trimmed -Leaf
    if ($leaf -eq 'steamapps') {
        return $trimmed
    }

    return Join-Path -Path $trimmed -ChildPath 'steamapps'
}

function Find-DeusExGamePath {
    param(
        [string]$LibraryFoldersPath,
        [string]$GamePath
    )

    if (-not [string]::IsNullOrWhiteSpace($GamePath)) {
        return Resolve-ExplicitGamePath -GamePath $GamePath
    }

    if ([string]::IsNullOrWhiteSpace($LibraryFoldersPath)) {
        $LibraryFoldersPath = Find-SteamLibraryFoldersPath
    }

    if (-not (Test-Path -LiteralPath $LibraryFoldersPath)) {
        throw "Steam libraryfolders.vdf was not found at '$LibraryFoldersPath'. Re-run and pass -GamePath."
    }

    $parsed = Read-ValveKeyValue -Text (Read-TextFile -Path $LibraryFoldersPath).Text
    $libraries = @(Get-SteamLibrary -Root $parsed)

    $vdfDirectory = Split-Path -Path $LibraryFoldersPath -Parent
    if ((Split-Path -Path $vdfDirectory -Leaf) -eq 'steamapps') {
        $mainRoot = Split-Path -Path $vdfDirectory -Parent
        $alreadyListed = $false
        foreach ($library in $libraries) {
            if ($library.Path -eq $mainRoot) {
                $alreadyListed = $true
                break
            }
        }
        if (-not $alreadyListed) {
            $libraries = @([pscustomobject]@{ Path = $mainRoot; AppIds = @() }) + $libraries
        }
    }

    $foundGames = New-Object System.Collections.Generic.List[string]
    $checked = New-Object System.Collections.Generic.List[string]
    foreach ($library in $libraries) {
        $steamApps = Get-LibrarySteamAppsPath -LibraryPath $library.Path
        $manifest = Join-Path -Path $steamApps -ChildPath 'appmanifest_6910.acf'
        $checked.Add($manifest)
        if (-not (Test-Path -LiteralPath $manifest)) {
            continue
        }

        $installDir = Get-AppManifestInstallDirectory -Text (Read-TextFile -Path $manifest).Text
        $game = Get-CombinedPath -Parts @($steamApps, 'common', $installDir)
        $exe = Get-CombinedPath -Parts @($game, 'System', 'DeusEx.exe')
        if (Test-Path -LiteralPath $exe) {
            $fullGame = [System.IO.Path]::GetFullPath($game)
            if (-not $foundGames.Contains($fullGame)) {
                $foundGames.Add($fullGame)
            }
        }
    }

    if ($foundGames.Count -eq 1) {
        return $foundGames[0]
    }

    if ($foundGames.Count -gt 1) {
        $list = $foundGames -join [Environment]::NewLine
        throw "More than one Deus Ex install was found. Re-run with -GamePath and pick one:$([Environment]::NewLine)$list"
    }

    $looked = $checked -join [Environment]::NewLine
    throw "Deus Ex (Steam app 6910) was not found. Re-run with -GamePath. Manifests checked:$([Environment]::NewLine)$looked"
}

function Find-SteamLibraryFoldersPath {
    $candidates = New-Object System.Collections.Generic.List[string]
    $registryKeys = @(
        'HKCU:\Software\Valve\Steam',
        'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam',
        'HKLM:\SOFTWARE\Valve\Steam'
    )

    foreach ($registryKey in $registryKeys) {
        try {
            if (-not (Test-Path -LiteralPath $registryKey)) {
                continue
            }
            $properties = Get-ItemProperty -LiteralPath $registryKey
            $install = $properties.SteamPath
            if ([string]::IsNullOrWhiteSpace([string]$install)) {
                $install = $properties.InstallPath
            }
            if (-not [string]::IsNullOrWhiteSpace([string]$install)) {
                $candidates.Add(([string]$install).Replace('/', '\'))
            }
        }
        catch {
            continue
        }
    }

    foreach ($candidate in @($candidates)) {
        $vdf = Get-CombinedPath -Parts @($candidate, 'steamapps', 'libraryfolders.vdf')
        if (Test-Path -LiteralPath $vdf) {
            return [System.IO.Path]::GetFullPath($vdf)
        }
    }

    throw 'Steam is not installed, or libraryfolders.vdf could not be read. Re-run and pass -GamePath pointing at the Deus Ex folder.'
}
