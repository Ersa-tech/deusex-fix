function Get-IniNewLine {
    param(
        [AllowEmptyString()]
        [string]$Content
    )

    if ($Content -match "`r`n") {
        return "`r`n"
    }
    if ($Content -match "`n") {
        return "`n"
    }
    return "`r`n"
}

function Split-IniLine {
    param(
        [AllowEmptyString()]
        [string]$Content
    )

    $normalized = $Content -replace "`r`n", "`n" -replace "`r", "`n"
    if ($normalized.Length -eq 0) {
        return
    }

    # -split treats its second argument as a limit. Do not pass -1: that keeps
    # the text in one piece instead of breaking it into lines.
    $parts = @($normalized -split "`n")
    if ($normalized.EndsWith("`n") -and $parts.Count -gt 0 -and [string]::IsNullOrEmpty([string]$parts[$parts.Count - 1])) {
        if ($parts.Count -eq 1) {
            return
        }
        $parts = @($parts[0..($parts.Count - 2)])
    }

    foreach ($part in $parts) {
        Write-Output $part
    }
}

function Test-IniAssignmentLine {
    param(
        [AllowEmptyString()]
        [string]$Line
    )

    if ($Line -match '^\s*;') {
        return $false
    }
    if ($Line -match '^\s*$') {
        return $false
    }
    return $Line -match '^\s*[^=]+\s*='
}

function Get-IniAssignment {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Line
    )

    if ($Line -match '^(\s*)([^=]+?)(\s*=\s*)(.*)$') {
        return [pscustomobject]@{
            Indent    = $Matches[1]
            Key       = $Matches[2].Trim()
            KeyToken  = $Matches[2].TrimEnd()
            Separator = $Matches[3]
            Value     = $Matches[4]
        }
    }

    return $null
}

function Get-IniValue {
    param(
        [AllowEmptyString()]
        [string]$Content,

        [Parameter(Mandatory = $true)]
        [string]$Section,

        [Parameter(Mandatory = $true)]
        [string]$Key
    )

    $currentSection = $null
    $found = $false
    $value = $null
    foreach ($line in @(Split-IniLine -Content $Content)) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') {
            $currentSection = $Matches[1].Trim()
            continue
        }
        if ($currentSection -ne $Section) {
            continue
        }
        if (-not (Test-IniAssignmentLine -Line $line)) {
            continue
        }
        $assignment = Get-IniAssignment -Line $line
        if ($null -ne $assignment -and $assignment.Key -eq $Key) {
            $value = $assignment.Value
            $found = $true
        }
    }

    if (-not $found) {
        return $null
    }
    return $value
}

function Get-MinimumIniInteger {
    param(
        [AllowEmptyString()]
        [string]$Current,

        [Parameter(Mandatory = $true)]
        [int]$Minimum
    )

    $text = ([string]$Current).Trim()
    if ($text -match '^-?\d+$') {
        $number = [int]$text
        if ($number -ge $Minimum) {
            return $text
        }
    }
    return [string]$Minimum
}

function Update-IniSectionBody {
    param(
        [AllowEmptyCollection()]
        [string[]]$Lines,

        $Exact,
        $Minimums
    )

    $output = New-Object System.Collections.Generic.List[string]
    $seenExact = @{}
    $seenMinimum = @{}

    foreach ($line in @($Lines)) {
        if (-not (Test-IniAssignmentLine -Line $line)) {
            $output.Add($line)
            continue
        }

        $assignment = Get-IniAssignment -Line $line
        if ($null -eq $assignment) {
            $output.Add($line)
            continue
        }

        $applied = $false
        if ($null -ne $Exact) {
            foreach ($name in @($Exact.Keys)) {
                if ($name -eq $assignment.Key) {
                    $output.Add($assignment.Indent + $assignment.KeyToken + $assignment.Separator + [string]$Exact[$name])
                    $seenExact[$name.ToLowerInvariant()] = $true
                    $applied = $true
                    break
                }
            }
        }

        if (-not $applied -and $null -ne $Minimums) {
            foreach ($name in @($Minimums.Keys)) {
                if ($name -eq $assignment.Key) {
                    $newValue = Get-MinimumIniInteger -Current $assignment.Value -Minimum ([int]$Minimums[$name])
                    $output.Add($assignment.Indent + $assignment.KeyToken + $assignment.Separator + $newValue)
                    $seenMinimum[$name.ToLowerInvariant()] = $true
                    $applied = $true
                    break
                }
            }
        }

        if (-not $applied) {
            $output.Add($line)
        }
    }

    $additions = New-Object System.Collections.Generic.List[string]
    if ($null -ne $Exact) {
        foreach ($name in @($Exact.Keys)) {
            if (-not $seenExact.ContainsKey($name.ToLowerInvariant())) {
                $additions.Add("$name=$([string]$Exact[$name])")
            }
        }
    }
    if ($null -ne $Minimums) {
        foreach ($name in @($Minimums.Keys)) {
            $alreadyExact = $false
            if ($null -ne $Exact) {
                foreach ($exactName in @($Exact.Keys)) {
                    if ($exactName -eq $name) {
                        $alreadyExact = $true
                        break
                    }
                }
            }
            if (-not $alreadyExact -and -not $seenMinimum.ContainsKey($name.ToLowerInvariant())) {
                $additions.Add("$name=$([string]$Minimums[$name])")
            }
        }
    }

    if ($additions.Count -eq 0) {
        return @($output)
    }

    $end = $output.Count
    while ($end -gt 0 -and [string]::IsNullOrWhiteSpace($output[$end - 1])) {
        $end--
    }

    $merged = New-Object System.Collections.Generic.List[string]
    for ($index = 0; $index -lt $end; $index++) {
        $merged.Add($output[$index])
    }
    foreach ($addition in @($additions)) {
        $merged.Add($addition)
    }
    for ($index = $end; $index -lt $output.Count; $index++) {
        $merged.Add($output[$index])
    }

    return @($merged)
}

function Add-IniSection {
    param(
        $Output,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        $Keys
    )

    if ($Output.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($Output[$Output.Count - 1])) {
        $Output.Add('')
    }
    $Output.Add("[$Name]")
    foreach ($key in @($Keys.Keys)) {
        $Output.Add("$key=$([string]$Keys[$key])")
    }
}

function Update-IniContent {
    param(
        [AllowEmptyString()]
        [string]$Content,

        $Updates,

        $Minimums
    )

    $newline = Get-IniNewLine -Content $Content
    $lines = @(Split-IniLine -Content $Content)
    $preamble = New-Object System.Collections.Generic.List[string]
    $blocks = New-Object System.Collections.ArrayList
    $current = $null

    foreach ($line in $lines) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') {
            $current = [pscustomobject]@{
                Name   = $Matches[1].Trim()
                Header = $line
                Body   = New-Object System.Collections.Generic.List[string]
            }
            [void]$blocks.Add($current)
            continue
        }

        if ($null -eq $current) {
            $preamble.Add($line)
        }
        else {
            $current.Body.Add($line)
        }
    }

    foreach ($block in @($blocks)) {
        $exact = $null
        $minimum = $null
        if ($null -ne $Updates) {
            $exact = Get-OrderedChild -Map $Updates -Name $block.Name
        }
        if ($null -ne $Minimums) {
            $minimum = Get-OrderedChild -Map $Minimums -Name $block.Name
        }
        if ($null -eq $exact -and $null -eq $minimum) {
            continue
        }
        $updatedBody = @(Update-IniSectionBody -Lines @($block.Body) -Exact $exact -Minimums $minimum)
        $block.Body = New-Object System.Collections.Generic.List[string]
        foreach ($bodyLine in $updatedBody) {
            $block.Body.Add($bodyLine)
        }
    }

    $output = New-Object System.Collections.Generic.List[string]
    foreach ($line in @($preamble)) {
        $output.Add($line)
    }
    foreach ($block in @($blocks)) {
        $output.Add($block.Header)
        foreach ($bodyLine in @($block.Body)) {
            $output.Add($bodyLine)
        }
    }

    if ($null -ne $Updates) {
        foreach ($name in @($Updates.Keys)) {
            if (-not (Test-IniSectionPresent -Blocks $blocks -Name $name)) {
                Add-IniSection -Output $output -Name $name -Keys $Updates[$name]
            }
        }
    }
    if ($null -ne $Minimums) {
        foreach ($name in @($Minimums.Keys)) {
            if (-not (Test-IniSectionPresent -Blocks $blocks -Name $name)) {
                Add-IniSection -Output $output -Name $name -Keys $Minimums[$name]
            }
        }
    }

    $joined = ($output -join $newline)
    if (-not $joined.EndsWith($newline)) {
        $joined += $newline
    }
    return $joined
}

function Get-OrderedChild {
    param(
        $Map,
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if ($null -eq $Map) {
        return $null
    }
    foreach ($key in @($Map.Keys)) {
        if ([string]$key -eq $Name) {
            return $Map[$key]
        }
    }
    return $null
}

function Test-IniSectionPresent {
    param(
        $Blocks,
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    foreach ($block in @($Blocks)) {
        if ($block.Name -eq $Name) {
            return $true
        }
    }
    return $false
}

function Get-KentieFirstRunThreshold {
    # Deus Exe v8.1 compares [FirstRun] FirstRun with 1100 (0x44C).
    # A lower value makes the launcher rewrite GameRenderDevice back to D3D7.
    return 1100
}

function Get-DeusExIniChangeSet {
    param(
        [Parameter(Mandatory = $true)]
        [int]$Width,

        [Parameter(Mandatory = $true)]
        [int]$Height,

        [Parameter(Mandatory = $true)]
        [int]$FpsLimit
    )

    $windowsClient = [ordered]@{
        FullscreenViewportX        = [string]$Width
        FullscreenViewportY        = [string]$Height
        FullscreenColorBits        = '32'
        StartupFullscreen          = 'True'
        BorderlessFullscreenWindow = 'True'
    }

    $openGlClient = [ordered]@{
        FullscreenViewportX        = [string]$Width
        FullscreenViewportY        = [string]$Height
        FullscreenColorBits        = '32'
        StartupFullscreen          = 'True'
        BorderlessFullscreenWindow = 'True'
        UseDirectDraw              = 'False'
    }

    $updates = [ordered]@{
        'Engine.Engine'                  = [ordered]@{
            GameRenderDevice     = 'OpenGLDrv.OpenGLRenderDevice'
            WindowedRenderDevice = 'OpenGLDrv.OpenGLRenderDevice'
            Render               = 'OpenGLDrv.OpenGLRender'
            ViewportManager      = 'OpenGLDrv.OpenGLWindowsClient'
        }
        'WinDrv.WindowsClient'           = $windowsClient
        'OpenGLDrv.OpenGLWindowsClient'  = $openGlClient
        # The v8.1 executable reads this section. The readme's "[Deus Exe]"
        # heading is the product name; the compiled section has no space.
        'DeusExe'                        = [ordered]@{
            FPSLimit                   = [string]$FpsLimit
            UseAutoFOV                 = 'True'
            BorderlessFullscreenWindow = 'True'
        }
    }

    $minimums = [ordered]@{
        'FirstRun' = [ordered]@{
            FirstRun = (Get-KentieFirstRunThreshold)
        }
    }

    return [pscustomobject]@{
        Updates  = $updates
        Minimums = $minimums
    }
}

function Get-IniEditDescription {
    param(
        [AllowEmptyString()]
        [string]$Content,

        $Updates,
        $Minimums
    )

    $lines = New-Object System.Collections.Generic.List[string]
    if ($null -ne $Updates) {
        foreach ($section in @($Updates.Keys)) {
            foreach ($key in @($Updates[$section].Keys)) {
                $desired = [string]$Updates[$section][$key]
                $current = Get-IniValue -Content $Content -Section $section -Key $key
                if ($null -eq $current) {
                    $lines.Add("[$section] $key=$desired")
                }
                elseif ($current -ceq $desired) {
                    $lines.Add("[$section] $key=$desired")
                }
                else {
                    $lines.Add("[$section] $key=$desired (was $current)")
                }
            }
        }
    }

    if ($null -ne $Minimums) {
        foreach ($section in @($Minimums.Keys)) {
            foreach ($key in @($Minimums[$section].Keys)) {
                $minimum = [int]$Minimums[$section][$key]
                $current = Get-IniValue -Content $Content -Section $section -Key $key
                $display = Get-MinimumIniInteger -Current $current -Minimum $minimum
                if ($null -eq $current) {
                    $lines.Add("[$section] $key=$display")
                }
                elseif ($current.Trim() -eq $display) {
                    $lines.Add("[$section] $key=$display")
                }
                else {
                    $lines.Add("[$section] $key=$display (was $($current.Trim()))")
                }
            }
        }
    }

    return @($lines)
}

function Update-DeusExIniFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        $Updates,
        $Minimums
    )

    $read = Read-TextFile -Path $Path
    $updated = Update-IniContent -Content $read.Text -Updates $Updates -Minimums $Minimums
    Write-TextFile -Path $Path -Text $updated -EncodingName $read.Encoding
}
