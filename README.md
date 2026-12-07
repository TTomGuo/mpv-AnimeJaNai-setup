# mpv-AnimeJaNai-setup

Minimal, reproducible **On / Off** 4K anime playback setup for Windows built on **`mpv-AnimeJaNai`** (`mpv.net` + native `vf_animejanai` filter) and **`uosc`**.

Designed for 1080p and SD anime on 4K 120Hz displays, with 5:5 cadence for 23.976 fps video and no motion interpolation.

## Why use this over stock `mpv-AnimeJaNai`?

| Area | What this overlay changes |
| :--- | :--- |
| Player UI | `uosc` replaces the stock OSC; right-click for tracks, chapters and controls. |
| Picture | Clears static-noise shaders while retaining subtle debanding. |
| Subtitles | Renders `libass` at native 4K instead of blending at video resolution. |
| Controls | `Ctrl+1` enables one AI slot; `Ctrl+0` returns to clean `gpu-next`. |
| GPU setup | `-Tier Auto` selects a built-in HD V3.1 slot at install or sync time. |
| Audio | Shared WASAPI, `soxr` resampling, normalized stereo downmix and a 100% gain cap for DACs and IEMs. |
| Installation | Prefers an off-`C:` portable player and runtime; `-Uninstall` removes Windows integration. |

For 5.1/7.1 AVR speakers, set `audio-channels=auto-safe` in `portable_config\mpv.conf` after syncing.

---

## Quick Start (Windows)

> **Hardware note:** `-Tier Auto` selects Quality (1001) for high-end RTX cards, Balanced (1002) for mid-range RTX, and Performance (1003) otherwise. AMD/Intel use DirectML rather than TensorRT; upstream selects the matching hardware decoder.
>
> **For AI coding agents:** Read [`AGENTS.md`](AGENTS.md) first for hardware inspection, single-upscaler selection, storage hygiene, and mandatory real-MKV verification rules.

### One-Command Install (No `git` Required)

Open PowerShell on Windows 10/11 and run:

```powershell
irm https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/install.ps1 | iex
```

By default, `install.ps1` installs into `D:\Program Files\mpv-AnimeJaNai` (if `D:\` is a ready fixed drive) or `%LOCALAPPDATA%\mpv-AnimeJaNai`, downloads the latest official Windows portable releases of **`the-database/mpv-AnimeJaNai`** and **`tomasklaen/uosc`**, applies the `config/` overlay (video + clean ear-safe audio), configures portable NVIDIA TensorRT runtime storage, creates Desktop & Start Menu shortcuts, and registers `mpv-AnimeJaNai` as an `HKCU` Windows Default App. Afterward, update the player natively via **`Ctrl+U`** (`AnimeJaNaiUpdater.exe`) — your configs are preserved automatically.

To pass parameters without cloning, invoke the downloaded script as a script block:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/install.ps1))) -Tier Balanced
```

Use the same command with `-InstallDir 'E:\Apps\mpv-AnimeJaNai'` to choose a directory. `-Uninstall` removes shortcuts and registration but keeps the player; `-Uninstall -RemoveFiles` also deletes the entire install folder. Pass the same custom `-InstallDir` when uninstalling. Add `-WhatIf` to preview without changes.

### Local Clone & Installer Options

```powershell
git clone https://github.com/TTomGuo/mpv-AnimeJaNai-setup.git
cd mpv-AnimeJaNai-setup

# Re-apply config overlay only (sync an existing install without redownloading)
powershell -ExecutionPolicy Bypass -File .\install.ps1 -ConfigOnly

# Custom install directory
powershell -ExecutionPolicy Bypass -File .\install.ps1 -InstallDir "C:\Apps\mpv-AnimeJaNai"

# Portable install (skip shortcuts and file associations)
powershell -ExecutionPolicy Bypass -File .\install.ps1 -InstallDir "C:\Temp\mpv-test" -SkipShortcuts -SkipFileAssoc
```

### Set as Windows 11 Default Video Player (1-Click)

`install.ps1` registers `mpv-AnimeJaNai` cleanly under `HKCU\Software\Classes` and `HKCU\Software\RegisteredApplications` (no UAC and no `UserChoice`/UCPD bypass). After installation, press **Win + R** and run:

```text
ms-settings:defaultapps?registeredAppUser=mpv-AnimeJaNai
```

Then click **Set default** (or assign `.mkv` / `.mp4` etc. to **mpv-AnimeJaNai**).

---

## Hotkeys & Menus

| Key | Action |
| :--- | :--- |
| `Ctrl+1` *(Default)* | **Upscaling: On** — selected AnimeJaNai HD V3.1 tier (same slot as startup) |
| `Ctrl+0` | **Upscaling: Off** — Clean `gpu-next` reference (`ewa_lanczossharp` + `spline36` + `hermite`) |
| `Shift+I` | Toggle `mpv` OSD statistics |
| `Ctrl+J` | Toggle AnimeJaNai model / frame-reuse stats |
| `Ctrl+E` | Launch AnimeJaNai Manager |
| `b` | Toggle debanding |
| `Right-Click` | Open `uosc` context menu (**Upscaling: On / Off**, Stats & Tools, Tracks, Playlist, Chapters) |
| `Shift+Right-Click` | Open native `mpv.net` context menu |
| `Tab` | Toggle `uosc` UI overlay |

---

## Reference Performance (RTX 3080 Ti, 1080p → 4K)

Measured on a 1080p 10-bit HEVC 23.976 fps anime source with ASS subtitles (`vo=gpu-next`, Vulkan, `hwdec=nvdec`, 4K 120Hz fullscreen):

| Mode | Untimed Max FPS | Avg Frame Time | Real-Time 23.976 fps Drops | Avg GPU Load / Power | Peak VRAM Delta |
| :--- | ---: | ---: | :---: | :---: | ---: |
| **On (`Ctrl+1`, `slot 1001` — Native CUDA)** | **68.4 FPS** *(87.4 FPS pipeline)* | **14.6 ms** | **0 / 0** | ~28% / ~110 W | ~3.7 GB |
| **Off (`Ctrl+0`, `slot 0` — Clean `gpu-next`)** | **436.8 FPS** | **2.3 ms** | **0 / 0** | ~21% / ~87 W | ~1.4 GB |

*Frame budget at 23.976 fps is 41.7 ms — `slot 1001` leaves ~2.85× real-time headroom on an RTX 3080 Ti (fast enough for 60 fps sources as well).*

---

## Post-Reinstall Rebuild & Maintenance Checklist

### After a Fresh Windows Install
1. **System prep:** Install the latest driver for your GPU and confirm Windows Display Settings is at **4K 120Hz**.
2. **Windows Audio prep (optional, for USB DACs & sensitive IEMs):** Open `Win + R` → `mmsys.cpl` → your DAC → **Properties → Advanced** → confirm **48000 Hz** (or **96000 Hz**) and **Audio Enhancements / Spatial Sound = Off**. Set your DAC's hardware volume buttons to a safe maximum ceiling at `100%` Windows volume; `mpv.conf` keeps `audio-exclusive=no` and `volume=95` (`volume-max=100`) to avoid both Windows' `-0.14 dBFS` limiter and sudden Exclusive-Mode volume jumps.
3. **One-command install (no `git` required):**
   ```powershell
   irm https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/install.ps1 | iex
   ```
   *(If `D:\Program Files\mpv-AnimeJaNai\animejanai\inference\aji-runtime.json` survived a `C:` wipe, `install.ps1` automatically skips re-downloading TensorRT packs while refreshing shortcuts and Windows associations.)*
4. **Set Windows 11 Default App:** Press **Win + R** → `ms-settings:defaultapps?registeredAppUser=mpv-AnimeJaNai` → click **Set default**.
5. **30-second smoke test (any 1080p `.mkv`):**
   - Press `Ctrl+J` → confirm the selected **HD V3.1 tier** is active.
   - Press `Shift+I` → confirm `vo=gpu-next`, hardware decoding (`nvdec` or `d3d11va`), 4K output, **0 dropped frames**, and frame time `< 41.7 ms`.
   - Test `Ctrl+0` / `Ctrl+1` (Off / On) and `Right-Click` (`uosc` menu).

### Ongoing Maintenance
1. **Update player & AI models:** Run `AnimeJaNaiUpdater.exe` inside your install folder (or press `Ctrl+U` inside the player). AnimeJaNai updates preserve `portable_config\mpv.conf`, your section below `#@ANIMEJANAI-MANAGED-END` in `portable_config\input.conf`, `aji-runtime.conf`, and `animejanai\animejanai.conf`.
2. **Sync config changes from this repo** (repeat `-Tier` if overriding Auto):
   ```powershell
   git pull
   powershell -ExecutionPolicy Bypass -File .\install.ps1 -ConfigOnly
   ```
3. **If upstream packaging changes later:** Hand this repo to an AI coding agent with [`AGENTS.md`](AGENTS.md) to adapt `install.ps1` and verify against a real 1080p `.mkv`.

---

## Repository Layout

```text
├── AGENTS.md                    # Agent setup playbook (hardware adaptation & verification)
├── config/
│   ├── aji-runtime.conf         # Portable runtime store (animejanai\runtime)
│   ├── input.conf               # Minimal On/Off + utility keybindings & uosc menu
│   ├── mpv.conf                 # 4K 120Hz + libass + subtle deband + On/Off profiles
│   └── script-opts/
│       └── uosc.conf            # Minimal uosc UI settings
├── install.ps1                  # Idempotent Windows installer & config sync script
├── LICENSE                      # MIT License (repo scripts & config only)
└── README.md
```

---

## Upstream Credits & Licenses

This repository is an unofficial personal configuration and automation setup, not affiliated with or endorsed by any upstream project. The [`LICENSE`](LICENSE) (**MIT**) applies only to the scripts and configuration files in this repository. No upstream binaries or AI models are bundled; `install.ps1` downloads official releases directly from upstream under their respective licenses:

- **[mpv](https://mpv.io/)** (`GPL-2.0+` / `LGPL-2.1+`) — Core open-source media player
- **[mpv.net](https://github.com/stax76/mpv.net)** (`GPL-2.0`) — Windows frontend for `mpv`
- **[mpv-AnimeJaNai](https://github.com/the-database/mpv-AnimeJaNai)** (`CC BY-NC-SA 4.0`, NonCommercial) — Real-time AI anime upscaling distribution, `vf_animejanai`, and AnimeJaNai V3.1 models
- **[uosc](https://github.com/tomasklaen/uosc)** (`LGPL-2.1`) — Feature-rich minimalist proximity-based UI for `mpv`
