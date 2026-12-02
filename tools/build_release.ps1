# Release-sborka APK s SHARE_BASE_URL iz env.json (--dart-define-from-file).
# GENIUS_TOKEN v release ne popadaet: Genius idet cherez share-server.
# Vse dopolnitelnye argumenty probrasyvayutsya v flutter build.
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$envFile = Join-Path $root 'env.json'
. (Join-Path $PSScriptRoot 'release_id_guard.ps1')

# Android SDK tools need JAVA_HOME before apkanalyzer/apksigner, not after the
# manifest check. Android Studio's bundled JBR is the common local install.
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

# @args пробрасываются во flutter build. Любой --dart-define или его
# короткая форма -D могут снова вшить GENIUS_TOKEN или переопределить
# SHARE_BASE_URL в обход env.json.
foreach ($extra in $args) {
    if ($extra -match '^--dart-define' -or $extra -match '^-D') {
        Write-Host '--dart-define/-D/--dart-define-from-file is not allowed in release builds: it can embed GENIUS_TOKEN or override SHARE_BASE_URL.' -ForegroundColor Red
        exit 1
    }
}

# Релиз работает только через HTTPS: localhost/LAN-адрес в APK/exe не годится.
# Клиент и Worker дописывают /api/p и /p к строке base URL, поэтому путь,
# query, fragment, userinfo и нестандартный порт запрещены.
$shareBaseNormalized = Get-NormalizedHttpsBaseUrl -Value $shareBase
if ([string]::IsNullOrWhiteSpace($shareBaseNormalized)) {
    Write-Error 'SHARE_BASE_URL must be a root HTTPS origin without path, query, fragment, userinfo or a non-default port.'
    exit 1
}
$shareUri = [System.Uri]$shareBaseNormalized

# workers.dev obryvaet bolshie snimki v nekotoryh setyah; dlya reliza nuzhen
# publichnyy vhod cherez Yandex API Gateway (ili drugoy rabochiy domain).
if ($shareBaseNormalized -match '(^|\.)workers\.dev($|/)') {
    Write-Error 'SHARE_BASE_URL points to workers.dev. Use the public gateway URL for release builds.'
    exit 1
}

# com.player.player is used by Pllayer in Google Play: Android refuses to
# install two different signatures under one package. The source check is
# early diagnostics; the built APK is checked again below.
$gradleFile = Join-Path $root 'android\app\build.gradle.kts'
$gradleText = Get-Content $gradleFile -Raw
$sourceAppId = Get-ConfiguredApplicationId -GradleText $gradleText
if (-not (Test-ExpectedApplicationId -Actual $sourceAppId)) {
    $actual = if ($sourceAppId) { $sourceAppId } else { '<missing>' }
    Write-Error "applicationId is '$actual', expected '$($script:ExpectedApplicationId)'. Refusing to build a release APK."
    exit 1
}

# Android App Links: the APK can only claim links on a host whose
# /.well-known/assetlinks.json lists this package and the release certificate.
# Refuse a build whose manifest, env.json and Worker assets disagree.
$manifestText = Get-Content (Join-Path $root 'android\app\src\main\AndroidManifest.xml') -Raw
if (-not (Test-AppLinkFilter -ManifestText $manifestText -HostName $shareUri.Host)) {
    Write-Error "AndroidManifest.xml has no complete autoVerify https filter for '$($shareUri.Host)' with /p/ + ten-character pathPattern. Shared links would open in a browser or accept invalid paths."
    exit 1
}
$wranglerText = Get-Content (Join-Path $root 'share-server\wrangler.jsonc') -Raw
$publicBaseUrl = Get-PublicShareBaseUrl -WranglerText $wranglerText
if ([string]::IsNullOrWhiteSpace($publicBaseUrl) -or $publicBaseUrl -cne $shareBaseNormalized) {
    $actual = if ($publicBaseUrl) { $publicBaseUrl } else { '<missing>' }
    Write-Error "share-server PUBLIC_BASE_URL '$actual' does not match SHARE_BASE_URL '$shareBaseNormalized'. Links and App Links would diverge."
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

# Release-define bez klientskogo GENIUS_TOKEN, dazhe esli on est v env.json:
# tokeny Genius hranyatsya v sekrete Worker (GENIUS_TOKENS).
$releaseConfig = [ordered]@{}
foreach ($property in $config.PSObject.Properties) {
    if ($property.Name -eq 'GENIUS_TOKEN') { continue }
    $releaseConfig[$property.Name] = $property.Value
}
# Flutter must compile the exact URL that was validated above, not the raw
# env.json value with a trailing slash or outer whitespace.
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

# The release keystore is referenced from android/key.properties as
# storeFile=app/player-release.jks, which Gradle resolves relative to the
# android/ project directory. We keep a sanity-check path here so the
# build fails early with a clear message if it disappears.
$keystore = Join-Path $root 'android\app\player-release.jks'
$keyprops = Join-Path $root 'android\key.properties'
if (-not (Test-Path $keystore)) {
    Write-Error "Release keystore not found: $keystore. Restore it from backup before building a release."
    exit 1
}
if (-not (Test-Path $keyprops)) {
    Write-Error "Signing config not found: $keyprops. It must point to the release keystore."
    exit 1
}

# Locate apksigner for v2/v3 signature verification. Prefer the newest
# build-tools version, fall back to PATH.
$apksigner = $null
$buildToolsRoot = Join-Path $env:LOCALAPPDATA 'Android\Sdk\build-tools'
if (Test-Path $buildToolsRoot) {
    $apksigner = Get-ChildItem -Path $buildToolsRoot -Filter apksigner.bat -Recurse -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending |
        Select-Object -First 1 |
        ForEach-Object { $_.FullName }
}
if (-not $apksigner) {
    $cmd = Get-Command apksigner -ErrorAction SilentlyContinue
    if ($cmd) { $apksigner = $cmd.Source }
}
if (-not $apksigner) {
    Write-Error 'apksigner not found (checked Android SDK build-tools and PATH). A release APK must be signature-verified.'
    exit 1
}

# aapt reads the package id from the built APK. Without it the late check
# cannot prove which application will be installed.
$aapt = Find-AndroidBuildTool -Name 'aapt.exe'
if (-not $aapt) {
    Write-Error 'aapt.exe not found (checked Android SDK build-tools and PATH). Cannot verify the built APK package id.'
    exit 1
}

# apkanalyzer decodes AndroidManifest.xml from the built APK. The same
# namespace-aware parser then checks the App Links filter; source-only checks
# cannot prove what Gradle actually merged.
$apkanalyzer = Find-ApkAnalyzer
if (-not $apkanalyzer) {
    Write-Error 'apkanalyzer.bat not found (checked Android SDK cmdline-tools and PATH). Cannot verify the built App Links manifest.'
    exit 1
}

# The AAR ships a full Mono runtime per ABI. Check the merged APK, not the AAR:
# a stale or single-ABI AAR used to produce APKs that crash at startup with
# "libmonosgen-2.0.so not found" while the build still reported success.
# Test-ApkMonoRuntime lives in release_id_guard.ps1 so the guard tests cover it.

# --split-per-abi produces app-<abi>-release.apk and leaves any previous
# universal app-release.apk in place. Remove old release outputs first so a
# failed or split build cannot be reported as success using a stale APK.
$apkDir = Join-Path $root 'build\app\outputs\flutter-apk'
New-Item -ItemType Directory -Force -Path $apkDir | Out-Null
$staleApks = @(Get-ChildItem -Path $apkDir -Filter '*-release.apk' -ErrorAction SilentlyContinue)
if ($staleApks.Count -gt 0) {
    Write-Host 'Removing previous release APK outputs to avoid a stale success report:' -ForegroundColor Yellow
    $staleApks | ForEach-Object {
        Write-Host "  $($_.Name)"
        Remove-Item -LiteralPath $_.FullName -Force
    }
}
$splitPerAbi = @($args | Where-Object { $_ -like '--split-per-abi*' }).Count -gt 0

Push-Location $root
try {
    Write-Host 'Release build diagnostics:' -ForegroundColor Cyan
    Write-Host "  Flutter: $((Get-Command flutter -ErrorAction SilentlyContinue).Source)"
    Write-Host "  Java: $env:JAVA_HOME"
    Write-Host "  env.json: $envFile"
    Write-Host "  release defines: $buildEnv"
    Write-Host "  SHARE_BASE_URL: $shareBase"
    Write-Host "  key.properties: $keyprops"
    Write-Host "  keystore: $keystore"
    Write-Host "  apksigner: $apksigner"
    Write-Host "  aapt: $aapt"
    Write-Host "  apkanalyzer: $apkanalyzer"
    Write-Host "  split-per-abi: $splitPerAbi"
    Write-Host ''

    flutter build apk --release --dart-define-from-file=$buildEnv @args
    if ($LASTEXITCODE -ne 0) {
        Write-Error "flutter build apk failed with exit code $LASTEXITCODE"
        exit $LASTEXITCODE
    }

    if ($splitPerAbi) {
        $artifacts = @(
            Get-ChildItem -Path $apkDir -Filter 'app-*-release.apk' -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -ne 'app-release.apk' } |
                Sort-Object Name
        )
        if ($artifacts.Count -eq 0) {
            $candidates = @(Get-ChildItem -Path $apkDir -Filter '*-release.apk' -ErrorAction SilentlyContinue)
            if ($candidates.Count -gt 0) {
                Write-Warning 'Build produced these release APKs:'
                $candidates | ForEach-Object { Write-Warning "  $($_.Name)" }
            }
            Write-Error '--split-per-abi was requested, but no app-<abi>-release.apk was produced.'
            exit 1
        }
    } else {
        $apk = Join-Path $apkDir 'app-release.apk'
        if (-not (Test-Path $apk)) {
            $candidates = @(Get-ChildItem -Path $apkDir -Filter '*-release.apk' -ErrorAction SilentlyContinue)
            if ($candidates.Count -gt 0) {
                Write-Warning "app-release.apk not found. The following release APKs exist:"
                $candidates | ForEach-Object { Write-Warning "  $($_.Name)" }
            }
            Write-Error "Expected APK not found: $apk"
            exit 1
        }
        $artifacts = @(Get-Item $apk)
    }

    # The source check only sees build.gradle.kts. Verify the manifest of every
    # APK that will be signed and installed; stale outputs were removed above.
    $verified = @()
    foreach ($artifact in $artifacts) {
        $builtAppId = Get-ApkApplicationId -Aapt $aapt -Apk $artifact.FullName
        if (-not (Test-ExpectedApplicationId -Actual $builtAppId)) {
            $actual = if ($builtAppId) { $builtAppId } else { '<unreadable>' }
            Write-Error "Built APK $($artifact.Name) has package '$actual', expected '$($script:ExpectedApplicationId)'. Refusing to report success."
            exit 1
        }
        $expectedAbis = @('arm64-v8a', 'armeabi-v7a', 'x86_64')
        if ($artifact.Name -match '^app-(arm64-v8a|armeabi-v7a|x86_64)-release\.apk$') {
            $expectedAbis = @($Matches[1])
        }
        $runtimeError = Test-ApkMonoRuntime -Apk $artifact.FullName -Abis $expectedAbis
        if ($runtimeError) {
            Write-Error "Built APK $($artifact.Name) has no complete Mono runtime for $($expectedAbis -join ', '): $runtimeError. Refusing to report success."
            exit 1
        }
        if (-not (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $artifact.FullName -HostName $shareUri.Host)) {
            if ($script:LastApkManifestError) {
                Write-Host "apkanalyzer: $script:LastApkManifestError" -ForegroundColor Red
            }
            Write-Error "Built APK $($artifact.Name) does not contain the complete autoVerify https /p/ filter for '$($shareUri.Host)' or has the wrong package id."
            exit 1
        }
        $verified += [pscustomobject]@{
            Path = $artifact.FullName
            Package = $builtAppId
        }
    }

    Write-Host ''
    Write-Host 'Verifying APK signatures (SHA-256):' -ForegroundColor Cyan
    foreach ($item in $verified) {
        $signature = Get-ApkSignerInfo -Apksigner $apksigner -Apk $item.Path
        if (-not $signature.Ok) {
            Write-Host $signature.Output
            Write-Error "APK $($item.Path) failed apksigner verify (exit $($signature.ExitCode)). Refusing to report success."
            exit 1
        }
        if (-not (Test-ExpectedReleaseCertificate -Sha256 $signature.Sha256)) {
            $actual = if ($signature.Sha256) { $signature.Sha256 } else { '<missing>' }
            Write-Error "APK $($item.Path) is signed with '$actual', expected release certificate '$($script:ExpectedReleaseCertificateSha256)'."
            exit 1
        }
        $assetFingerprint = Get-AssetLinksCertificateSha256 -Text $assetLinksText
        if ($signature.Sha256 -cne $assetFingerprint) {
            Write-Error "APK $($item.Path) signature '$($signature.Sha256)' does not match the fingerprint served by assetlinks.json '$assetFingerprint'."
            exit 1
        }
        if ($verified.Count -gt 1) { Write-Host "  $([System.IO.Path]::GetFileName($item.Path)):" }
        Write-Host "  SHA-256: $($signature.Sha256)"
    }

    # Only now, after package ids and every signature are verified, is the
    # build allowed to report success and list the ready artifacts.
    Write-Host ''
    Write-Host 'Build succeeded.' -ForegroundColor Green
    Write-Host 'Built APKs:'
    $verified | ForEach-Object {
        Write-Host "APK: $($_.Path)"
        Write-Host "Package: $($_.Package)"
    }

    Write-Host ''
    if ($splitPerAbi) {
        Write-Host 'Install on device (pick one ABI):'
        $verified | ForEach-Object {
            Write-Host "  tools\install_release.ps1 -Apk `"$($_.Path)`""
        }
    } else {
        Write-Host 'Install on device: tools\install_release.ps1'
    }
} finally {
    Pop-Location
}
