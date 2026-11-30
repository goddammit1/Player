# Negative/positive checks for the release package-id guard.
# ASCII-only: Windows PowerShell 5.1 reads .ps1 as ANSI without a BOM.
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'release_id_guard.ps1')

$failures = 0

function Check {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][bool]$Condition
    )
    if ($Condition) {
        Write-Host "PASS  $Name" -ForegroundColor Green
        return
    }
    Write-Host "FAIL  $Name" -ForegroundColor Red
    $script:failures++
}

$valid = @'
android {
    defaultConfig {
        applicationId = "io.github.goddammit1.player"
    }
}
'@
$actual = Get-ConfiguredApplicationId -GradleText $valid
Check 'valid id is read from defaultConfig' (Test-ExpectedApplicationId -Actual $actual)

$old = @'
android {
    defaultConfig {
        applicationId = "com.player.player"
    }
}
'@
$actual = Get-ConfiguredApplicationId -GradleText $old
Check 'old id is rejected' (-not (Test-ExpectedApplicationId -Actual $actual))

# The first textual match used to be the expected id in a comment; the real
# applicationId below it is old and must still fail.
$commentFirst = @'
android {
    defaultConfig {
        // applicationId = "io.github.goddammit1.player"
        applicationId = "com.player.player"
    }
}
'@
$actual = Get-ConfiguredApplicationId -GradleText $commentFirst
Check 'commented expected id does not shadow the real old id' ((-not (Test-ExpectedApplicationId -Actual $actual)) -and ($actual -ceq 'com.player.player'))

$blockCommentFirst = @'
/*
applicationId = "io.github.goddammit1.player"
*/
android {
    defaultConfig {
        applicationId = "com.player.player"
    }
}
'@
$actual = Get-ConfiguredApplicationId -GradleText $blockCommentFirst
Check 'block-commented expected id does not shadow the real old id' ((-not (Test-ExpectedApplicationId -Actual $actual)) -and ($actual -ceq 'com.player.player'))

$wrongCase = @'
android {
    defaultConfig {
        applicationId = "io.github.goddammit1.Player"
    }
}
'@
$actual = Get-ConfiguredApplicationId -GradleText $wrongCase
Check 'case-variant id is rejected' (-not (Test-ExpectedApplicationId -Actual $actual))

$missing = @'
android {
    defaultConfig {
        applicationIdSuffix = ".debug"
    }
}
'@
$actual = Get-ConfiguredApplicationId -GradleText $missing
Check 'missing id is rejected' (($null -eq $actual) -and (-not (Test-ExpectedApplicationId -Actual $actual)))

# App Links source checks: parse real XML (comments are ignored) and require
# one complete exported MainActivity filter with VIEW + DEFAULT + BROWSABLE +
# autoVerify + lowercase https + exact host + /p/ ten-character pathPattern.
$projectRoot = Split-Path $PSScriptRoot -Parent
$manifestPath = Join-Path $projectRoot 'android\app\src\main\AndroidManifest.xml'
$manifestText = Get-Content $manifestPath -Raw
$wranglerText = Get-Content (Join-Path $projectRoot 'share-server\wrangler.jsonc') -Raw
$publicBase = Get-PublicShareBaseUrl -WranglerText $wranglerText
$publicHost = Get-PublicShareHost -WranglerText $wranglerText
Check 'PUBLIC_BASE_URL is a root HTTPS origin' ($publicBase -match '^https://[^/]+$')
Check 'manifest has a complete App Links filter for PUBLIC_BASE_URL' (Test-AppLinkFilter -ManifestText $manifestText -HostName $publicHost)
Check 'manifest rejects a different https host' (-not (Test-AppLinkFilter -ManifestText $manifestText -HostName 'example.com'))
$appLinkHosts = @(Get-AppLinkHosts -ManifestText $manifestText)
Check 'manifest declares exactly one https app-link host' ($appLinkHosts.Count -eq 1)

function New-TestManifest {
    param(
        [string]$Body,
        [string]$ActivityAttributes = 'android:name=".MainActivity" android:exported="true"'
    )
    return ('<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application><activity ' +
        $ActivityAttributes + '>' + $Body + '</activity></application></manifest>')
}

$validBody = @'
<intent-filter android:autoVerify="true">
  <action android:name="android.intent.action.VIEW"/>
  <category android:name="android.intent.category.DEFAULT"/>
  <category android:name="android.intent.category.BROWSABLE"/>
  <data android:scheme="https" android:host="share.example" android:pathPattern="/p/.........."/>
</intent-filter>
'@
$validManifest = New-TestManifest -Body $validBody
Check 'valid XML filter passes' (Test-AppLinkFilter -ManifestText $validManifest -HostName 'share.example')
Check 'valid XML filter rejects another host' (-not (Test-AppLinkFilter -ManifestText $validManifest -HostName 'other.example'))

$commentedOnly = New-TestManifest -Body ('<!--' + $validBody + '-->')
Check 'commented-out filter does not pass' (-not (Test-AppLinkFilter -ManifestText $commentedOnly -HostName 'share.example'))

$realWrongHost = $validBody.Replace('android:host="share.example"', 'android:host="wrong.example"')
$commentedPlusReal = New-TestManifest -Body ('<!--' + $validBody + '-->' + $realWrongHost)
Check 'commented valid filter does not shadow a real wrong filter' (-not (Test-AppLinkFilter -ManifestText $commentedPlusReal -HostName 'share.example'))

$noBrowsable = $validBody.Replace('  <category android:name="android.intent.category.BROWSABLE"/>' + "`n", '')
Check 'filter without BROWSABLE is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $noBrowsable) -HostName 'share.example'))

$noDefault = $validBody.Replace('  <category android:name="android.intent.category.DEFAULT"/>' + "`n", '')
Check 'filter without DEFAULT is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $noDefault) -HostName 'share.example'))

$upperScheme = $validBody.Replace('android:scheme="https"', 'android:scheme="HTTPS"')
Check 'uppercase scheme is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $upperScheme) -HostName 'share.example'))

$upperPath = $validBody.Replace('android:pathPattern="/p/.........."', 'android:pathPattern="/P/.........."')
Check 'uppercase path prefix is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $upperPath) -HostName 'share.example'))

$pathPrefix = $validBody.Replace('android:pathPattern="/p/.........."', 'android:pathPrefix="/p/"')
Check 'broad pathPrefix is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $pathPrefix) -HostName 'share.example'))

$notExported = New-TestManifest -Body $validBody -ActivityAttributes 'android:name=".MainActivity" android:exported="false"'
Check 'non-exported activity is rejected' (-not (Test-AppLinkFilter -ManifestText $notExported -HostName 'share.example'))

$otherActivity = New-TestManifest -Body $validBody -ActivityAttributes 'android:name=".OtherActivity" android:exported="true"'
Check 'filter on another activity is rejected' (-not (Test-AppLinkFilter -ManifestText $otherActivity -HostName 'share.example'))

$splitFilter = @'
<intent-filter>
  <action android:name="android.intent.action.VIEW"/>
</intent-filter>
<intent-filter android:autoVerify="true">
  <category android:name="android.intent.category.DEFAULT"/>
  <category android:name="android.intent.category.BROWSABLE"/>
  <data android:scheme="https" android:host="share.example" android:pathPattern="/p/.........."/>
</intent-filter>
'@
Check 'filter split across two intent-filter blocks is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $splitFilter) -HostName 'share.example'))

$validPlusCommented = New-TestManifest -Body ($validBody + '<!--' + $validBody + '-->')
Check 'valid filter passes next to a commented filter' (Test-AppLinkFilter -ManifestText $validPlusCommented -HostName 'share.example')

# Base URLs: JSONC comments must not shadow the real value, and clients may
# only receive a root HTTPS origin (they append /api/p and /p themselves).
$jsoncWithComment = @'
{
  // "PUBLIC_BASE_URL": "https://commented.example",
  "vars": {
    "PUBLIC_BASE_URL": "https://share.example"
  }
}
'@
Check 'JSONC parser ignores commented PUBLIC_BASE_URL' ((Get-PublicShareBaseUrl -WranglerText $jsoncWithComment) -ceq 'https://share.example')
$jsoncCommentedOnly = @'
{
  // "PUBLIC_BASE_URL": "https://commented.example"
}
'@
Check 'commented-only PUBLIC_BASE_URL is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncCommentedOnly))
Check 'trailing slash normalizes to a root origin' ((Get-NormalizedHttpsBaseUrl -Value 'https://share.example/') -ceq 'https://share.example')
Check 'http base URL is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'http://share.example'))
Check 'base URL with a path is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://share.example/api'))
Check 'base URL with a query is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://share.example?x=1'))
Check 'base URL with a fragment is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://share.example#x'))
Check 'base URL with userinfo is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://user@share.example'))
Check 'base URL with port 8443 is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://share.example:8443'))
Check 'empty base URL is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value ''))
$jsoncWithPath = '{ "vars": { "PUBLIC_BASE_URL": "https://share.example/api" } }'
Check 'PUBLIC_BASE_URL with a path is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncWithPath))

# The served Digital Asset Links statement must be structurally non-empty and
# use the constants; comments and an empty ASSET_LINKS array must not pass.
$assetLinksPath = Join-Path $projectRoot 'share-server\src\assetlinks.ts'
$assetLinksText = Get-Content $assetLinksPath -Raw
Check 'assetlinks package id matches the release id' ((Get-AssetLinksPackageName -Text $assetLinksText) -ceq $script:ExpectedApplicationId)
Check 'assetlinks certificate matches the release certificate' ((Get-AssetLinksCertificateSha256 -Text $assetLinksText) -ceq $script:ExpectedReleaseCertificateSha256)
Check 'assetlinks serves one complete handle_all_urls statement' (Test-AssetLinksText -Text $assetLinksText)

$emptyAssetLinks = @'
export const PLAYER_PACKAGE_NAME = "io.github.goddammit1.player";
export const PLAYER_RELEASE_CERT_SHA256 = "AA:BB";
// relation: ["delegate_permission/common.handle_all_urls"]
// namespace: "android_app"
export const ASSET_LINKS = [];
'@
Check 'empty ASSET_LINKS array is rejected' (-not (Test-AssetLinksText -Text $emptyAssetLinks))

$commentOnlyStatement = @'
export const PLAYER_PACKAGE_NAME = "io.github.goddammit1.player";
export const PLAYER_RELEASE_CERT_SHA256 = "AA:BB";
// relation: ["delegate_permission/common.handle_all_urls"]
// namespace: "android_app"
export const ASSET_LINKS = [{
  relation: [],
  target: {
    namespace: "ios_app",
    package_name: PLAYER_PACKAGE_NAME,
    sha256_cert_fingerprints: [PLAYER_RELEASE_CERT_SHA256]
  }
}];
'@
Check 'relation/namespace in comments are rejected' (-not (Test-AssetLinksText -Text $commentOnlyStatement))

$wrongPackageStatement = @'
export const PLAYER_PACKAGE_NAME = "io.github.goddammit1.player";
export const PLAYER_RELEASE_CERT_SHA256 = "AA:BB";
export const ASSET_LINKS = [{
  relation: ["delegate_permission/common.handle_all_urls"],
  target: {
    namespace: "android_app",
    package_name: "com.other.player",
    sha256_cert_fingerprints: [PLAYER_RELEASE_CERT_SHA256]
  }
}];
'@
Check 'statement with another package id is rejected' (-not (Test-AssetLinksText -Text $wrongPackageStatement))

# Integration checks on real APKs: package id and the merged App Links filter.
# Skipped when the artifacts have not been built.
$debugApk = Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-debug.apk'
$releaseApk = Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-release.apk'
$aapt = Find-AndroidBuildTool -Name 'aapt.exe'
$apkanalyzer = Find-ApkAnalyzer
if ($aapt -and (Test-Path $debugApk)) {
    $debugId = Get-ApkApplicationId -Aapt $aapt -Apk $debugApk
    Check 'built debug APK is rejected for release' (-not (Test-ExpectedApplicationId -Actual $debugId))
} else {
    Write-Host 'SKIP  built debug APK check (aapt or APK missing)' -ForegroundColor Yellow
}

if ($apkanalyzer -and (Test-Path $debugApk)) {
    Check 'built debug APK is rejected for App Links (wrong package)' (-not (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $debugApk -HostName $publicHost))
} else {
    Write-Host 'SKIP  built debug APK App Links check (apkanalyzer or APK missing)' -ForegroundColor Yellow
}

if ($apkanalyzer) {
    if (Test-Path $releaseApk) {
        Check 'built release APK has the complete App Links filter' (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $releaseApk -HostName $publicHost)
        Check 'built release APK rejects another App Links host' (-not (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $releaseApk -HostName 'example.com'))
    } else {
        Write-Host 'SKIP  built release APK App Links check (APK missing)' -ForegroundColor Yellow
    }

    $abiApks = @(
        Get-ChildItem -Path (Join-Path $projectRoot 'build\app\outputs\flutter-apk') -Filter 'app-*-release.apk' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ne 'app-release.apk' } |
            Sort-Object Name
    )
    if ($abiApks.Count -eq 0) {
        Write-Host 'SKIP  built ABI APK App Links check (no ABI APKs)' -ForegroundColor Yellow
    } else {
        foreach ($abiApk in $abiApks) {
            Check "built ABI APK $($abiApk.Name) has the complete App Links filter" (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $abiApk.FullName -HostName $publicHost)
        }
    }
} else {
    Write-Host 'SKIP  built APK App Links checks (apkanalyzer missing)' -ForegroundColor Yellow
}

# Signature guard: apksigner may reject a file while PowerShell continues.
# The helper must return Ok=false and the release certificate must be checked.
$apksigner = Find-AndroidBuildTool -Name 'apksigner.bat'
if ($apksigner) {
    $javaHomeCandidates = @(
        "$env:LOCALAPPDATA\Android\Android Studio\jbr"
        "C:\Program Files\Android\Android Studio\jbr"
        "C:\Program Files\Java\jdk-17.0.3"
    )
    foreach ($jh in $javaHomeCandidates) {
        if (Test-Path $jh) { $env:JAVA_HOME = $jh; break }
    }

    if (Test-Path $releaseApk) {
        $releaseSig = Get-ApkSignerInfo -Apksigner $apksigner -Apk $releaseApk
        Check 'built release APK passes apksigner' ($releaseSig.Ok)
        Check 'built release APK uses the release certificate' (Test-ExpectedReleaseCertificate -Sha256 $releaseSig.Sha256)
    } else {
        Write-Host 'SKIP  built release APK signature check (APK missing)' -ForegroundColor Yellow
    }

    if (Test-Path $debugApk) {
        $debugSig = Get-ApkSignerInfo -Apksigner $apksigner -Apk $debugApk
        Check 'debug APK signature is rejected for release' ($debugSig.Ok -and -not (Test-ExpectedReleaseCertificate -Sha256 $debugSig.Sha256))
    }

    # A .apk that is not a signed Android package: apksigner exits non-zero.
    $badApk = Join-Path ([System.IO.Path]::GetTempPath()) ("player-unsigned-" + [guid]::NewGuid().ToString('N') + ".apk")
    try {
        Set-Content -Path $badApk -Value 'not a signed android package'
        $badSig = Get-ApkSignerInfo -Apksigner $apksigner -Apk $badApk
        Check 'apksigner failure is detected for an unsigned/invalid APK' (-not $badSig.Ok)
    } finally {
        Remove-Item -LiteralPath $badApk -Force -ErrorAction SilentlyContinue
    }
} else {
    Write-Host 'SKIP  signature checks (apksigner missing)' -ForegroundColor Yellow
}

if ($failures -gt 0) {
    Write-Host "$failures release guard check(s) failed." -ForegroundColor Red
    exit 1
}
Write-Host 'All release guard checks passed.' -ForegroundColor Green
