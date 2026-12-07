# mpv-AnimeJaNai-setup

A two-key Windows setup for 1080p and SD anime on a 4K 120 Hz display: AnimeJaNai upscaling on or off, with 5:5 cadence for 23.976 fps and no motion interpolation. The player is `mpv.net` with the native `vf_animejanai` filter and `uosc` controls.

## Why use this over stock `mpv-AnimeJaNai`?

| Area | What this overlay changes |
| :--- | :--- |
| Player UI | `uosc` replaces the stock OSC; right-click for tracks, chapters and controls. |
| Picture | Clears static-noise shaders while retaining subtle debanding. |
| Subtitles | Renders `libass` at native 4K instead of blending at video resolution. |
| Controls | One key enables the selected AI slot; another returns to clean `gpu-next`. |
| GPU setup | Selects a built-in HD V3.1 tier at install or sync time. |
| Audio | Shared WASAPI, `soxr` resampling, normalized stereo downmix and a 100% gain cap for DACs and IEMs. |
| Installation | Keeps the player and runtime portable, preferably off `C:`; Windows integration is removable. |

For a 5.1/7.1 AVR, set `audio-channels=auto-safe` in `portable_config\mpv.conf` after syncing.

## Install on Windows 10/11

Run in PowerShell (no `git` required):

```powershell
irm https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/install.ps1 | iex
```

The installer downloads the latest official mpv-AnimeJaNai and uosc releases, applies `config/`, configures portable TensorRT packs, creates Desktop and Start Menu shortcuts, and registers a per-user Windows Default App. The target is `D:\Program Files\mpv-AnimeJaNai` if `D:` is a ready fixed drive, otherwise `%LOCALAPPDATA%\mpv-AnimeJaNai`.

**Hardware:** `-Tier Auto` selects HD V3.1 Quality (1001) for high-end RTX, Balanced (1002) for mid-range RTX, and Performance (1003) otherwise. AMD/Intel use DirectML rather than TensorRT; upstream chooses the matching decoder. Override the tier without changing the backend:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/install.ps1))) -Tier Balanced
```

From a local clone, use the same flags (repeat a custom `-InstallDir` for sync and uninstall):

```powershell
git clone https://github.com/TTomGuo/mpv-AnimeJaNai-setup.git
cd mpv-AnimeJaNai-setup
powershell -ExecutionPolicy Bypass -File .\install.ps1 -InstallDir 'E:\Apps\mpv-AnimeJaNai'
.\install.ps1 -InstallDir 'E:\Apps\mpv-AnimeJaNai' -ConfigOnly -Tier Performance
.\install.ps1 -InstallDir 'E:\Apps\mpv-AnimeJaNai' -Uninstall -WhatIf
```

For a portable-only install, pass `-SkipShortcuts -SkipFileAssoc`; `-SkipRuntime` skips runtime pack installation. `-WhatIf` previews changes. `-Uninstall` removes registration and shortcuts but keeps files; add `-RemoveFiles` **only to delete the entire installation directory**.

**Set the Windows 11 default:** press **Win + R**, run `ms-settings:defaultapps?registeredAppUser=mpv-AnimeJaNai`, then click **Set default** (or choose individual extensions). Registration uses `HKCU`, without elevation or a `UserChoice`/UCPD bypass.

## Hotkeys & menus

| Key | Action |
| :--- | :--- |
| `Ctrl+1` (default) | Upscaling on — selected HD V3.1 tier, same slot as startup |
| `Ctrl+0` | Upscaling off — clean `gpu-next` (`ewa_lanczossharp`, `spline36`, `hermite`) |
| `Shift+I` | Toggle mpv OSD statistics |
| `Ctrl+J` | Toggle AnimeJaNai model / frame-reuse stats |
| `Ctrl+E` | Launch AnimeJaNai Manager |
| `b` | Toggle debanding |
| Right-click | Open uosc: On / Off, Stats & Tools, tracks, playlist, chapters |
| Shift+right-click | Open native mpv.net context menu |
| `Tab` | Toggle uosc overlay |

## Reference performance: RTX 3080 Ti, 1080p → 4K

1080p 10-bit HEVC at 23.976 fps with ASS subtitles; fullscreen 4K 120 Hz, `vo=gpu-next`, Vulkan and `hwdec=nvdec`.

| Mode | Untimed max FPS | Avg frame time | Dropped / delayed | Avg GPU load / power | Peak VRAM delta |
| :--- | ---: | ---: | :---: | :---: | ---: |
| On (slot 1001, native CUDA) | 68.4 (87.4 pipeline) | 14.6 ms | 0 / 0 | ~28% / ~110 W | ~3.7 GB |
| Off (slot 0, clean gpu-next) | 436.8 | 2.3 ms | 0 / 0 | ~21% / ~87 W | ~1.4 GB |

At 23.976 fps the budget is 41.7 ms. On this GPU slot 1001 had ~2.85× real-time headroom, enough for a 60 fps source.

## Reinstall & maintenance checklist

1. Install the latest GPU driver and select 4K 120 Hz in Windows Display Settings.
2. For a USB DAC, open `mmsys.cpl` → device **Properties → Advanced**: choose 48 or 96 kHz and disable enhancements and spatial sound. With IEMs disconnected, set a safe hardware ceiling for 100% Windows volume. Shared mode with mpv at 95% (max 100%) avoids exclusive-mode volume jumps and leaves headroom below the Windows −0.14 dBFS limiter.
3. Rerun the installer and choose the default app above. If `animejanai\inference\aji-runtime.json` survived a system wipe, the installer skips the runtime download.
4. Play a real 1080p MKV for 30 seconds: confirm the selected tier, `gpu-next`, `nvdec` or `d3d11va`, 4K output, zero drops and frame times under 41.7 ms. Try both upscaling keys and the uosc menu.
5. Update player and models with **Ctrl+U** (`AnimeJaNaiUpdater.exe`); it preserves the user configs and bindings. For repo changes, `git pull` then run `-ConfigOnly` with your install path and tier. For hardware adaptation or upstream packaging changes, follow [the agent playbook](AGENTS.md).

## Upstream Credits & Licenses

This unofficial overlay is not affiliated with or endorsed by upstream. [MIT](LICENSE) covers only this repo's scripts and configs. No binaries or models are bundled; downloaded releases retain their own licenses:

- [mpv](https://mpv.io/) — `GPL-2.0+` / `LGPL-2.1+`, core player.
- [mpv.net](https://github.com/stax76/mpv.net) — `GPL-2.0`, Windows frontend.
- [mpv-AnimeJaNai](https://github.com/the-database/mpv-AnimeJaNai) — `CC BY-NC-SA 4.0` (NonCommercial), upscaling distribution, `vf_animejanai` and V3.1 models.
- [uosc](https://github.com/tomasklaen/uosc) — `LGPL-2.1`, player UI.
