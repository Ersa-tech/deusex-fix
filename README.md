# deusex-fix

A small MIT-licensed Windows tool that stops the original Deus Ex Game of the Year Edition (2000) from flashing or looping on its first launch under Windows 10 and 11.

It targets the Steam release: app id 6910, patch 1.112fm. The tool does not include Kentie's launcher or Hanfling's renderer. It downloads those two archives from their authors at runtime and checks the size and SHA256 before it installs anything.

## The cause

The stock game uses the D3D7 renderer in exclusive fullscreen. On current Windows that mode switch does not finish. `DeusEx.log` loops through lines like these:

- `Best-match display mode 640x480`
- `WM_DisplayChange`
- `EndFullscreen` / `AttemptFullscreen`
- `TestCooperativeLevel failed`

The device never becomes ready, so the game keeps trying the same 640x480 exclusive mode.

The fix that this tool automates leaves that path:

1. [Kentie's Deus Exe v8.1](https://kentie.net/article/dxguide/) replaces `DeusEx.exe`, so Steam's Play button starts the launcher. The stock binary is kept as `DeusEx.exe.orig`. The v8.1 zip actually contains `deusex.exe` and `DeusExe.u`; both are installed.
2. [Hanfling's OpenGLDrv build for 1112fm (2026-10-29)](https://coding.hanfling.de/opengldrv/) replaces `OpenGLDrv.dll`, `OpenGLDrv.int`, and adds `OpenGLDrv.txt`.
3. `DeusEx.ini` in both `System\` and `Documents\Deus Ex\System\` is pointed at `OpenGLDrv`, at the primary display's resolution, 32-bit color, startup fullscreen, and borderless fullscreen. `UseDirectDraw` is set false only on the OpenGL client. Kentie's FPS limit is the refresh rate rounded to the nearest integer, with automatic FOV.
4. The per-user compatibility flag `DISABLEDXMAXIMIZEDWINDOWEDMODE` is added for `DeusEx.exe`. Existing flags on that value are kept. This flag is stored under `HKCU` and does not need an administrator account.

Kentie's changelog calls the settings heading `[Deus Exe]`. The v8.1 executable reads the section `[DeusExe]` (no space). This tool writes `[DeusExe]`, which is the section the launcher loads. It also sets `[FirstRun] FirstRun` to at least `1100` when the value is missing or lower. Deus Exe v8.1 treats a lower value as a first launch and rewrites `GameRenderDevice` back to `D3DDrv.D3DRenderDevice`, which brings the exclusive-fullscreen loop back.

## Requirements

- Windows 10 or 11
- Windows PowerShell 5.1, which is already installed. The script is also valid in PowerShell 7.
- Internet access the first time, so the two official archives can be downloaded
- The 32-bit Visual C++ 2015 runtime (also included in the current [Visual C++ redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist)), because Deus Exe 8.1 was built with Visual Studio 2015. Install the x86 package. The x64 package does not provide the 32-bit DLL the game loads.
- Hanfling's renderer needs Windows 10 or later and a GeForce 700-series / Radeon RX 400-series GPU or newer.

No administrator account is required unless the game is installed under Program Files and Windows blocks the write. In that case the tool stops and tells you to right-click `fix.cmd` and choose **Run as administrator**. The compatibility flag is per-user either way.

## Usage

Double-click `fix.cmd`, or from `cmd`:

```bat
fix.cmd
fix.cmd -GamePath "D:\SteamLibrary\steamapps\common\Deus Ex"
fix.cmd -WhatIf
fix.cmd -Width 1920 -Height 1080 -RefreshRate 144
```

From PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\deusex-fix.ps1
```

`fix.cmd` sets `-ExecutionPolicy Bypass` for that process only. It does not change the system execution policy.

If `-GamePath` is omitted, the tool reads Steam's install location from the registry, then `steamapps\libraryfolders.vdf` and `appmanifest_6910.acf`. Pass `-GamePath` when Steam is not installed, when more than one copy is found, or when you want a specific folder. The path can be the game folder or its `System` folder.

`-Width`, `-Height`, and `-RefreshRate` override the primary display. Pass all three, or none. `FPSLimit` is the refresh rate rounded to the nearest integer (59.94 becomes 60).

`-WhatIf` prints the plan and does not download, write, or change the registry. Close `DeusEx.exe` before a real run or a dry run. If the game is running, the tool stops.

The same command is safe to run again. `DeusEx.exe.orig` is created only once, so a later run cannot replace the stock binary with the already patched one. Ini keys are updated in place. The compatibility flag is added only if it is missing. An existing `Documents\Deus Ex\System\User.ini` is left alone so key bindings are not reset. `User.ini` is copied from `System` only when the Documents copy does not exist yet.

Downloaded zips are cached in `%LOCALAPPDATA%\deusex-fix\cache` after the size and SHA256 match. A mismatch deletes the file and installs nothing.

## What it changes

In `System\`:

- `DeusEx.exe` becomes Kentie's launcher. The previous file is `DeusEx.exe.orig`.
- `DeusExe.u` is added.
- `OpenGLDrv.dll`, `OpenGLDrv.int`, and `OpenGLDrv.txt` are replaced or added.

In `System\DeusEx.ini` and `Documents\Deus Ex\System\DeusEx.ini`:

```ini
[Engine.Engine]
GameRenderDevice=OpenGLDrv.OpenGLRenderDevice
WindowedRenderDevice=OpenGLDrv.OpenGLRenderDevice
Render=OpenGLDrv.OpenGLRender
ViewportManager=OpenGLDrv.OpenGLWindowsClient

[WinDrv.WindowsClient]
FullscreenViewportX=<desktop width>
FullscreenViewportY=<desktop height>
FullscreenColorBits=32
StartupFullscreen=True
BorderlessFullscreenWindow=True

[OpenGLDrv.OpenGLWindowsClient]
FullscreenViewportX=<desktop width>
FullscreenViewportY=<desktop height>
FullscreenColorBits=32
StartupFullscreen=True
BorderlessFullscreenWindow=True
UseDirectDraw=False

[DeusExe]
FPSLimit=<refresh rate, rounded>
UseAutoFOV=True
BorderlessFullscreenWindow=True
```

`UseDirectDraw` under `[WinDrv.WindowsClient]` is not changed.

The compatibility value is `HKCU\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers`. The value name is the full path of `DeusEx.exe`. `DISABLEDXMAXIMIZEDWINDOWEDMODE` is appended to whatever flags are already there.

## Undo

Every run writes a timestamped snapshot of the files it is about to change:

`%LOCALAPPDATA%\deusex-fix\backups\<yyyyMMdd-HHmmss>\`

That folder contains `manifest.clixml`, copies of the files, `BACKUP.txt`, `Restore-DeusExFix.ps1`, and `undo.cmd`.

- `undo.cmd` next to `fix.cmd` restores the oldest snapshot, which is the copy from before the first fix.
- `undo.cmd -Latest` restores only the newest snapshot.
- `undo.cmd` inside a backup folder restores that snapshot.
- `-WhatIf` works with `-Undo` as well.

Re-running the fix creates a new snapshot of the already patched files. Restoring the newest snapshot after a second run returns to the patched game. Restoring the oldest snapshot returns to the files from before the first run.

## Steam verify integrity

Steam's **Verify integrity of game files** puts the stock `DeusEx.exe`, `OpenGLDrv.dll`, and sometimes the `System` ini files back. The Documents ini and the compatibility flag survive, but the game will loop again until you run `deusex-fix` once more. That second run is safe: `DeusEx.exe.orig` is left as the original stock binary.

## Development

The script is PowerShell 5.1. Tests use fixture files and do not need a copy of the game.

```powershell
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
Install-Module Pester -Scope CurrentUser -Force -SkipPublisherCheck -MinimumVersion 5.5.0
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
Invoke-Pester -Path tests -Output Detailed
```

GitHub Actions runs the same checks on `windows-latest`.

## Credits

This repository is MIT licensed. See [LICENSE](LICENSE). That license covers only the script in this repo. It does not cover the two programs the script downloads, and those programs are not committed here.

- [Deus Exe v8.1](https://kentie.net/article/dxguide/) by Kentie. Official download: <https://kentie.net/article/dxguide/files/DeusExe-v8.1.zip>. The v8.1 executable's version resource is Copyright (C) 2016 Kentie. The [source repository](https://github.com/mkentie/DeusExe) does not publish a license file, so Deus Exe is not open-source and is not relicensed by the MIT license above.
- [OpenGLDrv](https://coding.hanfling.de/opengldrv/) for Deus Ex 1112fm, build 2026-10-29, by Sebastian Kaufel (Hanfling). Official download: <https://coding.hanfling.de/opengldrv/release/OpenGLDrv-DeusEx-1112fm-20261029.zip>. The release notes say "2022-2026 by Sebastian Kaufel" and do not grant an open-source license. The renderer stays under his copyright.
- Background on the game's configuration and Windows issues: [Deus Ex on PCGamingWiki](https://www.pcgamingwiki.com/wiki/Deus_Ex).
