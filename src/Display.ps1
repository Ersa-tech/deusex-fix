function ConvertTo-FpsLimit {
    param(
        [Parameter(Mandatory = $true)]
        [double]$RefreshRate
    )

    if ($RefreshRate -lt 2) {
        throw "Refresh rate $RefreshRate cannot be used as an FPS limit. Pass -Width, -Height, and -RefreshRate."
    }

    return [int][Math]::Round($RefreshRate, 0, [MidpointRounding]::AwayFromZero)
}

function Get-User32DisplayMode {
    if (-not ('DeusExFix.NativeDisplay' -as [type])) {
        $source = @'
using System;
using System.Runtime.InteropServices;

namespace DeusExFix {
    public static class NativeDisplay {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        public struct DEVMODE {
            private const int CCHDEVICENAME = 32;
            private const int CCHFORMNAME = 32;

            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHDEVICENAME)]
            public string dmDeviceName;
            public short dmSpecVersion;
            public short dmDriverVersion;
            public short dmSize;
            public short dmDriverExtra;
            public int dmFields;
            public int dmPositionX;
            public int dmPositionY;
            public int dmDisplayOrientation;
            public int dmDisplayFixedOutput;
            public short dmColor;
            public short dmDuplex;
            public short dmYResolution;
            public short dmTTOption;
            public short dmCollate;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCHFORMNAME)]
            public string dmFormName;
            public short dmLogPixels;
            public int dmBitsPerPel;
            public int dmPelsWidth;
            public int dmPelsHeight;
            public int dmDisplayFlags;
            public int dmDisplayFrequency;
        }

        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        private static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

        public static bool TryGetCurrentMode(out int width, out int height, out int refresh) {
            width = 0;
            height = 0;
            refresh = 0;
            DEVMODE mode = new DEVMODE();
            mode.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
            if (!EnumDisplaySettings(null, -1, ref mode)) {
                return false;
            }
            width = mode.dmPelsWidth;
            height = mode.dmPelsHeight;
            refresh = mode.dmDisplayFrequency;
            return width > 0 && height > 0;
        }
    }
}
'@
        Add-Type -TypeDefinition $source -ErrorAction Stop
    }

    $width = 0
    $height = 0
    $refresh = 0
    $ok = [DeusExFix.NativeDisplay]::TryGetCurrentMode([ref]$width, [ref]$height, [ref]$refresh)
    if (-not $ok) {
        return $null
    }

    return [pscustomobject]@{
        Width       = [int]$width
        Height      = [int]$height
        RefreshRate = [int]$refresh
        Source      = 'primary display'
    }
}

function Get-CimRefreshRate {
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) {
        return 0
    }
    try {
        $controllers = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
        foreach ($controller in $controllers) {
            if ($null -ne $controller.CurrentRefreshRate -and [int]$controller.CurrentRefreshRate -ge 2) {
                return [int]$controller.CurrentRefreshRate
            }
        }
    }
    catch {
        return 0
    }
    return 0
}

function Get-FrameworkDisplayMode {
    Add-Type -AssemblyName System.Windows.Forms
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $refresh = Get-CimRefreshRate
    return [pscustomobject]@{
        Width       = [int]$bounds.Width
        Height      = [int]$bounds.Height
        RefreshRate = [int]$refresh
        Source      = 'primary display'
    }
}

function Get-NativeDisplayMode {
    $mode = $null
    try {
        $mode = Get-User32DisplayMode
    }
    catch {
        $mode = $null
    }

    if ($null -eq $mode -or $mode.RefreshRate -lt 2 -or $mode.Width -lt 640 -or $mode.Height -lt 480) {
        try {
            $fallback = Get-FrameworkDisplayMode
            if ($null -eq $mode) {
                $mode = $fallback
            }
            elseif ($mode.RefreshRate -lt 2 -and $fallback.RefreshRate -ge 2) {
                $mode.RefreshRate = $fallback.RefreshRate
            }
        }
        catch {
            if ($null -eq $mode) {
                throw 'Could not detect the primary display. Re-run with -Width, -Height, and -RefreshRate.'
            }
        }
    }

    if ($null -eq $mode -or $mode.Width -lt 640 -or $mode.Height -lt 480 -or $mode.RefreshRate -lt 2) {
        throw 'Could not detect a usable primary display mode. Re-run with -Width, -Height, and -RefreshRate.'
    }

    $mode.RefreshRate = ConvertTo-FpsLimit -RefreshRate $mode.RefreshRate
    return $mode
}

function Resolve-RequestedDisplayMode {
    param(
        [int]$Width,
        [int]$Height,
        [int]$RefreshRate,

        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$BoundParameters
    )

    $names = @('Width', 'Height', 'RefreshRate')
    $asked = @($names | Where-Object { $BoundParameters.ContainsKey($_) })
    if ($asked.Count -eq 0) {
        return Get-NativeDisplayMode
    }
    if ($asked.Count -ne 3) {
        throw 'Pass -Width, -Height, and -RefreshRate together, or omit all three to use the primary display.'
    }
    if ($Width -lt 640 -or $Height -lt 480) {
        throw "Resolution ${Width}x${Height} is below 640x480. Pass the desktop resolution with -Width and -Height."
    }
    if ($RefreshRate -lt 2) {
        throw "Refresh rate $RefreshRate is not usable. Pass the display's current refresh rate."
    }

    return [pscustomobject]@{
        Width       = $Width
        Height      = $Height
        RefreshRate = (ConvertTo-FpsLimit -RefreshRate $RefreshRate)
        Source      = 'parameters'
    }
}
