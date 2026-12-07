# Agent playbook: Windows anime playback

## Updater-safe boundaries

- Maintain an idempotent installer and a portable overlay, not a fork. Never bundle binaries or models; download official mpv-AnimeJaNai and uosc releases. Use `AnimeJaNaiUpdater.exe` for upstream updates.
- In `portable_config\mpv.conf`, put every override below `include="~~/mpv-animejanai.conf"` and `profile = animejanai`. Never edit the regenerated include.
- In `portable_config\input.conf`, preserve the upstream header through `#@ANIMEJANAI-MANAGED-END`; merge user bindings below it.
- Keep runtime storage in `aji-runtime.conf` and `default_slot` in `animejanai\animejanai.conf`; preserve an existing backend when syncing.

## Choose one sustainable tier

Inspect the GPU, VRAM, driver and display before tuning:

```powershell
Get-CimInstance Win32_VideoController | Select-Object Name, AdapterRAM, CurrentHorizontalResolution, CurrentVerticalResolution, CurrentRefreshRate
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader # NVIDIA only
```

- Consult `AnimeJaNaiUpdater.exe --recommend` once after extraction, falling back to `Win32_VideoController`. New configs use TensorRT on supported NVIDIA GPUs, DirectML on AMD/Intel and legacy GPUs.
- At native resolution require zero drops and steady-state frame time **< 41.7 ms** (23.976 fps); aim for ≤25–30 ms to leave subtitle/scene headroom.
- `-Tier Auto`: HD V3.1 Quality (1001) on high-end RTX such as 3080 Ti; Balanced (1002) on mid-range RTX such as 4070; Performance (1003) otherwise. Match startup and `Ctrl+1` to the same slot.
- If too close to budget, sync with `-ConfigOnly -Tier Balanced` or `Performance`. If a better upstream model fits, replace the single On slot; do not add another mode.

## Playback contract

- Binary controls only: `Ctrl+1` On; `Ctrl+0` Off (slot 0, clean `gpu-next`); `Ctrl+2`–`Ctrl+9` stay `ignore`. No folder/resolution switching scripts: rely on upstream's built-in <720p SD handling.
- Reference rendering: empty `glsl-shaders`, `ewa_lanczossharp` / `spline36` / `hermite`, correct and linear downscaling, sigmoid upscaling. No static-noise shaders.
- Use Vulkan `gpu-next`, three queues, upstream `hwdec` (`nvdec` or `d3d11va`), display-resample cadence and no interpolation.
- Preserve subtle debanding (iterations/threshold/range/grain: 2/32/16/16), `b` toggle and fruit dithering at auto depth.
- Keep libass at display resolution (`blend-subtitles=no`), fuzzy subtitle lookup in `.;subtitles;subs`, MKV subtitle preroll, `alang=jpn,ja,eng,en,chi,zh`, `slang=eng,en,chi,zh,jpn,ja`.
- Use shared WASAPI, normalized stereo downmix, soxr precision 28, volume 95/max 100 for sensitive IEMs. Keep uosc, native border, stock OSC/OSD bar off and the [documented hotkeys](README.md#hotkeys--menus).

## Installation & Windows integration

- Prefer a ready fixed `D:` (`D:\Program Files\mpv-AnimeJaNai`), otherwise `%LOCALAPPDATA%\mpv-AnimeJaNai`. Use `-InstallDir` for other non-system drives. See [installer examples](README.md#install-on-windows-1011).
- Keep packs off `C:` with `store = animejanai\runtime` and `AnimeJaNaiUpdater.exe --storage inside`. Set `gpu-shader-cache-dir="~~/shader-cache"` for portable Vulkan cache.
- Register only sanctioned per-user keys under `HKCU\Software`: `Classes\Applications\mpvnet.exe`, `Classes\SystemFileAssociations\video\OpenWithList\mpvnet.exe`, per-extension ProgIDs and `OpenWithProgids`.
- Also set `Microsoft\Windows\CurrentVersion\App Paths\mpvnet.exe`, `Clients\Media\mpv-AnimeJaNai\Capabilities` and `RegisteredApplications`. Register all video extensions in `install.ps1` and refresh via `SHChangeNotify`.
- Never elevate or bypass `UserChoice` hashes, ACLs or UCPD. Surface `ms-settings:defaultapps?registeredAppUser=mpv-AnimeJaNai` for the user to choose the active default.
- For an isolated install, pass `-SkipShortcuts -SkipFileAssoc`. On uninstall, respect shared `mpvnet.exe` ownership; keep files unless `-RemoveFiles` explicitly targets a recognized install. Preview with `-WhatIf`.
- After pulling config changes use `-ConfigOnly`, repeating any non-default install path and tier. This updates the overlay and slot without fetching binaries or changing registration.

## Mandatory real-MKV verification

1. Use a **real 1080p MKV**, read-only. Never move or modify it or record its title/path. Use `mpv.exe` for deterministic logging:

   ```powershell
   & "<InstallDir>\mpv.exe" --no-resume-playback --length=20 --log-file="$env:TEMP\mpv-verify.log" "<real-1080p.mkv>"
   ```

2. If TensorRT engines compile on first use, replay for a steady-state measurement. Check for **zero errors/fatals**, active `vf_animejanai` at the selected slot scaling to native resolution, **zero dropped/delayed frames** and average frame time comfortably under budget.
3. Optionally check On/Off and stats (`Shift+I`, `Ctrl+J`) interactively in `mpvnet.exe`. Remove temporary verification logs after the pass.

## Privacy & hygiene

- No media titles/filenames, personal paths, OS usernames, hostnames, monitor names or serials in repository files or commits.
- Keep `README.md`, this playbook, `install.ps1` and `config/` consistent when defaults, flags, slots or controls change.
