# Install the official Windows portable mpv-AnimeJaNai and uosc releases.
# Sync the On/Off overlay with -ConfigOnly; remove Windows integration with -Uninstall.
# See README.md for options, standalone invocation and default-app setup.
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Install')]
param(
    [string]$InstallDir = '',
    [Parameter(ParameterSetName = 'Install')][ValidateSet('Auto', 'Quality', 'Balanced', 'Performance')][string]$Tier = 'Auto',
    [Parameter(ParameterSetName = 'Install')][switch]$ConfigOnly,
    [Parameter(ParameterSetName = 'Install')][switch]$SkipShortcuts,
    [Parameter(ParameterSetName = 'Install')][switch]$SkipFileAssoc,
    [Parameter(ParameterSetName = 'Install')][switch]$SkipRuntime,
    [Parameter(ParameterSetName = 'Uninstall', Mandatory)][switch]$Uninstall,
    [Parameter(ParameterSetName = 'Uninstall')][switch]$RemoveFiles
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
if ([string]::IsNullOrWhiteSpace($InstallDir)) {
    $drive = [IO.DriveInfo]::new('D:\')
    $InstallDir = if ($drive.IsReady -and $drive.DriveType -eq 'Fixed') { 'D:\Program Files\mpv-AnimeJaNai' }
                  else { Join-Path $env:LOCALAPPDATA 'mpv-AnimeJaNai' }
}
$InstallDir = [IO.Path]::GetFullPath($InstallDir)
$LocalConfig = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'config' }
$VideoExtensions = '.mkv .mp4 .avi .mov .webm .ts .m2ts .wmv .flv .m4v .3gp .asf .divx .f4v .m2t .m2v .mpeg .mpg .mts .ogm .ogv .rm .rmvb .vob .y4m' -split ' '
$classes = 'HKCU:\Software\Classes'
$app = "$classes\Applications\mpvnet.exe"
$appPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\mpvnet.exe'
$openWith = "$classes\SystemFileAssociations\video\OpenWithList\mpvnet.exe"
$client = 'HKCU:\Software\Clients\Media\mpv-AnimeJaNai'
$registered = 'HKCU:\Software\RegisteredApplications'

function Get-LatestRelease($Repo) {
    $headers = @{ 'User-Agent' = 'mpv-AnimeJaNai-setup-installer'; Accept = 'application/vnd.github+json' }
    $token = $env:GITHUB_TOKEN, $env:GH_TOKEN | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1
    if (-not $token -and (Get-Command gh -ErrorAction SilentlyContinue)) {
        try { $token = gh auth token 2>$null } catch { Write-Verbose 'No gh token available.' }
    }
    if ($token) { $headers.Authorization = "Bearer $($token.Trim())" }
    try { return Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest" -Headers $headers }
    catch { Write-Warning 'GitHub API unavailable or rate-limited; using web release fallback...' }
    $base = "https://github.com/$Repo/releases"
    $response = [Net.WebRequest]::Create("$base/latest").GetResponse()
    try { $uri = $response.ResponseUri } finally { $response.Close() }
    if ($uri.AbsolutePath -notmatch '/releases/tag/([^/]+)$') { throw "Could not resolve latest release tag from $uri" }
    $tag = $Matches[1]
    $links = (Invoke-WebRequest "$base/expanded_assets/$tag" -UseBasicParsing).Links
    $assets = foreach ($href in ($links.href | Where-Object { $_ -like "/$Repo/releases/download/*" } | Sort-Object -Unique)) {
        [pscustomobject]@{ name = [uri]::UnescapeDataString(($href -split '/')[-1]); browser_download_url = "https://github.com$href" }
    }
    [pscustomobject]@{ tag_name = [uri]::UnescapeDataString($tag); assets = $assets }
}

function Join-SplitFiles($PartPaths, $OutputPath) {
    $out = [IO.File]::Create($OutputPath)
    try {
        foreach ($part in $PartPaths) {
            $stream = [IO.File]::OpenRead($part)
            try { $stream.CopyTo($out) } finally { $stream.Dispose() }
            Remove-Item -LiteralPath $part -Force
        }
    } finally { $out.Dispose() }
}

function Expand-7zArchive($Archive, $Destination) {
    [void][IO.Directory]::CreateDirectory($Destination)
    $candidates = @("$InstallDir\7za.exe", "$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")
    $candidates += Get-Command 7z.exe, 7za.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
    $exe = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
    if ($exe) { & $exe x $Archive "-o$Destination" -y | Out-Null }
    elseif (Get-Command tar.exe -ErrorAction SilentlyContinue) { tar.exe -xf $Archive -C $Destination }
    else { throw 'Neither 7-Zip nor Windows tar.exe was found. Install 7-Zip or run on Windows 10/11 with tar.exe.' }
    if ($LASTEXITCODE -ne 0) { throw "Archive extraction failed (exit code $LASTEXITCODE) for $Archive" }
}

function Install-UpstreamPackages($TargetDir, $TempDir) {
    $release = Get-LatestRelease 'the-database/mpv-AnimeJaNai'
    Write-Host "Installing mpv-AnimeJaNai release $($release.tag_name)..."
    $assets = $release.assets | Where-Object { $_.name -match '^mpv-upscale-2x_animejanai-full-package-.*\.7z(\.\d+)?$' } | Sort-Object name
    $parts = @(foreach ($asset in $assets) {
        $path = Join-Path $TempDir $asset.name
        Write-Host "Downloading $($asset.name)..."
        Invoke-WebRequest $asset.browser_download_url -UseBasicParsing -OutFile $path
        $path
    })
    if (!$parts.Count) { throw "Could not find Windows portable full-package .7z asset in release $($release.tag_name)." }
    $archive = $parts[0]
    if ($parts.Count -gt 1 -or $archive -notlike '*.7z') {
        $archive = "$TempDir\package.7z"
        if ($parts.Count -eq 1) { Move-Item -LiteralPath $parts[0] -Destination $archive }
        else { Join-SplitFiles $parts $archive }
    }
    Expand-7zArchive $archive "$TempDir\extract"
    $player = Get-ChildItem -LiteralPath "$TempDir\extract" -Filter mpvnet.exe -File -Recurse | Select-Object -First 1
    if (!$player) { throw 'mpvnet.exe not found inside extracted mpv-AnimeJaNai archive.' }
    [void][IO.Directory]::CreateDirectory($TargetDir)
    Copy-Item -Path "$([WildcardPattern]::Escape($player.DirectoryName))\*" -Destination $TargetDir -Recurse -Force
    Write-Host 'Installing latest uosc into portable_config...'
    Invoke-WebRequest 'https://github.com/tomasklaen/uosc/releases/latest/download/uosc.zip' -UseBasicParsing -OutFile "$TempDir\uosc.zip"
    Expand-Archive -LiteralPath "$TempDir\uosc.zip" -DestinationPath "$TargetDir\portable_config" -Force
}

function Get-GpuRecommendation($TargetDir) {
    $updater = "$TargetDir\AnimeJaNaiUpdater.exe"
    if (Test-Path -LiteralPath $updater) {
        try {
            $rec = @{}
            foreach ($line in (& $updater --recommend 2>$null)) {
                if ($line -match '^([A-Z0-9_]+)=(.*)$') { $rec[$Matches[1]] = $Matches[2].Trim() }
            }
            if ($LASTEXITCODE -eq 0 -and $rec.Count) { return $rec }
        } catch { Write-Verbose "Updater recommendation unavailable: $_" }
    }
    $names = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name
    $gpu = $names | Where-Object { $_ -match 'NVIDIA.*(?:RTX|GTX\s*16\d\d)' } | Select-Object -First 1
    if ($gpu) { return @{ GPU = $gpu; NVIDIA = '1' } }
    return @{ GPU = ($names -join ', '); NVIDIA = '0' }
}

function Resolve-Tier($Requested, $Backend, $Gpu) {
    if ($Requested -ne 'Auto') { return [cultureinfo]::InvariantCulture.TextInfo.ToTitleCase($Requested.ToLowerInvariant()) }
    if ($Backend -eq 'TensorRT') {
        if ($Gpu -match '\bRTX\s+(?:[345]0[89]0|[45]070\s*Ti|A[56]000|[56]000\s+Ada)\b') { return 'Quality' }
        if ($Gpu -match '\bRTX\s+(?:[345]070|[345]060\s*Ti|A4000|4[05]00\s+Ada)\b') { return 'Balanced' }
    }
    return 'Performance'
}

function Apply-ConfigOverlay($Source, $TargetDir, $ResolvedTier, $Slot, $Backend) {
    if (!(Test-Path -LiteralPath "$TargetDir\mpvnet.exe" -PathType Leaf)) { throw "mpvnet.exe not found in '$TargetDir'. Run without -ConfigOnly for a fresh install." }
    $cfg = "$TargetDir\portable_config"
    foreach ($dir in "$cfg\script-opts", "$cfg\shader-cache", "$TargetDir\animejanai") { [void][IO.Directory]::CreateDirectory($dir) }
    Copy-Item -LiteralPath "$Source\aji-runtime.conf" -Destination $TargetDir -Force
    foreach ($rel in 'mpv.conf', 'script-opts\uosc.conf') { Copy-Item -LiteralPath "$Source\$rel" -Destination "$cfg\$rel" -Force }

    $bindings = [IO.File]::ReadAllText("$Source\input.conf").TrimStart("`r", "`n")
    $bindings = $bindings.Replace('aji-slot 1001', "aji-slot $Slot").Replace('HD V3.1 Quality)', "HD V3.1 $ResolvedTier)")
    foreach ($file in "$cfg\input.conf", "$cfg\input-animejanai.conf") {
        if ((Test-Path -LiteralPath $file) -and [IO.File]::ReadAllText($file) -match '(?sm)\A.*?^#@ANIMEJANAI-MANAGED-END[^\r\n]*') {
            $bindings = $Matches[0] + "`r`n`r`n# ===== Your keybindings below =====`r`n`r`n" + $bindings
            break
        }
    }
    [IO.File]::WriteAllText("$cfg\input.conf", $bindings)
    $conf = "$TargetDir\animejanai\animejanai.conf"
    if (Test-Path -LiteralPath $conf) {
        $text = [IO.File]::ReadAllText($conf)
        if ($text -match '(?m)^default_slot\s*=') { $text = $text -replace '(?m)^default_slot\s*=[^\r\n]*', "default_slot=$Slot" }
        elseif ($text -match '(?m)^\[global\]\r?$') { $text = $text -replace '(?m)^\[global\](?=\r?$)', "[global]`r`ndefault_slot=$Slot" }
        else { $text = "[global]`r`ndefault_slot=$Slot`r`n`r`n$text" }
    } else {
        $text = '[global]', 'config_version=3', "backend=$Backend", 'logging=yes', "default_slot=$Slot", 'reuse_held_frames=yes', '' -join "`r`n"
    }
    [IO.File]::WriteAllText($conf, $text)
}

function Ensure-PortableRuntime($TargetDir, $Rec, $Backend) {
    $updater = "$TargetDir\AnimeJaNaiUpdater.exe"
    if (!(Test-Path -LiteralPath $updater)) { return }
    if (Test-Path -LiteralPath "$TargetDir\animejanai\inference\aji-runtime.json") { Write-Host 'Portable TensorRT runtime already configured; skipping download.'; return }
    if ($Backend -ne 'TensorRT' -or !$Rec['TRT_PACKS']) { Write-Host 'No recommended TensorRT packs to install.'; return }
    try {
        & $updater --storage inside
        foreach ($pack in $Rec['TRT_PACKS'].Split(',')) { if ($pack.Trim()) { & $updater --install $pack.Trim() } }
    } catch { Write-Warning "Automatic TensorRT runtime check/install did not complete: $_. Use Ctrl+E (AnimeJaNai Manager) to configure packs." }
}

function Install-Shortcuts($TargetDir) {
    $shell = New-Object -ComObject WScript.Shell
    $desktop = [Environment]::GetFolderPath('Desktop')
    $menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'mpv-AnimeJaNai'
    function New-Shortcut($Dir, $Name, $Exe, $Description) {
        [void][IO.Directory]::CreateDirectory($Dir)
        $lnk = $shell.CreateShortcut("$Dir\$Name.lnk")
        $lnk.TargetPath = Join-Path $TargetDir $Exe
        $lnk.WorkingDirectory = $TargetDir
        $lnk.IconLocation = "$($lnk.TargetPath),0"
        $lnk.Description = $Description
        $lnk.Save()
    }
    foreach ($dir in $desktop, $menu) {
        if ($dir) { New-Shortcut $dir 'mpv-AnimeJaNai' 'mpvnet.exe' 'mpv-AnimeJaNai 4K Anime Player' }
    }
    if (Test-Path -LiteralPath "$TargetDir\AnimeJaNaiManager.exe") { New-Shortcut $menu 'AnimeJaNai Manager' 'AnimeJaNaiManager.exe' 'AnimeJaNai Manager' }
}

function Update-ShellAssociations {
    try {
        Add-Type -Namespace Win32Shell -Name AssocNotify -MemberDefinition @'
            [System.Runtime.InteropServices.DllImport("shell32.dll")]
            public static extern void SHChangeNotify(uint eventId, uint flags, System.IntPtr item1, System.IntPtr item2);
'@ -ErrorAction SilentlyContinue
        [Win32Shell.AssocNotify]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
    } catch { Write-Verbose "Shell refresh unavailable: $_" }
}

function Register-DefaultAppHkcu($TargetDir) {
    $exe = Join-Path $TargetDir 'mpvnet.exe'
    $command = "`"$exe`" `"%1`""
    $icon = "`"$exe`",0"
    $cap = "$client\Capabilities"
    foreach ($key in "$app\shell\open\command", "$app\SupportedTypes", $openWith, $appPath, "$cap\FileAssociations", $registered) {
        if (!(Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
    }
    Set-Item "$app\shell\open\command" $command
    Set-ItemProperty $app FriendlyAppName 'mpv-AnimeJaNai'
    Set-Item $appPath $exe
    Set-ItemProperty $appPath Path $TargetDir
    Set-ItemProperty $cap ApplicationName 'mpv-AnimeJaNai'
    Set-ItemProperty $cap ApplicationDescription 'mpv.net media player with AnimeJaNai V3.1 GPU upscaling'
    Set-ItemProperty $cap ApplicationIcon $icon
    Set-ItemProperty $registered 'mpv-AnimeJaNai' 'Software\Clients\Media\mpv-AnimeJaNai\Capabilities'
    foreach ($ext in $VideoExtensions) {
        $id = "mpv-AnimeJaNai$ext"
        $key = "$classes\$id"
        New-Item -Path "$key\DefaultIcon", "$key\shell\open\command" -Force | Out-Null
        Set-Item $key "$($ext.Substring(1).ToUpperInvariant()) Video File"
        Set-Item "$key\DefaultIcon" $icon
        Set-Item "$key\shell\open\command" $command
        $progids = "$classes\$ext\OpenWithProgids"
        if (!(Test-Path -LiteralPath $progids)) { New-Item -Path $progids -Force | Out-Null }
        Set-ItemProperty $progids $id ''
        Set-ItemProperty "$app\SupportedTypes" $ext ''
        Set-ItemProperty "$cap\FileAssociations" $ext $id
    }
    Update-ShellAssociations
    Write-Host 'To set the active Windows 11 default player, run (Win + R): ms-settings:defaultapps?registeredAppUser=mpv-AnimeJaNai'
}

function Uninstall-Setup($TargetDir) {
    $exe = Join-Path $TargetDir 'mpvnet.exe'
    $paths = @($client, (Join-Path ([Environment]::GetFolderPath('Programs')) 'mpv-AnimeJaNai'))
    $desktop = [Environment]::GetFolderPath('Desktop')
    if ($desktop) { $paths += Join-Path $desktop 'mpv-AnimeJaNai.lnk' }
    # Shared mpv.net registrations belong to us only on an exact executable match.
    $key = Get-Item -LiteralPath "$app\shell\open\command" -ErrorAction SilentlyContinue
    if ($key -and $key.GetValue('') -match ('^\s*(?:"{0}"|{0})(?:\s|$)' -f [regex]::Escape($exe))) { $paths += $app, $openWith }
    $key = Get-Item -LiteralPath $appPath -ErrorAction SilentlyContinue
    if ($key -and ([string]$key.GetValue('')).Trim('"') -eq $exe) { $paths += $appPath }
    $properties = @{$registered = 'mpv-AnimeJaNai'}
    foreach ($ext in $VideoExtensions) {
        $paths += "$classes\mpv-AnimeJaNai$ext"
        $properties["$classes\$ext\OpenWithProgids"] = "mpv-AnimeJaNai$ext"
    }
    foreach ($path in $properties.Keys) {
        $key = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($key -and $key.GetValueNames() -contains $properties[$path]) { Remove-ItemProperty -LiteralPath $path -Name $properties[$path] }
    }
    foreach ($path in $paths) { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -Recurse } }
    Update-ShellAssociations
}

# The advanced function also supplies ShouldProcess when piped to iex.
function Invoke-Setup {
    [CmdletBinding(SupportsShouldProcess)]param()
    if ($Uninstall) {
        if ($PSCmdlet.ShouldProcess($InstallDir, 'Remove HKCU registration and Desktop/Start Menu shortcuts')) { Uninstall-Setup $InstallDir }
        if (!$RemoveFiles) { Write-Host "Install files kept at: $InstallDir" }
        elseif ((Test-Path -LiteralPath $InstallDir) -and $PSCmdlet.ShouldProcess($InstallDir, 'Delete installation directory and all contents')) {
            if (!(Split-Path -Parent $InstallDir) -or !(Test-Path -LiteralPath "$InstallDir\mpvnet.exe" -PathType Leaf)) { throw "Refusing to delete unrecognized install directory: $InstallDir" }
            [IO.Directory]::Delete($InstallDir, $true)
        }
        return
    }
    if (!$PSCmdlet.ShouldProcess($InstallDir, 'Install or sync mpv-AnimeJaNai')) { return }
    $source = $LocalConfig
    $standalone = !$source -or !(Test-Path -LiteralPath "$source\mpv.conf")
    $temp = $null
    try {
        if ($standalone -or !$ConfigOnly) {
            $temp = Join-Path ([IO.Path]::GetTempPath()) ("mpv-AnimeJaNai-setup-" + [guid]::NewGuid())
            [void][IO.Directory]::CreateDirectory($temp)
        }
        if ($standalone) {
            Write-Host 'Standalone mode detected - fetching config overlay from GitHub...'
            $source = "$temp\config"
            [void][IO.Directory]::CreateDirectory("$source\script-opts")
            $base = 'https://raw.githubusercontent.com/TTomGuo/mpv-AnimeJaNai-setup/main/config'
            foreach ($rel in 'mpv.conf', 'input.conf', 'aji-runtime.conf', 'script-opts/uosc.conf') { Invoke-WebRequest "$base/$rel" -UseBasicParsing -OutFile "$source/$rel" }
        }
        if (!$ConfigOnly) { Install-UpstreamPackages $InstallDir $temp }
        $rec = Get-GpuRecommendation $InstallDir
        $backend = if ($rec['NVIDIA'] -eq '1' -and [string]::IsNullOrWhiteSpace($rec['NVIDIA_TOO_OLD'])) { 'TensorRT' } else { 'DirectML' }
        $resolved = Resolve-Tier $Tier $backend $rec['GPU']
        $slot = @{Quality = 1001; Balanced = 1002; Performance = 1003}[$resolved]
        Write-Host "GPU: $($rec['GPU']); tier: $resolved (slot $slot)"
        Apply-ConfigOverlay $source $InstallDir $resolved $slot $backend
        if (!$ConfigOnly) {
            if (!$SkipRuntime) { Ensure-PortableRuntime $InstallDir $rec $backend }
            if (!$SkipShortcuts) { Install-Shortcuts $InstallDir }
            if (!$SkipFileAssoc) { Register-DefaultAppHkcu $InstallDir }
        }
        Write-Host "Done! mpv-AnimeJaNai is ready at: $InstallDir"
        Write-Host "    Ctrl+1 : Upscaling On  (AnimeJaNai HD V3.1 $resolved, default)"
        Write-Host '    Ctrl+0 : Upscaling Off (Clean gpu-next reference)'
    } finally { if ($temp -and (Test-Path -LiteralPath $temp)) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue } }
}
Invoke-Setup
