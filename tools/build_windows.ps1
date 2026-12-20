# Release-sborka Windows (player.exe) s SHARE_BASE_URL iz env.json
# (--dart-define-from-file). GENIUS_TOKEN v release ne popadaet: Genius idet
# cherez share-server. Analogichno tools/build_release.ps1 dlya APK. Vse
# dopolnitelnye argumenty probrasyvayutsya v flutter build (napr. --debug,
# --dart-define=X=y).
# Flag -Zip pakuet papku s ispolnyaemym failom v build\player-windows-x64.zip.
# Most Soulseek (.NET, papka soulseek\) sobiraetsya CMake-shagom; nuzhen .NET 9 SDK.
# NOTE: derzhat etot fayl ASCII-only. Windows PowerShell 5.1 chitaet .ps1 kak
# ANSI, poetomu ne-ASCII simvoly bez BOM lomayut parsering (kak v install_release.ps1).
param(
    [switch]$Zip
)

$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$envFile = Join-Path $root 'env.json'
. (Join-Path $PSScriptRoot 'release_id_guard.ps1')

if (-not (Test-Path $envFile)) {
    Write-Error "env.json not found: $envFile. Copy env.json.example -> env.json and set SHARE_BASE_URL."
    exit 1
}

$config = Get-Content $envFile -Raw | ConvertFrom-Json
$shareBase = [string]$config.SHARE_BASE_URL
if ([string]::IsNullOrWhiteSpace($shareBase)) {
    Write-Error 'SHARE_BASE_URL is empty in env.json. Genius artwork/lyrics and playlist links need share-server.'
    exit 1
}

# @args probrasyvayutsya vo flutter build. Lyuboy --dart-define ili ego
# korotkaya forma -D mogut snova vshit GENIUS_TOKEN ili pereopredelit
# SHARE_BASE_URL.
foreach ($extra in $args) {
    if ($extra -match '^--dart-define' -or $extra -match '^-D') {
        Write-Host '--dart-define/-D/--dart-define-from-file is not allowed in release builds: it can embed GENIUS_TOKEN or override SHARE_BASE_URL.' -ForegroundColor Red
        exit 1
    }
}

# Match the canonical public gateway used by the APK and shared links.
$shareBase = Get-NormalizedHttpsBaseUrl -Value $shareBase
if ([string]::IsNullOrWhiteSpace($shareBase)) {
    Write-Error 'SHARE_BASE_URL must be a root HTTPS origin without path, query, fragment, userinfo or a non-default port.'
    exit 1
}
if (([System.Uri]$shareBase).Host.TrimEnd('.') -match '(^|\.)workers\.dev$') {
    Write-Error 'SHARE_BASE_URL points to workers.dev. Use the public gateway URL for release builds.'
    exit 1
}
$wranglerText = Get-Content (Join-Path $root 'share-server\wrangler.jsonc') -Raw
if ((Get-PublicShareBaseUrl -WranglerText $wranglerText) -cne $shareBase) {
    Write-Error 'SHARE_BASE_URL must match share-server PUBLIC_BASE_URL.'
    exit 1
}

# Release-define bez klientskogo GENIUS_TOKEN, dazhe esli on est v env.json:
# tokeny Genius hranyatsya v sekrete Worker (GENIUS_TOKENS).
$releaseConfig = [ordered]@{}
foreach ($property in $config.PSObject.Properties) {
    if ($property.Name -eq 'GENIUS_TOKEN') { continue }
    $releaseConfig[$property.Name] = $property.Value
}
$releaseConfig['SHARE_BASE_URL'] = $shareBase
$buildEnv = Join-Path $root 'build\env.release.json'
New-Item -ItemType Directory -Force -Path (Split-Path $buildEnv) | Out-Null
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText(
    $buildEnv,
    ($releaseConfig | ConvertTo-Json -Depth 10),
    $utf8NoBom
)

Push-Location $root
try {
    # Windows PowerShell 5.1 prevrashaet stderr nativnoy komandy v zapisi
    # oshibok, i pri EAP=Stop lyuboe informacionnoe soobshchenie fluttera
    # (napr. "Nuget.exe not found") obryvaet skript. Na vremya zapuska
    # oslablyaem EAP i orientiruyemsya na $LASTEXITCODE (kak v install_release.ps1).
    $ErrorActionPreference = 'Continue'
    flutter build windows --release --dart-define-from-file=$buildEnv @args 2>&1 |
        ForEach-Object { Write-Host $_ }
    $buildExit = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($buildExit -ne 0) {
        Write-Error "flutter build windows failed with exit code $buildExit"
        exit $buildExit
    }

    $exe = Join-Path $root 'build\windows\x64\runner\Release\player.exe'
    if (-not (Test-Path $exe)) {
        # Diagnostika: esli cherez args popal drugoy rezhim/ploshchadka,
        # pokazhem chto voobshche sobralos, a potom ostanovimsya s oshibkoy.
        $buildRoot = Join-Path $root 'build\windows\x64\runner'
        if (Test-Path $buildRoot) {
            $candidates = Get-ChildItem -Path $buildRoot -Filter 'player.exe' -Recurse -ErrorAction SilentlyContinue
            if ($candidates) {
                Write-Warning "Release\player.exe not found, but the following executables were built:"
                $candidates | ForEach-Object { Write-Warning "  $($_.FullName)" }
            } else {
                Write-Warning "No player.exe found under $buildRoot"
            }
        }
        Write-Error "Expected executable not found: $exe"
        exit 1
    }

    $exeDir = Split-Path $exe -Parent

    # Soulseek bridge (.NET, self-contained): published and installed into
    # soulseek\ by the CMake build (windows/CMakeLists.txt). Without it the
    # app runs, but Soulseek is unavailable - do not ship such a build.
    $bridgeDir = Join-Path $exeDir 'soulseek'
    $bridgeFiles = @('soulseek-desktop.dll', 'soulseek-desktop.runtimeconfig.json',
        'hostfxr.dll', 'coreclr.dll', 'Soulseek.dll',
        'LICENSE.Soulseek.NET.txt', 'NOTICE.Soulseek.NET.txt', 'THIRD_PARTY_NOTICES.md')
    foreach ($f in $bridgeFiles) {
        if (-not (Test-Path (Join-Path $bridgeDir $f))) {
            Write-Error "Soulseek bridge file missing: soulseek\$f. Install the .NET 9 SDK (dotnet on PATH) and rebuild."
            exit 1
        }
    }
    $bridgeSize = (Get-ChildItem $bridgeDir -Recurse -File | Measure-Object -Property Length -Sum).Sum

    # Additional Terms section 7 require the full GPLv3 text + Additional Terms in a
    # file named LICENSE next to the object code, and the modified-version
    # NOTICE. Keep both in soulseek\ so they ship in the zip.
    Copy-Item (Join-Path $root 'soulseek-wrapper\LICENSE') (Join-Path $bridgeDir 'LICENSE') -Force
    Copy-Item (Join-Path $root 'soulseek-wrapper\NOTICE') (Join-Path $bridgeDir 'NOTICE') -Force

    Write-Host ''
    Write-Host 'Build succeeded.' -ForegroundColor Green
    $exeSize = (Get-Item $exe).Length
    Write-Host ('EXE: {0} ({1:N1} MB)' -f $exe, ($exeSize / 1MB))
    Write-Host ('Soulseek bridge: {0} ({1:N1} MB)' -f $bridgeDir, ($bridgeSize / 1MB))
    Write-Host "Release folder: $exeDir"
    Write-Host 'Note: build is unsigned. To sign it use: signtool.exe sign /a /fd SHA256 <exe>'

    if ($Zip) {
        $zipPath = Join-Path $root 'build\player-windows-x64.zip'
        Write-Host ''
        Write-Host "Zipping release folder to $zipPath ..."
        $oldProgress = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        try {
            Compress-Archive -Path (Join-Path $exeDir '*') -DestinationPath $zipPath -Force
        } finally {
            $ProgressPreference = $oldProgress
        }
        Write-Host ('Zip: {0} ({1:N1} MB)' -f $zipPath, ((Get-Item $zipPath).Length / 1MB))
        # The in-app updater (lib/core/update_service.dart) looks for this exact asset name.
        Write-Host 'Attach it to the GitHub release as player-windows-x64.zip (next to app-release.apk).'
    }
} finally {
    Pop-Location
}
