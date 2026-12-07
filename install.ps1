<#
.SYNOPSIS
    Installs or updates the simplified On/Off 4K mpv-AnimeJaNai + uosc setup on Windows.

.DESCRIPTION
    Fetches the latest official Windows portable release of the-database/mpv-AnimeJaNai
    and tomasklaen/uosc from GitHub Releases, applies the clean On/Off config overlay
    (GPU-selected AnimeJaNai HD V3.1 ON via Ctrl+1, clean gpu-next OFF via Ctrl+0),
    configures portable runtime storage (`aji-runtime.conf`), creates Desktop and Start
    Menu shortcuts, and registers mpv-AnimeJaNai as a sanctioned HKCU Windows Default App.

.PARAMETER InstallDir
    Target installation directory. Defaults to `D:\Program Files\mpv-AnimeJaNai` if D:\
    is a ready fixed drive, otherwise `$env:LOCALAPPDATA\mpv-AnimeJaNai`.

.PARAMETER ConfigOnly
    Only apply the repository's config overlay (`mpv.conf`, `input.conf`, `uosc.conf`,
    `aji-runtime.conf`, and the tier's `default_slot`) to an existing installation without
    downloading binaries or modifying shortcuts/file associations.

.PARAMETER SkipShortcuts
    Skip creating Desktop and Start Menu shortcuts.

.PARAMETER SkipFileAssoc
    Skip HKCU Windows Default App registration.

.PARAMETER SkipRuntime
    Skip installing the recommended portable NVIDIA TensorRT runtime packs into
    `animejanai\runtime` during a fresh install.

.EXAMPLE
    irm https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/install.ps1 | iex

.EXAMPLE
    .\install.ps1

.EXAMPLE
    .\install.ps1 -ConfigOnly

.EXAMPLE
    .\install.ps1 -InstallDir "C:\Apps\mpv-AnimeJaNai" -SkipShortcuts -SkipFileAssoc
#>
[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Install')]
param(
    [string]$InstallDir = '',
    [Parameter(ParameterSetName = 'Install')]
    [ValidateSet('Auto', 'Quality', 'Balanced', 'Performance')][string]$Tier = 'Auto',
    [Parameter(ParameterSetName = 'Install')][switch]$ConfigOnly,
    [Parameter(ParameterSetName = 'Install')][switch]$SkipShortcuts,
    [Parameter(ParameterSetName = 'Install')][switch]$SkipFileAssoc,
    [Parameter(ParameterSetName = 'Install')][switch]$SkipRuntime,
    [Parameter(ParameterSetName = 'Uninstall', Mandatory)][switch]$Uninstall,
    [Parameter(ParameterSetName = 'Uninstall')][switch]$RemoveFiles
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Ensure TLS 1.2 for Windows PowerShell 5.1
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
}

$RawConfigBaseUrl = 'https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/config'
$LocalConfigDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { Join-Path $PSScriptRoot 'config' } else { '' }
$ConfigDir = $null
$TempConfigDir = $null

if ([string]::IsNullOrWhiteSpace($InstallDir)) {
    $useDDrive = $false
    try {
        $dDrive = [System.IO.DriveInfo]::new('D:\')
        $useDDrive = $dDrive.IsReady -and ($dDrive.DriveType -eq [System.IO.DriveType]::Fixed)
    } catch {
        $useDDrive = $false
    }
    if ($useDDrive) {
        $InstallDir = 'D:\Program Files\mpv-AnimeJaNai'
    } else {
        $InstallDir = Join-Path $env:LOCALAPPDATA 'mpv-AnimeJaNai'
    }
}
$InstallDir = [System.IO.Path]::GetFullPath($InstallDir)

$VideoExtensions = @(
    '.mkv', '.mp4', '.avi', '.mov', '.webm',
    '.ts', '.m2ts', '.wmv', '.flv', '.m4v',
    '.3gp', '.asf', '.divx', '.f4v', '.m2t',
    '.m2v', '.mpeg', '.mpg', '.mts', '.ogm',
    '.ogv', '.rm', '.rmvb', '.vob', '.y4m'
)

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Step {
    param([string]$Message)
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Utf8NoBom {
    param(
        [string]$Path,
        [string]$Content
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, $Utf8NoBom)
}

function Get-GitHubToken {
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
        return $env:GITHUB_TOKEN.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($env:GH_TOKEN)) {
        return $env:GH_TOKEN.Trim()
    }
    $gh = Get-Command 'gh' -ErrorAction SilentlyContinue
    if ($gh) {
        try {
            $tok = & $gh.Source auth token 2>$null
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($tok)) {
                return ($tok | Select-Object -First 1).Trim()
            }
        } catch {
            # Ignore and fall back cleanly
        }
    }
    return $null
}

function Get-GitHubHeaders {
    $headers = @{
        'User-Agent' = 'mpv-AnimeJaNai-setup-installer'
        'Accept'     = 'application/vnd.github+json'
    }
    $token = Get-GitHubToken
    if ($token) {
        $headers['Authorization'] = "Bearer $token"
    }
    return $headers
}

function Get-LatestReleaseWebFallback {
    param([string]$Repo)
    $latestUrl = "https://github.com/$Repo/releases/latest"
    $req = [System.Net.HttpWebRequest]::Create($latestUrl)
    $req.UserAgent = 'mpv-AnimeJaNai-setup-installer'
    $req.AllowAutoRedirect = $true
    $resp = $req.GetResponse()
    try {
        $finalUri = $resp.ResponseUri.AbsoluteUri
    } finally {
        $resp.Close()
    }

    if ($finalUri -notmatch '/releases/tag/([^/?#]+)$') {
        throw "Could not resolve latest release tag from $finalUri"
    }
    $tag = [System.Uri]::UnescapeDataString($matches[1])
    $expandedUrl = "https://github.com/$Repo/releases/expanded_assets/$tag"
    $prevProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        $html = (Invoke-WebRequest -Uri $expandedUrl -Headers @{ 'User-Agent' = 'mpv-AnimeJaNai-setup-installer' } -UseBasicParsing).Content
    } finally {
        $ProgressPreference = $prevProgress
    }

    $escapedRepo = [regex]::Escape($Repo)
    $pattern = "href=""(/$escapedRepo/releases/download/[^""]+)"""
    $matchesList = [regex]::Matches($html, $pattern)
    $seen = @{}
    $assets = @()
    foreach ($m in $matchesList) {
        $rel = $m.Groups[1].Value
        if (-not $seen.ContainsKey($rel)) {
            $seen[$rel] = $true
            $name = [System.Uri]::UnescapeDataString(($rel -split '/')[-1])
            $assets += [pscustomobject]@{
                name                 = $name
                browser_download_url = "https://github.com$rel"
            }
        }
    }
    return [pscustomobject]@{
        tag_name = $tag
        assets   = $assets
    }
}

function Get-LatestRelease {
    param([string]$Repo)
    $uri = "https://api.github.com/repos/$Repo/releases/latest"
    try {
        return Invoke-RestMethod -Uri $uri -Headers (Get-GitHubHeaders)
    } catch {
        Write-Host "    GitHub API unavailable or rate-limited; using web release fallback..." -ForegroundColor Yellow
        return Get-LatestReleaseWebFallback -Repo $Repo
    }
}

function Download-Asset {
    param(
        [string]$Url,
        [string]$Destination
    )
    $prevProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Destination -Headers @{ 'User-Agent' = 'mpv-AnimeJaNai-setup-installer' } -UseBasicParsing
    } finally {
        $ProgressPreference = $prevProgress
    }
}

function Join-SplitFiles {
    param(
        [string[]]$PartPaths,
        [string]$OutputPath
    )
    if ($PartPaths.Count -eq 1) {
        Move-Item -LiteralPath $PartPaths[0] -Destination $OutputPath -Force
        return
    }
    $outStream = [System.IO.File]::Create($OutputPath)
    try {
        $buffer = New-Object byte[] (4 * 1024 * 1024)
        foreach ($part in $PartPaths) {
            $inStream = [System.IO.File]::OpenRead($part)
            try {
                while (($read = $inStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $outStream.Write($buffer, 0, $read)
                }
            } finally {
                $inStream.Dispose()
            }
            Remove-Item -LiteralPath $part -Force
        }
    } finally {
        $outStream.Dispose()
    }
}

function Expand-7zArchive {
    param(
        [string]$ArchivePath,
        [string]$DestinationDir
    )
    if (-not (Test-Path -LiteralPath $DestinationDir)) {
        New-Item -ItemType Directory -Path $DestinationDir -Force | Out-Null
    }

    # Prefer existing 7z / 7za if installed, otherwise use Windows 11 built-in bsdtar (libarchive + liblzma)
    $sevenZip = $null
    $candidates = @(
        (Join-Path $InstallDir '7za.exe'),
        (Join-Path $env:ProgramFiles '7-Zip\7z.exe'),
        (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe')
    )
    foreach ($cmdName in @('7z', '7za')) {
        $found = Get-Command $cmdName -ErrorAction SilentlyContinue
        if ($found) { $candidates += $found.Source }
    }
    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path -LiteralPath $cand)) {
            $sevenZip = $cand
            break
        }
    }

    if ($sevenZip) {
        & $sevenZip x $ArchivePath "-o$DestinationDir" -y | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "7-Zip extraction failed (exit code $LASTEXITCODE) for $ArchivePath"
        }
        return
    }

    $tar = Get-Command 'tar.exe' -ErrorAction SilentlyContinue
    if (-not $tar) {
        throw 'Neither 7-Zip nor Windows tar.exe was found. Install 7-Zip or run on Windows 10/11 with tar.exe.'
    }
    & $tar.Source -xf $ArchivePath -C $DestinationDir
    if ($LASTEXITCODE -ne 0) {
        throw "tar.exe extraction failed (exit code $LASTEXITCODE) for $ArchivePath"
    }
}

function Copy-TreeMerge {
    param(
        [string]$SourceDir,
        [string]$TargetDir
    )
    if (-not (Test-Path -LiteralPath $TargetDir)) {
        New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
    }
    Get-ChildItem -LiteralPath $SourceDir -Force | ForEach-Object {
        $dest = Join-Path $TargetDir $_.Name
        if ($_.PSIsContainer) {
            Copy-TreeMerge -SourceDir $_.FullName -TargetDir $dest
        } else {
            Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
        }
    }
}

function Install-UpstreamPackages {
    param([string]$TargetDir)

    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("mpv-AnimeJaNai-setup-" + [System.Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

    try {
        # 1. Fetch & extract latest mpv-AnimeJaNai Windows portable full package
        Write-Step 'Fetching latest release of the-database/mpv-AnimeJaNai...'
        $ajnRelease = Get-LatestRelease -Repo 'the-database/mpv-AnimeJaNai'
        Write-Host "    Release: $($ajnRelease.tag_name)"

        $pkgAssets = @(
            $ajnRelease.assets |
                Where-Object { $_.name -match '^mpv-upscale-2x_animejanai-full-package-.*\.7z(\.\d+)?$' } |
                Sort-Object Name
        )
        if ($pkgAssets.Count -eq 0) {
            throw "Could not find Windows portable full-package .7z asset in release $($ajnRelease.tag_name)."
        }

        $downloadedParts = @()
        foreach ($asset in $pkgAssets) {
            $partPath = Join-Path $tempRoot $asset.name
            Write-Host "    Downloading $($asset.name)..."
            Download-Asset -Url $asset.browser_download_url -Destination $partPath
            $downloadedParts += $partPath
        }

        $archivePath = Join-Path $tempRoot 'mpv-AnimeJaNai.7z'
        if ($downloadedParts.Count -eq 1 -and $downloadedParts[0].EndsWith('.7z', [System.StringComparison]::OrdinalIgnoreCase)) {
            $archivePath = $downloadedParts[0]
        } else {
            Join-SplitFiles -PartPaths $downloadedParts -OutputPath $archivePath
        }

        $extractDir = Join-Path $tempRoot 'ajn-extract'
        Write-Step 'Extracting mpv-AnimeJaNai portable package...'
        Expand-7zArchive -ArchivePath $archivePath -DestinationDir $extractDir

        $mpvnetExe = Get-ChildItem -LiteralPath $extractDir -Filter 'mpvnet.exe' -Recurse -File | Select-Object -First 1
        if (-not $mpvnetExe) {
            throw 'mpvnet.exe not found inside extracted mpv-AnimeJaNai archive.'
        }
        $payloadRoot = $mpvnetExe.Directory.FullName

        Write-Step "Installing mpv-AnimeJaNai into $TargetDir..."
        Copy-TreeMerge -SourceDir $payloadRoot -TargetDir $TargetDir

        # 2. Fetch & extract latest uosc into portable_config
        Write-Step 'Fetching latest release of tomasklaen/uosc...'
        $uoscRelease = Get-LatestRelease -Repo 'tomasklaen/uosc'
        Write-Host "    Release: $($uoscRelease.tag_name)"

        $uoscAsset = $uoscRelease.assets | Where-Object { $_.name -eq 'uosc.zip' } | Select-Object -First 1
        if (-not $uoscAsset) {
            throw "Could not find uosc.zip in release $($uoscRelease.tag_name)."
        }

        $uoscZip = Join-Path $tempRoot 'uosc.zip'
        Write-Host "    Downloading $($uoscAsset.name)..."
        Download-Asset -Url $uoscAsset.browser_download_url -Destination $uoscZip

        $portableConfig = Join-Path $TargetDir 'portable_config'
        if (-not (Test-Path -LiteralPath $portableConfig)) {
            New-Item -ItemType Directory -Path $portableConfig -Force | Out-Null
        }
        Write-Step 'Extracting uosc into portable_config...'
        Expand-Archive -LiteralPath $uoscZip -DestinationPath $portableConfig -Force
    } finally {
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-GpuRecommendation {
    param([string]$TargetDir)

    $updater = Join-Path $TargetDir 'AnimeJaNaiUpdater.exe'
    if (Test-Path -LiteralPath $updater) {
        try {
            $rec = @{}
            foreach ($line in (& $updater --recommend 2>$null)) {
                if ($line -match '^([A-Z0-9_]+)=(.*)$') { $rec[$matches[1]] = $matches[2].Trim() }
            }
            if ($LASTEXITCODE -eq 0 -and $rec.Count) { return $rec }
        } catch {
            Write-Verbose "Updater recommendation unavailable: $_"
        }
    }

    $names = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
    # Without upstream capability flags, only assume TensorRT for known modern families.
    $gpu = $names | Where-Object { $_ -match 'NVIDIA.*(?:RTX|GTX\s*16\d\d)' } | Select-Object -First 1
    if ($gpu) { return @{ GPU = $gpu; NVIDIA = '1' } }
    return @{ GPU = ($names -join ', '); NVIDIA = '0' }
}

function Resolve-Tier {
    param([string]$Requested, [string]$Backend, [string]$Gpu)

    if ($Requested -ne 'Auto') { return [cultureinfo]::InvariantCulture.TextInfo.ToTitleCase($Requested.ToLowerInvariant()) }
    if ($Backend -eq 'TensorRT') {
        if ($Gpu -match '\bRTX\s+(?:[345]0[89]0|[45]070\s*Ti|A[56]000|[56]000\s+Ada)\b') { return 'Quality' }
        if ($Gpu -match '\bRTX\s+(?:[345]070|[345]060\s*Ti|A4000|4[05]00\s+Ada)\b') { return 'Balanced' }
    }
    return 'Performance'
}

function Apply-ConfigOverlay {
    param([string]$TargetDir, [string]$ResolvedTier, [int]$Slot, [string]$Backend)

    $portableConfig = Join-Path $TargetDir 'portable_config'
    if (-not (Test-Path -LiteralPath (Join-Path $TargetDir 'mpvnet.exe'))) {
        throw "mpvnet.exe not found in '$TargetDir'. Run without -ConfigOnly for a fresh install."
    }
    if (-not (Test-Path -LiteralPath $portableConfig)) {
        New-Item -ItemType Directory -Path $portableConfig -Force | Out-Null
    }

    Write-Step "Applying simplified On/Off config overlay to $TargetDir..."

    # 1. Portable runtime storage (aji-runtime.conf -> store = animejanai\runtime)
    Copy-Item -LiteralPath (Join-Path $ConfigDir 'aji-runtime.conf') -Destination (Join-Path $TargetDir 'aji-runtime.conf') -Force

    # 2. mpv.conf
    Copy-Item -LiteralPath (Join-Path $ConfigDir 'mpv.conf') -Destination (Join-Path $portableConfig 'mpv.conf') -Force

    # 3. uosc.conf
    $scriptOptsDir = Join-Path $portableConfig 'script-opts'
    if (-not (Test-Path -LiteralPath $scriptOptsDir)) {
        New-Item -ItemType Directory -Path $scriptOptsDir -Force | Out-Null
    }
    Copy-Item -LiteralPath (Join-Path $ConfigDir 'script-opts\uosc.conf') -Destination (Join-Path $scriptOptsDir 'uosc.conf') -Force

    # 4. Merge input.conf while preserving AnimeJaNai's managed block
    $userBindings = [System.IO.File]::ReadAllText((Join-Path $ConfigDir 'input.conf')).TrimStart("`r", "`n")
    $userBindings = $userBindings.Replace('aji-slot 1001', "aji-slot $Slot").Replace('HD V3.1 Quality)', "HD V3.1 $ResolvedTier)")
    $targetInputPath = Join-Path $portableConfig 'input.conf'
    $managedFallback = Join-Path $portableConfig 'input-animejanai.conf'

    $managedHeader = $null
    foreach ($candidate in @($targetInputPath, $managedFallback)) {
        if (Test-Path -LiteralPath $candidate) {
            $raw = [System.IO.File]::ReadAllText($candidate)
            $markerRegex = [regex]'(?m)^#@ANIMEJANAI-MANAGED-END[^\r\n]*'
            $m = $markerRegex.Match($raw)
            if ($m.Success) {
                $managedHeader = $raw.Substring(0, $m.Index + $m.Length).TrimEnd("`r", "`n")
                break
            }
        }
    }

    if ($managedHeader) {
        $mergedInput = $managedHeader + "`r`n`r`n# ===== Your keybindings below =====`r`n`r`n" + $userBindings
    } else {
        $mergedInput = $userBindings
    }
    Write-Utf8NoBom -Path $targetInputPath -Content $mergedInput

    # 5. Keep startup and Ctrl+1 on the same slot. Preserve an existing backend.
    $ajnDir = Join-Path $TargetDir 'animejanai'
    if (-not (Test-Path -LiteralPath $ajnDir)) {
        New-Item -ItemType Directory -Path $ajnDir -Force | Out-Null
    }
    $ajnConfPath = Join-Path $ajnDir 'animejanai.conf'
    if (Test-Path -LiteralPath $ajnConfPath) {
        $confText = [System.IO.File]::ReadAllText($ajnConfPath)
        if ($confText -match '(?m)^default_slot\s*=') {
            $confText = [regex]::Replace($confText, '(?m)^default_slot\s*=[^\r\n]*', "default_slot=$Slot")
        } elseif ($confText -match '(?m)^\[global\]\r?$') {
            $confText = $confText -replace '(?m)^\[global\](?=\r?$)', "[global]`r`ndefault_slot=$Slot"
        } else {
            $confText = "[global]`r`ndefault_slot=$Slot`r`n`r`n" + $confText
        }
        Write-Utf8NoBom -Path $ajnConfPath -Content $confText
    } else {
        $defaultAjnConf = @(
            '[global]',
            'config_version=3',
            "backend=$Backend",
            'logging=yes',
            "default_slot=$Slot",
            'reuse_held_frames=yes',
            ''
        ) -join "`r`n"
        Write-Utf8NoBom -Path $ajnConfPath -Content $defaultAjnConf
    }

    # 6. Ensure Vulkan shader cache directory exists
    $shaderCacheDir = Join-Path $portableConfig 'shader-cache'
    if (-not (Test-Path -LiteralPath $shaderCacheDir)) {
        New-Item -ItemType Directory -Path $shaderCacheDir -Force | Out-Null
    }
}

function Ensure-PortableRuntime {
    param([string]$TargetDir, [hashtable]$Recommendation, [string]$Backend)

    $updater = Join-Path $TargetDir 'AnimeJaNaiUpdater.exe'
    if (-not (Test-Path -LiteralPath $updater)) {
        return
    }

    $runtimeJson = Join-Path $TargetDir 'animejanai\inference\aji-runtime.json'
    if (Test-Path -LiteralPath $runtimeJson) {
        Write-Step 'Portable TensorRT runtime already configured; skipping download.'
        return
    }

    try {
        if ($Backend -eq 'TensorRT' -and $Recommendation['TRT_PACKS']) {
            Write-Step 'Configuring portable runtime storage (--storage inside)...'
            & $updater --storage inside
            $packs = $Recommendation['TRT_PACKS'] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }
            foreach ($pack in $packs) {
                Write-Step "Installing TensorRT runtime pack '$pack' into animejanai\runtime..."
                & $updater --install $pack
            }
        } else {
            Write-Host '    No recommended TensorRT packs to install.'
        }
    } catch {
        Write-Warning "Automatic TensorRT runtime check/install did not complete: $($_.Exception.Message)"
        Write-Warning 'You can install or configure runtime packs anytime via Ctrl+E (AnimeJaNai Manager).'
    }
}

function New-Shortcut {
    param(
        [string]$ShortcutPath,
        [string]$TargetPath,
        [string]$WorkingDirectory,
        [string]$Description
    )
    $parent = Split-Path -Parent $ShortcutPath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($ShortcutPath)
    $lnk.TargetPath = $TargetPath
    $lnk.WorkingDirectory = $WorkingDirectory
    $lnk.IconLocation = "$TargetPath,0"
    $lnk.Description = $Description
    $lnk.Save()
}

function Install-Shortcuts {
    param([string]$TargetDir)

    Write-Step 'Creating Desktop and Start Menu shortcuts...'
    $mpvnet = Join-Path $TargetDir 'mpvnet.exe'
    $manager = Join-Path $TargetDir 'AnimeJaNaiManager.exe'

    $desktopDir = [Environment]::GetFolderPath('Desktop')
    if (-not [string]::IsNullOrWhiteSpace($desktopDir)) {
        New-Shortcut -ShortcutPath (Join-Path $desktopDir 'mpv-AnimeJaNai.lnk') `
            -TargetPath $mpvnet `
            -WorkingDirectory $TargetDir `
            -Description 'mpv-AnimeJaNai 4K Anime Player'
    }

    $startMenuDir = Join-Path ([Environment]::GetFolderPath('Programs')) 'mpv-AnimeJaNai'
    New-Shortcut -ShortcutPath (Join-Path $startMenuDir 'mpv-AnimeJaNai.lnk') `
        -TargetPath $mpvnet `
        -WorkingDirectory $TargetDir `
        -Description 'mpv-AnimeJaNai 4K Anime Player'

    if (Test-Path -LiteralPath $manager) {
        New-Shortcut -ShortcutPath (Join-Path $startMenuDir 'AnimeJaNai Manager.lnk') `
            -TargetPath $manager `
            -WorkingDirectory $TargetDir `
            -Description 'AnimeJaNai Manager'
    }
}

function Register-DefaultAppHkcu {
    param([string]$TargetDir)

    Write-Step 'Registering mpv-AnimeJaNai as a sanctioned HKCU Windows Default App...'
    $mpvnet = Join-Path $TargetDir 'mpvnet.exe'
    $openCmd = "`"$mpvnet`" `"%1`""
    $iconVal = "`"$mpvnet`",0"

    $classesRoot = 'HKCU:\Software\Classes'
    $appKey = "$classesRoot\Applications\mpvnet.exe"
    $capKey = 'HKCU:\Software\Clients\Media\mpv-AnimeJaNai\Capabilities'
    $fileAssocKey = "$capKey\FileAssociations"

    # Applications\mpvnet.exe
    New-Item -Path "$appKey\shell\open\command" -Force | Out-Null
    New-Item -Path "$appKey\SupportedTypes" -Force | Out-Null
    Set-ItemProperty -Path $appKey -Name 'FriendlyAppName' -Value 'mpv-AnimeJaNai'
    Set-Item -LiteralPath "$appKey\shell\open\command" -Value $openCmd

    # SystemFileAssociations\video\OpenWithList
    New-Item -Path "$classesRoot\SystemFileAssociations\video\OpenWithList\mpvnet.exe" -Force | Out-Null

    # App Paths
    $appPathsKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\mpvnet.exe'
    New-Item -Path $appPathsKey -Force | Out-Null
    Set-Item -LiteralPath $appPathsKey -Value $mpvnet
    Set-ItemProperty -Path $appPathsKey -Name 'Path' -Value $TargetDir

    # Clients\Media\mpv-AnimeJaNai\Capabilities + RegisteredApplications
    New-Item -Path $fileAssocKey -Force | Out-Null
    Set-ItemProperty -Path $capKey -Name 'ApplicationName' -Value 'mpv-AnimeJaNai'
    Set-ItemProperty -Path $capKey -Name 'ApplicationDescription' -Value 'mpv.net media player with AnimeJaNai V3.1 GPU upscaling'
    Set-ItemProperty -Path $capKey -Name 'ApplicationIcon' -Value $iconVal

    $regAppsKey = 'HKCU:\Software\RegisteredApplications'
    if (-not (Test-Path $regAppsKey)) { New-Item -Path $regAppsKey | Out-Null }
    Set-ItemProperty -Path $regAppsKey -Name 'mpv-AnimeJaNai' -Value 'Software\Clients\Media\mpv-AnimeJaNai\Capabilities'

    # Per-extension ProgIDs & OpenWithProgids (sanctioned HKCU paths; does not touch UserChoice/UCPD)
    foreach ($ext in $videoExtensions) {
        $extNoDot = $ext.TrimStart('.').ToUpperInvariant()
        $progId = "mpv-AnimeJaNai.$($ext.TrimStart('.'))"
        $progIdKey = "$classesRoot\$progId"

        New-Item -Path "$progIdKey\DefaultIcon" -Force | Out-Null
        New-Item -Path "$progIdKey\shell\open\command" -Force | Out-Null
        Set-Item -LiteralPath $progIdKey -Value "$extNoDot Video File"
        Set-Item -LiteralPath "$progIdKey\DefaultIcon" -Value $iconVal
        Set-Item -LiteralPath "$progIdKey\shell\open\command" -Value $openCmd

        if (-not (Test-Path "$classesRoot\$ext\OpenWithProgids")) { New-Item -Path "$classesRoot\$ext\OpenWithProgids" -Force | Out-Null }
        New-ItemProperty -Path "$classesRoot\$ext\OpenWithProgids" -Name $progId -PropertyType String -Value '' -Force | Out-Null
        New-ItemProperty -Path "$appKey\SupportedTypes" -Name $ext -PropertyType String -Value '' -Force | Out-Null
        Set-ItemProperty -Path $fileAssocKey -Name $ext -Value $progId
    }

    Update-ShellAssociations
    Write-Host ''
    Write-Host 'To set mpv-AnimeJaNai as your active Windows 11 default video player in one click, run (Win + R):' -ForegroundColor Green
    Write-Host '    ms-settings:defaultapps?registeredAppUser=mpv-AnimeJaNai' -ForegroundColor Yellow
}

function Update-ShellAssociations {
    try {
        Add-Type -Namespace 'Win32Shell' -Name 'AssocNotify' -MemberDefinition @'
            [System.Runtime.InteropServices.DllImport("shell32.dll", CharSet = System.Runtime.InteropServices.CharSet.Auto, SetLastError = true)]
            public static extern void SHChangeNotify(uint wEventId, uint uFlags, System.IntPtr dwItem1, System.IntPtr dwItem2);
'@ -ErrorAction SilentlyContinue
        [Win32Shell.AssocNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
    } catch {
        # Best-effort Shell refresh
    }
}

function Uninstall-Setup {
    param([string]$TargetDir)

    $classes = 'HKCU:\Software\Classes'
    $app = "$classes\Applications\mpvnet.exe"
    $appPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\mpvnet.exe'
    $paths = @('HKCU:\Software\Clients\Media\mpv-AnimeJaNai')
    $exe = Join-Path $TargetDir 'mpvnet.exe'
    $command = Get-Item -LiteralPath "$app\shell\open\command" -ErrorAction SilentlyContinue
    if ($command -and $command.GetValue('') -match ('^\s*(?:"{0}"|{0})(?:\s|$)' -f [regex]::Escape($exe))) {
        $paths += $app, "$classes\SystemFileAssociations\video\OpenWithList\mpvnet.exe"
    }
    $key = Get-Item -LiteralPath $appPath -ErrorAction SilentlyContinue
    if ($key -and ([string]$key.GetValue('')).Trim('"') -eq $exe) { $paths += $appPath }

    $properties = @{'HKCU:\Software\RegisteredApplications' = 'mpv-AnimeJaNai'}
    foreach ($ext in $VideoExtensions) {
        $progId = "mpv-AnimeJaNai$ext"
        $paths += "$classes\$progId"
        $properties["$classes\$ext\OpenWithProgids"] = $progId
    }
    foreach ($path in $properties.Keys) {
        $key = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($key -and $key.GetValueNames() -contains $properties[$path]) {
            Remove-ItemProperty -LiteralPath $path -Name $properties[$path]
        }
    }
    $desktop = [Environment]::GetFolderPath('Desktop')
    if ($desktop) { $paths += Join-Path $desktop 'mpv-AnimeJaNai.lnk' }
    $paths += Join-Path ([Environment]::GetFolderPath('Programs')) 'mpv-AnimeJaNai'
    foreach ($path in $paths) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -Recurse }
    }
    Update-ShellAssociations
}

function Resolve-ConfigDir {
    if (-not [string]::IsNullOrWhiteSpace($LocalConfigDir) -and (Test-Path -LiteralPath (Join-Path $LocalConfigDir 'mpv.conf'))) {
        return $LocalConfigDir
    }

    Write-Step 'Standalone mode detected - fetching config overlay from GitHub...'
    $script:TempConfigDir = Join-Path ([System.IO.Path]::GetTempPath()) ("mpv-AnimeJaNai-setup-cfg-" + [System.Guid]::NewGuid().ToString('N'))
    $files = @(
        'aji-runtime.conf',
        'mpv.conf',
        'input.conf',
        'script-opts/uosc.conf'
    )
    foreach ($rel in $files) {
        $dest = Join-Path $script:TempConfigDir ($rel -replace '/', '\')
        $parent = Split-Path -Parent $dest
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Download-Asset -Url "$RawConfigBaseUrl/$rel" -Destination $dest
    }
    return $script:TempConfigDir
}

# Use an advanced function so ShouldProcess also works when piped to iex.
function Invoke-Setup {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    if ($Uninstall) {
        if ($PSCmdlet.ShouldProcess($InstallDir, 'Remove HKCU registration and Desktop/Start Menu shortcuts')) {
            Uninstall-Setup -TargetDir $InstallDir
        }
        if (-not $RemoveFiles) {
            Write-Host "Install files kept at: $InstallDir"
        } elseif ((Test-Path -LiteralPath $InstallDir) -and $PSCmdlet.ShouldProcess($InstallDir, 'Delete installation directory and all contents')) {
            if (-not (Split-Path -Parent $InstallDir) -or -not (Test-Path -LiteralPath (Join-Path $InstallDir 'mpvnet.exe') -PathType Leaf)) {
                throw "Refusing to delete unrecognized install directory: $InstallDir"
            }
            [IO.Directory]::Delete($InstallDir, $true)
        }
        return
    }
    if (-not $PSCmdlet.ShouldProcess($InstallDir, 'Install or sync mpv-AnimeJaNai')) { return }
    $ConfigDir = Resolve-ConfigDir

    if (-not $ConfigOnly) {
        Install-UpstreamPackages -TargetDir $InstallDir
    }

    $rec = Get-GpuRecommendation -TargetDir $InstallDir
    $backend = if ($rec['NVIDIA'] -eq '1' -and [string]::IsNullOrWhiteSpace($rec['NVIDIA_TOO_OLD'])) { 'TensorRT' } else { 'DirectML' }
    $resolvedTier = Resolve-Tier $Tier $backend $rec['GPU']
    $slot = @{Quality = 1001; Balanced = 1002; Performance = 1003}[$resolvedTier]
    Write-Step "GPU: $($rec['GPU']); tier: $resolvedTier (slot $slot)"
    Apply-ConfigOverlay -TargetDir $InstallDir -ResolvedTier $resolvedTier -Slot $slot -Backend $backend

    if (-not $ConfigOnly -and -not $SkipRuntime) {
        Ensure-PortableRuntime -TargetDir $InstallDir -Recommendation $rec -Backend $backend
    }

    if (-not $ConfigOnly -and -not $SkipShortcuts) {
        Install-Shortcuts -TargetDir $InstallDir
    }

    if (-not $ConfigOnly -and -not $SkipFileAssoc) {
        Register-DefaultAppHkcu -TargetDir $InstallDir
    }

    Write-Host ''
    Write-Step "Done! mpv-AnimeJaNai is ready at: $InstallDir"
    Write-Host "    Ctrl+1 : Upscaling On  (AnimeJaNai HD V3.1 $resolvedTier, default)"
    Write-Host '    Ctrl+0 : Upscaling Off (Clean gpu-next reference)'
}

try {
    Invoke-Setup
} finally {
    if ($TempConfigDir -and (Test-Path -LiteralPath $TempConfigDir)) {
        Remove-Item -LiteralPath $TempConfigDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
