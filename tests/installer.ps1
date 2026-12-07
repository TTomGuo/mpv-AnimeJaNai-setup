param([switch]$WindowsIntegration)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$installer = Join-Path $repo 'install.ps1'
$target = Join-Path $env:TEMP 'mpv-ci-test'
if (Test-Path -LiteralPath $target) { throw "Fixture already exists: $target" }
if ($WindowsIntegration -and $env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Registration tests require a disposable GitHub-hosted runner' }

$cfg = "$target\portable_config"
$ajn = "$target\animejanai\animejanai.conf"
$header = "# fixture binding`r`n#@ANIMEJANAI-MANAGED-END"
New-Item -ItemType Directory -Path $cfg | Out-Null
try {
    New-Item "$target\mpvnet.exe" | Out-Null
    [IO.File]::WriteAllText("$cfg\input-animejanai.conf", $header)
    # Exercise the no-updater fallback independently of the runner's GPU.
    function Get-CimInstance { param($ClassName); [pscustomobject]@{Name = 'Intel Arc'} }
    . $installer -InstallDir $target -ConfigOnly
    if ((Get-Content $ajn) -notcontains 'backend=DirectML' -or (Get-Content $ajn) -notcontains 'default_slot=1003') { throw 'DirectML fallback failed' }
    foreach ($case in @{
        'RTX 3080 Ti' = 'Quality'; 'RTX 4070 Ti' = 'Quality'; 'RTX A6000' = 'Quality'; 'RTX 5000 Ada' = 'Quality';
        'RTX 4070' = 'Balanced'; 'RTX 3060 Ti' = 'Balanced'; 'RTX 4500 Ada' = 'Balanced'; 'RTX 4060' = 'Performance'
    }.GetEnumerator()) {
        if ((Resolve-Tier Auto TensorRT $case.Key) -ne $case.Value) { throw "Incorrect Auto tier: $($case.Key)" }
    }
    foreach ($tierName in 'Balanced', 'Quality') {
        & $installer -ConfigOnly -Tier $tierName -InstallDir $target
        $expected = @{ Quality = 1001; Balanced = 1002 }[$tierName]
        $inputText = [IO.File]::ReadAllText("$cfg\input.conf")
        if (-not $inputText.StartsWith($header) -or $inputText -notmatch "(?m)^Ctrl\+1 .*aji-slot $expected;.*HD V3\.1 $tierName\)" -or $inputText -notmatch '(?m)^Ctrl\+0 .*aji-slot 0;') { throw 'Incorrect merged controls' }
        if ((Get-Content $ajn) -notcontains "default_slot=$expected" -or (Get-Content $ajn) -notcontains 'backend=DirectML') { throw 'Incorrect startup config' }
    }
    foreach ($rel in 'mpv.conf', 'script-opts/uosc.conf', 'aji-runtime.conf') {
        $base = if ($rel -eq 'aji-runtime.conf') { $target } else { $cfg }
        if ((Get-FileHash "$base/$rel").Hash -ne (Get-FileHash "$repo/config/$rel").Hash) { throw "Copy mismatch: $rel" }
    }
    Write-Host 'PASS: Auto, explicit tiers, managed controls, and config copies'
    if ($WindowsIntegration) {
        # Run the install path with only the large package download stubbed out.
        function Install-UpstreamPackages { param($TargetDir) }
        $ConfigOnly = $false
        $SkipRuntime = $true
        Invoke-Setup
        $classes = 'HKCU:\Software\Classes'
        $app = "$classes\Applications\mpvnet.exe"
        $list = "$classes\SystemFileAssociations\video\OpenWithList\mpvnet.exe"
        $appPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\mpvnet.exe'
        $registered = 'HKCU:\Software\RegisteredApplications'
        $paths = @($target, $app, $appPath, $list, 'HKCU:\Software\Clients\Media\mpv-AnimeJaNai',
            (Join-Path ([Environment]::GetFolderPath('Desktop')) 'mpv-AnimeJaNai.lnk'),
            (Join-Path ([Environment]::GetFolderPath('Programs')) 'mpv-AnimeJaNai'))
        $paths += foreach ($ext in $VideoExtensions) { "$classes\mpv-AnimeJaNai$ext" }
        $command = (Get-Item "$app\shell\open\command").GetValue('')
        $expectedExe = Join-Path $InstallDir 'mpvnet.exe'
        if ($command -ne "`"$expectedExe`" `"%1`"") { throw "Incorrect registered command: '$command' for '$expectedExe'" }
        & $installer -InstallDir $target -Uninstall -RemoveFiles -WhatIf
        foreach ($path in $paths) { if (-not (Test-Path -LiteralPath $path)) { throw "Missing after WhatIf: $path" } }
        foreach ($ext in $VideoExtensions) {
            if ((Get-Item "$classes\$ext\OpenWithProgids").GetValueNames() -notcontains "mpv-AnimeJaNai$ext") { throw "Registration missing: $ext" }
        }
        if ((Get-Item $registered).GetValueNames() -notcontains 'mpv-AnimeJaNai') { throw 'Missing RegisteredApplications entry' }
        & $installer -InstallDir $target -Uninstall -RemoveFiles
        foreach ($path in $paths) { if (Test-Path -LiteralPath $path) { throw "Left behind: $path" } }
        foreach ($ext in $VideoExtensions) {
            if ((Get-Item "$classes\$ext\OpenWithProgids").GetValueNames() -contains "mpv-AnimeJaNai$ext") { throw "Left behind: $ext value" }
        }
        if ((Get-Item $registered).GetValueNames() -contains 'mpv-AnimeJaNai') { throw 'Left RegisteredApplications entry' }

        # A sibling install with a common path prefix must keep all three shared keys.
        $other = "$target-other\mpvnet.exe"
        New-Item "$app\shell\open\command", $list, $appPath -Force | Out-Null
        Set-Item "$app\shell\open\command" -Value "`"$other`" `"%1`""
        Set-Item $appPath -Value $other
        & $installer -InstallDir $target -Uninstall
        foreach ($path in $app, $list, $appPath) { if (-not (Test-Path $path)) { throw "Removed unrelated key: $path" } }
        Write-Host 'PASS: WhatIf, registration, shortcuts, file removal, unrelated mpv.net ownership'
    }
} finally {
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
}
