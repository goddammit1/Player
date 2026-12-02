# Unsigned store APK build.
#
# This is the only supported way to produce a store/F-Droid APK locally.  It
# always compiles SHARE_BASE_URL from env.json through a sanitized
# build/env.release.json (GENIUS_TOKEN is stripped), exactly like
# tools/build_release.ps1 does for the signed direct-release APK.  Never call
# `flutter build apk` directly for a release: it silently drops env.json.
#
# The AAR is supplied explicitly so the committed
# android/app/libs/soulseek-wrapper.aar cannot leak into the store build.
#
# The unsigned result is staged at build\store\player-store-unsigned.apk,
# never as app-release.apk in Flutter's output directory, so the signed
# release path cannot pick it up by accident.
#
# Usage:
#   tools\build_store_apk.ps1 -SoulseekAar build\linux-aar\soulseek-wrapper.aar
#   tools\build_store_apk.ps1 -SoulseekAar <path> -ExpectedAarSha256 <sha256>
#
# Optional remaining arguments are passed to `flutter build apk` (for example
# --target-platform android-arm64). --dart-define* and --split-per-abi are
# rejected here.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$SoulseekAar,

    [string]$ExpectedAarSha256,

    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$FlutterArgs
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$envFile = Join-Path $root 'env.json'
. (Join-Path $PSScriptRoot 'release_id_guard.ps1')

if (-not (Initialize-JavaHome)) {
    Write-Error 'Java not found. Set JAVA_HOME or install Android Studio JBR; apkanalyzer/apksigner cannot run.'
    exit 1
}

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

foreach ($extra in $FlutterArgs) {
    if ($extra -match '^--dart-define' -or $extra -match '^-D') {
        Write-Host '--dart-define/-D/--dart-define-from-file is not allowed: store builds compile env.json only.' -ForegroundColor Red
        exit 1
    }
    if ($extra -like '--split-per-abi*') {
        Write-Host '--split-per-abi is not supported by this store script; build the universal APK or split manually.' -ForegroundColor Red
        exit 1
    }
}

$shareBaseNormalized = Get-NormalizedHttpsBaseUrl -Value $shareBase
if ([string]::IsNullOrWhiteSpace($shareBaseNormalized)) {
    Write-Error 'SHARE_BASE_URL must be a root HTTPS origin without path, query, fragment, userinfo or a non-default port.'
    exit 1
}
$shareUri = [System.Uri]$shareBaseNormalized
if ($shareBaseNormalized -match '(^|\.)workers\.dev($|/)') {
    Write-Error 'SHARE_BASE_URL points to workers.dev. Use the public gateway URL for store builds.'
    exit 1
}

$gradleFile = Join-Path $root 'android\app\build.gradle.kts'
$gradleText = Get-Content $gradleFile -Raw
$sourceAppId = Get-ConfiguredApplicationId -GradleText $gradleText
if (-not (Test-ExpectedApplicationId -Actual $sourceAppId)) {
    $actual = if ($sourceAppId) { $sourceAppId } else { '<missing>' }
    Write-Error "applicationId is '$actual', expected '$($script:ExpectedApplicationId)'. Refusing to build a store APK."
    exit 1
}

$manifestText = Get-Content (Join-Path $root 'android\app\src\main\AndroidManifest.xml') -Raw
if (-not (Test-AppLinkFilter -ManifestText $manifestText -HostName $shareUri.Host)) {
    Write-Error "AndroidManifest.xml has no complete autoVerify https filter for '$($shareUri.Host)' with /p/ + ten-character pathPattern."
    exit 1
}
$wranglerText = Get-Content (Join-Path $root 'share-server\wrangler.jsonc') -Raw
$publicBaseUrl = Get-PublicShareBaseUrl -WranglerText $wranglerText
if ([string]::IsNullOrWhiteSpace($publicBaseUrl) -or $publicBaseUrl -cne $shareBaseNormalized) {
    $actual = if ($publicBaseUrl) { $publicBaseUrl } else { '<missing>' }
    Write-Error "share-server PUBLIC_BASE_URL '$actual' does not match SHARE_BASE_URL '$shareBaseNormalized'."
    exit 1
}
$assetLinksText = Get-Content (Join-Path $root 'share-server\assetlinks.json') -Raw
if ((Get-AssetLinksPackageName -Text $assetLinksText) -cne $sourceAppId) {
    Write-Error 'share-server/assetlinks.json does not list the release applicationId.'
    exit 1
}
if ((Get-AssetLinksCertificateSha256 -Text $assetLinksText) -cne $script:ExpectedReleaseCertificateSha256) {
    Write-Error 'share-server/assetlinks.json does not list the release signing certificate.'
    exit 1
}
if (-not (Test-AssetLinksJson -Text $assetLinksText)) {
    Write-Error 'share-server/assetlinks.json is not the exact single handle_all_urls statement for android_app with the release package and certificate.'
    exit 1
}

$releaseConfig = [ordered]@{}
foreach ($property in $config.PSObject.Properties) {
    if ($property.Name -eq 'GENIUS_TOKEN') { continue }
    $releaseConfig[$property.Name] = $property.Value
}
$releaseConfig['SHARE_BASE_URL'] = $shareBaseNormalized
$buildEnv = Join-Path $root 'build\env.release.json'
New-Item -ItemType Directory -Force -Path (Split-Path $buildEnv) | Out-Null
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText(
    $buildEnv,
    ($releaseConfig | ConvertTo-Json -Depth 10),
    $utf8NoBom
)
$writtenConfig = Get-Content $buildEnv -Raw | ConvertFrom-Json
if ([string]$writtenConfig.SHARE_BASE_URL -cne $shareBaseNormalized) {
    Write-Error "Release defines contain SHARE_BASE_URL '$($writtenConfig.SHARE_BASE_URL)', expected '$shareBaseNormalized'."
    exit 1
}

$aarPath = (Resolve-Path -LiteralPath $SoulseekAar -ErrorAction Stop).Path
if (-not (Test-Path -LiteralPath $aarPath -PathType Leaf)) {
    Write-Error "Soulseek AAR not found: $SoulseekAar"
    exit 1
}
if ([System.IO.Path]::GetExtension($aarPath) -ne '.aar') {
    Write-Error "Soulseek AAR must have the .aar extension: $aarPath"
    exit 1
}
$aarSha256 = (Get-FileHash -LiteralPath $aarPath -Algorithm SHA256).Hash.ToLowerInvariant()
if (-not [string]::IsNullOrWhiteSpace($ExpectedAarSha256)) {
    $expected = $ExpectedAarSha256.ToLowerInvariant()
    if ($aarSha256 -cne $expected) {
        Write-Error "Soulseek AAR SHA-256 is $aarSha256, expected $expected."
        exit 1
    }
}

$apksigner = Find-AndroidBuildTool -Name 'apksigner.bat'
if (-not $apksigner) {
    $cmd = Get-Command apksigner -ErrorAction SilentlyContinue
    if ($cmd) { $apksigner = $cmd.Source }
}
$aapt = Find-AndroidBuildTool -Name 'aapt.exe'
$apkanalyzer = Find-ApkAnalyzer
if (-not $apksigner -or -not $aapt -or -not $apkanalyzer) {
    Write-Error "Android build tools not found: apksigner=$apksigner aapt=$aapt apkanalyzer=$apkanalyzer"
    exit 1
}

$apkDir = Join-Path $root 'build\app\outputs\flutter-apk'
$storeDir = Join-Path $root 'build\store'
New-Item -ItemType Directory -Force -Path $apkDir | Out-Null
$apk = Join-Path $apkDir 'app-release.apk'
# Keep the unsigned store artifact out of Flutter's default output directory:
# install_release.ps1 looks for app-release.apk there and would pick an unsigned
# file only to reject it after the build script reported success.  The legacy
# app-release-unsigned.apk is removed as well.
$unsignedApk = Join-Path $storeDir 'player-store-unsigned.apk'
$legacyUnsignedApk = Join-Path $apkDir 'app-release-unsigned.apk'
foreach ($stale in @($apk, $legacyUnsignedApk, $unsignedApk)) {
    if (Test-Path -LiteralPath $stale) {
        Remove-Item -LiteralPath $stale -Force
    }
}

Push-Location $root
try {
    Write-Host 'Store build diagnostics:' -ForegroundColor Cyan
    Write-Host "  Flutter: $((Get-Command flutter -ErrorAction SilentlyContinue).Source)"
    Write-Host "  Java: $env:JAVA_HOME"
    Write-Host "  env.json: $envFile"
    Write-Host "  release defines: $buildEnv"
    Write-Host "  SHARE_BASE_URL: $shareBaseNormalized"
    Write-Host "  Soulseek AAR: $aarPath"
    Write-Host "  Soulseek AAR SHA-256: $aarSha256"
    Write-Host "  apksigner: $apksigner"
    Write-Host "  aapt: $aapt"
    Write-Host "  apkanalyzer: $apkanalyzer"
    Write-Host ''

    $projectArgs = @(
        "--dart-define-from-file=$buildEnv",
        '--dart-define=STORE_BUILD=true',
        '--android-project-arg=player.unsigned=true',
        '--android-project-arg=player.store=true',
        "--android-project-arg=player.soulseekAar=$aarPath"
    )
    $allArgs = @('build', 'apk', '--release') + $projectArgs + $FlutterArgs
    & flutter @allArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Error "flutter build apk failed with exit code $LASTEXITCODE"
        exit $LASTEXITCODE
    }

    if (-not (Test-Path -LiteralPath $apk)) {
        Write-Error "Expected APK not found: $apk"
        exit 1
    }

    # Move the artifact out of the Flutter output directory before verifying
    # it, so neither a failed check nor a later build can leave an unsigned
    # app-release.apk where the signed release path expects its own output.
    New-Item -ItemType Directory -Force -Path $storeDir | Out-Null
    Move-Item -LiteralPath $apk -Destination $unsignedApk -Force
    if (Test-Path -LiteralPath $apk) {
        Write-Error "Unsigned APK is still present in the Flutter output directory: $apk"
        exit 1
    }

    $signature = Get-ApkSignerInfo -Apksigner $apksigner -Apk $unsignedApk
    if ($signature.Ok) {
        Write-Error "APK is signed, but this channel requires an unsigned artifact: $unsignedApk"
        exit 1
    }
    if ($signature.Output -notmatch 'Missing META-INF/MANIFEST\.MF' -and $signature.Output -notmatch 'DOES NOT VERIFY') {
        Write-Host $signature.Output
        Write-Error "apksigner did not report the expected unsigned state (exit $($signature.ExitCode))."
        exit 1
    }

    $builtAppId = Get-ApkApplicationId -Aapt $aapt -Apk $unsignedApk
    if (-not (Test-ExpectedApplicationId -Actual $builtAppId)) {
        $actual = if ($builtAppId) { $builtAppId } else { '<unreadable>' }
        Write-Error "Built APK has package '$actual', expected '$($script:ExpectedApplicationId)'."
        exit 1
    }

    $expectedAbis = @('arm64-v8a', 'armeabi-v7a', 'x86_64')
    $runtimeError = Test-ApkMonoRuntime -Apk $unsignedApk -Abis $expectedAbis
    if ($runtimeError) {
        Write-Error "Built APK has no complete Mono runtime for $($expectedAbis -join ', '): $runtimeError"
        exit 1
    }

    if (-not (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $unsignedApk -HostName $shareUri.Host)) {
        if ($script:LastApkManifestError) {
            Write-Host "apkanalyzer: $script:LastApkManifestError" -ForegroundColor Red
        }
        Write-Error "Built APK does not contain the complete autoVerify https /p/ filter for '$($shareUri.Host)'."
        exit 1
    }

    if (-not (Test-ApkStoreManifest -ApkAnalyzer $apkanalyzer -Apk $unsignedApk)) {
        if ($script:LastApkManifestError) {
            Write-Host "apkanalyzer: $script:LastApkManifestError" -ForegroundColor Red
        }
        Write-Error 'Store APK still contains REQUEST_INSTALL_PACKAGES or the update FileProvider. The player.store manifest overlay did not apply.'
        exit 1
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $aarZip = [System.IO.Compression.ZipFile]::OpenRead($aarPath)
    $apkZip = [System.IO.Compression.ZipFile]::OpenRead($unsignedApk)
    try {
        foreach ($abi in $expectedAbis) {
            $entryName = "jni/$abi/libassemblies.$abi.blob.so"
            $aarEntry = $aarZip.GetEntry($entryName)
            $apkEntry = $apkZip.GetEntry("lib/$abi/libassemblies.$abi.blob.so")
            if (-not $aarEntry -or -not $apkEntry) {
                Write-Error "Assembly store is missing from the AAR or APK for $abi."
                exit 1
            }
            $sha = [System.Security.Cryptography.SHA256]::Create()
            try {
                $aarStream = $aarEntry.Open()
                try { $aarHash = [BitConverter]::ToString($sha.ComputeHash($aarStream)).Replace('-', '').ToLowerInvariant() }
                finally { $aarStream.Dispose() }
                $sha.Initialize()
                $apkStream = $apkEntry.Open()
                try { $apkHash = [BitConverter]::ToString($sha.ComputeHash($apkStream)).Replace('-', '').ToLowerInvariant() }
                finally { $apkStream.Dispose() }
            } finally {
                $sha.Dispose()
            }
            if ($aarHash -cne $apkHash) {
                Write-Error "APK assembly store for $abi does not match the supplied AAR: aar=$aarHash apk=$apkHash"
                exit 1
            }
            Write-Host "  Assembly store $abi`: $apkHash" -ForegroundColor Gray
        }
    } finally {
        $aarZip.Dispose()
        $apkZip.Dispose()
    }

    $finalSha256 = (Get-FileHash -LiteralPath $unsignedApk -Algorithm SHA256).Hash.ToLowerInvariant()
    $size = (Get-Item -LiteralPath $unsignedApk).Length

    Write-Host ''
    Write-Host 'Store build succeeded.' -ForegroundColor Green
    Write-Host "APK: $unsignedApk"
    Write-Host "Package: $builtAppId"
    Write-Host "Size: $size bytes"
    Write-Host "SHA-256: $finalSha256"
    Write-Host "Soulseek AAR SHA-256: $aarSha256"
    Write-Host "Release defines: $buildEnv"
} finally {
    Pop-Location
}
