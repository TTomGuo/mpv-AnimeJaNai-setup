# AGENTS.md — Setup Playbook

Machine-actionable blueprint for setting up, adapting, verifying, and maintaining this anime playback environment on a new Windows machine.

## 1. Purpose & Operating Model

- **Repository role:** Agent-readable blueprint (`AGENTS.md`), portable configuration overlay (`config/`), and idempotent Windows installer (`install.ps1`) layered on top of upstream **`the-database/mpv-AnimeJaNai`** and **`tomasklaen/uosc`**.
- **Never fork or bundle upstream binaries or AI models.** Always download the latest official upstream releases via `install.ps1` and update them via `AnimeJaNaiUpdater.exe`.
- **Keep customizations strictly inside updater-safe boundaries:**
  - `portable_config\mpv.conf` — keep all custom settings **below** `include="~~/mpv-animejanai.conf"` and `profile = animejanai` (never edit `mpv-animejanai.conf`).
  - `portable_config\input.conf` — keep all custom keybindings **below** `#@ANIMEJANAI-MANAGED-END` (`install.ps1` merges this automatically).
  - `aji-runtime.conf` and `animejanai\animejanai.conf` — keep portable runtime store and `default_slot` declarative so `AnimeJaNaiUpdater.exe` updates cleanly without overwriting preferences.

## 2. Inspect Hardware & Choose One Sustainable Real-Time Upscaler

Before installing or tuning, inspect the target machine's GPU, display resolution, and refresh rate:

```powershell
Get-CimInstance Win32_VideoController | Select-Object Name, AdapterRAM, CurrentHorizontalResolution, CurrentVerticalResolution, CurrentRefreshRate
```

When an NVIDIA GPU is present, also check driver/VRAM details (`nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader`). The installer queries `AnimeJaNaiUpdater.exe --recommend` once after extraction; when unavailable it uses `Win32_VideoController`.

Select the **single best real-time upscaler/model** that the GPU can sustain comfortably at native display resolution with **0 dropped frames**:

- **Real-time budget:** Keep steady-state average frame time well below **`41.7 ms`** (23.976 fps budget; aim for `<= 25–30 ms` for subtitle/scene headroom).
- **Installer default (`-Tier Auto`):** Select HD V3.1 Quality (1001) for high-end RTX (e.g. 3080 Ti), Balanced (1002) for mid-range RTX (e.g. 4070), Performance (1003) otherwise. `-Tier Quality|Balanced|Performance` overrides the slot without changing the backend. Both `default_slot` and the `Ctrl+1` binding use the resolved tier.
- **Adapting cleanly when hardware or upstream changes:**
  - **Newer superior model:** If upstream `mpv-AnimeJaNai` ships a clearly superior real-time model that stays comfortably within the frame-time budget, replace the single `On` slot rather than adding extra slots.
  - **Lower/higher NVIDIA headroom:** If `slot 1001` approaches `41.7 ms` or drops frames on the target GPU, step the single `On` slot down to the highest sustainable HD V3.1 tier with `-ConfigOnly -Tier Balanced` or `-Tier Performance`.
  - **Non-NVIDIA GPUs (AMD Radeon, Intel Arc, iGPU):** New configs use DirectML on these and legacy GPUs. Preserve an existing backend preference when syncing.

## 3. Minimal On / Off UX & Playback Defaults

Keep controls strictly binary — no profile clutter and no auto-switching scripts:

- **`Ctrl+1` (Default — Upscaling: On):** Single chosen real-time AI upscaler (installer-selected tier).
- **`Ctrl+0` (Upscaling: Off):** Clean `gpu-next` reference (`slot 0`, `glsl-shaders=""`, `scale=ewa_lanczossharp`, `cscale=spline36`, `dscale=hermite`, `correct-downscaling=yes`, `linear-downscaling=yes`, `sigmoid-upscaling=yes`).
- **Do NOT add:**
  - Extra unused quality profiles (`Ctrl+2`–`Ctrl+9` must stay unbound via `ignore`).
  - Smart, folder-based, or resolution-based auto-switching Lua scripts (rely only on AnimeJaNai's built-in `<720p` SD handling inside the single active slot).
  - Static-noise GLSL hooks (`glsl-shaders=""` stays empty by default).
- **Preserve core playback defaults (`config/mpv.conf`):**
  - Renderer: `vo=gpu-next`, `gpu-api=vulkan`, `vulkan-queue-count=3`; leave `hwdec` to upstream (`nvdec` for CUDA/TensorRT, `d3d11va` for DirectML).
  - Cadence: `video-sync=display-resample` with `interpolation=no` (no soap-opera motion interpolation).
  - Debanding & dithering: subtle `deband=yes` (`deband-iterations=2`, `deband-threshold=32`, `deband-range=16`, `deband-grain=16`), `dither-depth=auto`, `dither=fruit`, toggled via `b`.
  - Subtitles & languages: native display-resolution `libass` (`blend-subtitles=no`), `sub-auto=fuzzy`, `sub-file-paths=.;subtitles;subs`, `demuxer-mkv-subtitle-preroll=yes`, `alang=jpn,ja,eng,en,chi,zh`, `slang=eng,en,chi,zh,jpn,ja`.
  - Audio (clean, ear-safe Shared WASAPI for USB DACs & sensitive IEMs): `ao=wasapi`, `audio-exclusive=no`, `audio-channels=stereo`, `audio-normalize-downmix=yes`, `audio-swresample-o=resampler=soxr,precision=28`, `volume=95`, `volume-max=100`.
  - UI & shortcuts: `uosc` (`osc=no`, `osd-bar=no`, `border=yes`), `Right-Click` for `uosc/menu`, `Shift+Right-Click` for native `mpv.net` menu, `Shift+I` for `mpv` OSD stats, `Ctrl+J` for AnimeJaNai stats, `Ctrl+E` for AnimeJaNai Manager.

## 4. Storage Hygiene (Keep `C:` Clean)

Keep the portable player, AI runtimes, and shader caches off `C:` whenever a secondary fixed data drive exists:

- **Install directory:** Default to `D:\Program Files\mpv-AnimeJaNai` when `D:\` is a ready fixed drive (or pass `-InstallDir "<Drive>:\Program Files\mpv-AnimeJaNai"` for another non-`C:` data drive). Fall back to `%LOCALAPPDATA%\mpv-AnimeJaNai` otherwise.
- **CUDA/TensorRT runtime store:** Keep `aji-runtime.conf` set to `store = animejanai\runtime` and run `AnimeJaNaiUpdater.exe --storage inside` so TensorRT/CUDA packs stay portable inside the install folder rather than `%LOCALAPPDATA%` / `%APPDATA%`.
- **Vulkan shader cache:** Keep `gpu-shader-cache-dir="~~/shader-cache"` in `mpv.conf` so compiled shaders stay inside `portable_config\shader-cache`.

## 5. Default Video Player Registration (Windows)

- Register `mpv-AnimeJaNai` via sanctioned `HKCU` Default App registration (automated by `install.ps1`):
  - `HKCU\Software\Classes\Applications\mpvnet.exe`
  - `HKCU\Software\Classes\SystemFileAssociations\video\OpenWithList\mpvnet.exe`
  - `HKCU\Software\Classes\mpv-AnimeJaNai.<ext>` and `<ext>\OpenWithProgids`
  - `HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\mpvnet.exe`
  - `HKCU\Software\Clients\Media\mpv-AnimeJaNai\Capabilities` + `HKCU\Software\RegisteredApplications`
  - Refresh Windows Shell via `SHChangeNotify`.
- **Standard video formats covered:** `.mkv`, `.mp4`, `.avi`, `.mov`, `.webm`, `.ts`, `.m2ts`, `.wmv`, `.flv`, `.m4v` (plus extended video containers in `install.ps1`).
- **Windows 11 `UserChoice` / UCPD compliance:** Never bypass OS file-association protections, modify `UserChoice` hashes/ACLs, or require UAC elevation. When Windows requires user confirmation to switch active defaults, surface this one-click Settings URI to the user:
  ```text
  ms-settings:defaultapps?registeredAppUser=mpv-AnimeJaNai
  ```

## 6. Mandatory Real-MKV Verification

Never declare setup complete until verified against a **real 1080p `.mkv` file (read-only)** on the target machine:

1. **Read-only test media:** Pick an existing 1080p `.mkv` on the machine without modifying, moving, or recording its path/title in repo files or commits.
2. **Run a logged real-time playback pass** (use `mpv.exe` for deterministic CLI logging; if the first run compiles TensorRT engines for the target GPU, run a second steady-state pass after compilation completes):
   ```powershell
   & "<InstallDir>\mpv.exe" --no-resume-playback --length=20 --log-file="$env:TEMP\mpv-verify.log" "<path-to-real-1080p.mkv>"
   ```
   Optionally verify interactive `Ctrl+1` / `Ctrl+0` switching and OSD stats (`Shift+I`, `Ctrl+J`) in `mpvnet.exe`.
3. **Confirm all three verification gates:**
   - **0 errors / fatals** in `$env:TEMP\mpv-verify.log` (no `[error]` or `[fatal]` entries).
   - **Active upscaler confirmed in logs:** `vf_animejanai` with `slot 1001` (or the target GPU's chosen upscaler) is active and scaling to the display's native resolution.
   - **0 dropped / delayed frames** under real-time playback, with steady-state average frame time comfortably under the `41.7 ms` (23.976 fps) budget.
4. **Remove temporary logs** (`Remove-Item "$env:TEMP\mpv-verify.log"`) once verification passes.

## 7. Sync & Update Rules

| Action | Command |
| :--- | :--- |
| **One-command fresh install (no `git` required)** | `irm https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/install.ps1 \| iex` |
| **Fresh install from local clone** (auto-targets `D:\Program Files\mpv-AnimeJaNai` if `D:\` is a ready fixed drive) | `powershell -ExecutionPolicy Bypass -File .\install.ps1` |
| **Fresh install to custom non-`C:` path** | `powershell -ExecutionPolicy Bypass -File .\install.ps1 -InstallDir "<Drive>:\Program Files\mpv-AnimeJaNai"` |
| **Sync config overlay only** (updates configs + selected slot without downloading binaries) | `powershell -ExecutionPolicy Bypass -File .\install.ps1 -ConfigOnly` |
| **Isolated install without Windows integration** | `powershell -ExecutionPolicy Bypass -File .\install.ps1 -InstallDir "<TempDir>" -SkipShortcuts -SkipFileAssoc` |
| **Unregister and remove shortcuts** | `.\install.ps1 -Uninstall` (repeat custom `-InstallDir`; preview with `-WhatIf`) |
| **Also delete the entire installation directory** | `.\install.ps1 -Uninstall -RemoveFiles` |
| **Update upstream player & AI models** | Run `<InstallDir>\AnimeJaNaiUpdater.exe` (or press `Ctrl+U` inside the player) |

- Upstream updates via `AnimeJaNaiUpdater.exe` preserve `portable_config\mpv.conf`, user bindings below `#@ANIMEJANAI-MANAGED-END` in `portable_config\input.conf`, `aji-runtime.conf`, and `animejanai\animejanai.conf`.
- Run `.\install.ps1 -ConfigOnly` (repeat non-default `-InstallDir` and `-Tier`) after pulling repo config updates.

## 8. Privacy & Repo Hygiene

- **Never commit personal or machine-specific data** to this repository: no personal paths, OS usernames, hostnames, monitor names/serials, or anime titles/filenames.
- Keep `AGENTS.md`, `README.md`, `install.ps1`, and `config/` consistent whenever defaults, slots, hotkeys, or installer flags change.
