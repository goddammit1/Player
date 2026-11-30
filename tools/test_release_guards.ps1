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

# App Links: manifest host, assetlinks package/certificate and PUBLIC_BASE_URL
# must stay in sync. A stale host silently sends every shared link to a browser.
$projectRoot = Split-Path $PSScriptRoot -Parent
$manifestPath = Join-Path $projectRoot 'android\app\src\main\AndroidManifest.xml'
$manifestText = Get-Content $manifestPath -Raw
$wranglerText = Get-Content (Join-Path $projectRoot 'share-server\wrangler.jsonc') -Raw
$publicHost = Get-PublicShareHost -WranglerText $wranglerText
Check 'PUBLIC_BASE_URL host is readable' (-not [string]::IsNullOrWhiteSpace($publicHost))
Check 'manifest has an autoVerify https /p/ filter for PUBLIC_BASE_URL' (Test-AppLinkHost -ManifestText $manifestText -HostName $publicHost)
Check 'manifest rejects a different https host' (-not (Test-AppLinkHost -ManifestText $manifestText -HostName 'example.com'))
$appLinkHosts = @(Get-AppLinkHosts -ManifestText $manifestText)
Check 'manifest declares exactly one https app-link host' ($appLinkHosts.Count -eq 1)

$assetLinksPath = Join-Path $projectRoot 'share-server\src\assetlinks.ts'
$assetLinksText = Get-Content $assetLinksPath -Raw
Check 'assetlinks package id matches the release id' ((Get-AssetLinksPackageName -Text $assetLinksText) -ceq $script:ExpectedApplicationId)
Check 'assetlinks certificate matches the release certificate' ((Get-AssetLinksCertificateSha256 -Text $assetLinksText) -ceq $script:ExpectedReleaseCertificateSha256)
Check 'assetlinks declares handle_all_urls for android_app' (Test-AssetLinksText -Text $assetLinksText)

# Integration check: a real APK with the .debug suffix must not pass the
# release package guard. Skipped when the debug APK has not been built.
$debugApk = Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-debug.apk'
$aapt = Find-AndroidBuildTool -Name 'aapt.exe'
if ($aapt -and (Test-Path $debugApk)) {
    $debugId = Get-ApkApplicationId -Aapt $aapt -Apk $debugApk
    Check 'built debug APK is rejected for release' (-not (Test-ExpectedApplicationId -Actual $debugId))
} else {
    Write-Host 'SKIP  built debug APK check (aapt or APK missing)' -ForegroundColor Yellow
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

    $releaseApk = Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-release.apk'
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
