function Get-DeusExDownload {
    return [pscustomobject]@{
        Kentie = [pscustomobject]@{
            Name     = 'Kentie Deus Exe v8.1'
            Url      = 'https://kentie.net/article/dxguide/files/DeusExe-v8.1.zip'
            Size     = [long]122198
            Sha256   = '490761E8F3B59AB04826C72055432A9337326AE9AC7EAD3BDA4325A527A450E1'
            FileName = 'DeusExe-v8.1.zip'
        }
        OpenGl = [pscustomobject]@{
            Name     = 'Hanfling OpenGLDrv for Deus Ex 1112fm (2026-10-29)'
            Url      = 'https://coding.hanfling.de/opengldrv/release/OpenGLDrv-DeusEx-1112fm-20261029.zip'
            Size     = [long]1892665
            Sha256   = 'D591D67B9D6E732459D179738F0EBF46BDFAB101782728D5A758E4D07E714A3A'
            FileName = 'OpenGLDrv-DeusEx-1112fm-20261029.zip'
        }
    }
}

function Enable-Tls12 {
    try {
        $tls12 = [Net.SecurityProtocolType]::Tls12
        $current = [Net.ServicePointManager]::SecurityProtocol
        if (($current -band $tls12) -ne $tls12) {
            [Net.ServicePointManager]::SecurityProtocol = $current -bor $tls12
        }
    }
    catch {
        Write-Verbose 'TLS 1.2 could not be enabled explicitly.'
    }
}

function Test-PinnedFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [long]$ExpectedSize,

        [Parameter(Mandatory = $true)]
        [string]$ExpectedSha256
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    $item = Get-Item -LiteralPath $Path
    if ($item.Length -ne $ExpectedSize) {
        return $false
    }

    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash
    return $hash.Equals($ExpectedSha256, [System.StringComparison]::OrdinalIgnoreCase)
}

function Resolve-PinnedFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [long]$ExpectedSize,

        [Parameter(Mandatory = $true)]
        [string]$ExpectedSha256
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Downloaded file is missing: $Path"
    }

    $item = Get-Item -LiteralPath $Path
    $actualHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash
    $sizeOk = $item.Length -eq $ExpectedSize
    $hashOk = $actualHash.Equals($ExpectedSha256, [System.StringComparison]::OrdinalIgnoreCase)
    if ($sizeOk -and $hashOk) {
        return $Path
    }

    Remove-Item -LiteralPath $Path -Force
    if (-not $sizeOk) {
        throw "Size mismatch for $Path. Expected $ExpectedSize bytes but got $($item.Length). The file was deleted and nothing was installed."
    }

    throw "SHA256 mismatch for $Path. Expected $ExpectedSha256 but got $actualHash. The file was deleted and nothing was installed."
}

function Save-OfficialDownload {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url,

        [Parameter(Mandatory = $true)]
        [string]$Destination,

        [Parameter(Mandatory = $true)]
        [long]$ExpectedSize,

        [Parameter(Mandatory = $true)]
        [string]$ExpectedSha256
    )

    Enable-Tls12
    $allowedHost = ([Uri]$Url).IdnHost
    $partial = $Destination + '.partial'
    $parent = Split-Path -Path $Destination -Parent
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    if (Test-Path -LiteralPath $partial) {
        Remove-Item -LiteralPath $partial -Force
    }

    $current = $Url
    $redirects = 0
    $completed = $false
    try {
    while (-not $completed) {
        $request = [System.Net.HttpWebRequest]::Create($current)
        $request.AllowAutoRedirect = $false
        $request.UserAgent = 'deusex-fix'
        $request.Timeout = 180000
        $request.ReadWriteTimeout = 180000
        $request.AutomaticDecompression = [System.Net.DecompressionMethods]::None

        try {
            $response = $request.GetResponse()
        }
        catch {
            throw "Download failed for $Url. $($_.Exception.Message)"
        }

        try {
            $status = [int]$response.StatusCode
            if ($status -ge 300 -and $status -lt 400) {
                $location = $response.Headers['Location']
                if ([string]::IsNullOrWhiteSpace([string]$location)) {
                    throw "Redirect from $current had no Location header."
                }
                $next = (New-Object System.Uri -ArgumentList ([Uri]$current), $location).AbsoluteUri
                $nextHost = ([Uri]$next).IdnHost
                if ($nextHost -ne $allowedHost) {
                    throw "Refusing redirect from $allowedHost to $nextHost. deusex-fix only downloads from the official host."
                }
                $redirects++
                if ($redirects -gt 3) {
                    throw "Too many redirects downloading $Url."
                }
                $current = $next
                continue
            }

            if ($status -ne 200) {
                throw "Download of $Url failed with HTTP $status."
            }

            $stream = $response.GetResponseStream()
            $file = [System.IO.File]::Open($partial, [System.IO.FileMode]::Create)
            try {
                $buffer = New-Object byte[] 81920
                $total = [long]0
                while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $total += $read
                    if ($total -gt $ExpectedSize) {
                        throw "Download of $Url exceeded the pinned size of $ExpectedSize bytes. Aborting."
                    }
                    $file.Write($buffer, 0, $read)
                }
                if ($total -ne $ExpectedSize) {
                    throw "Download of $Url was $total bytes. Expected $ExpectedSize. Aborting."
                }
            }
            finally {
                $file.Dispose()
                $stream.Dispose()
            }
            $completed = $true
        }
        finally {
            $response.Dispose()
        }
    }
    }
    catch {
        if (Test-Path -LiteralPath $partial) {
            Remove-Item -LiteralPath $partial -Force
        }
        throw
    }

    Resolve-PinnedFile -Path $partial -ExpectedSize $ExpectedSize -ExpectedSha256 $ExpectedSha256 | Out-Null

    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Force
    }
    Move-Item -LiteralPath $partial -Destination $Destination
    return $Destination
}

function Get-OfficialDownload {
    param(
        [Parameter(Mandatory = $true)]
        $Pin,

        [Parameter(Mandatory = $true)]
        [string]$CacheDirectory
    )

    if (-not (Test-Path -LiteralPath $CacheDirectory)) {
        New-Item -ItemType Directory -Path $CacheDirectory -Force | Out-Null
    }

    $destination = Join-Path -Path $CacheDirectory -ChildPath $Pin.FileName
    if (Test-PinnedFile -Path $destination -ExpectedSize $Pin.Size -ExpectedSha256 $Pin.Sha256) {
        return $destination
    }

    Save-OfficialDownload -Url $Pin.Url -Destination $destination -ExpectedSize $Pin.Size -ExpectedSha256 $Pin.Sha256 | Out-Null
    return $destination
}
