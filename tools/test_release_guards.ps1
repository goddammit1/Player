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

$javaReady = Initialize-JavaHome
Check 'Java is available for Android SDK tools' $javaReady
if ($javaReady) {
    $savedJavaHome = $env:JAVA_HOME
    $env:JAVA_HOME = '"' + $savedJavaHome + '"'
    Check 'quoted JAVA_HOME is normalized' (Initialize-JavaHome)
    $env:JAVA_HOME = $savedJavaHome
}

# CI runners keep the Android SDK outside LOCALAPPDATA. The guard must find
# build-tools and cmdline-tools through ANDROID_HOME/ANDROID_SDK_ROOT.
$sdkTestRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("player-sdk-" + [guid]::NewGuid().ToString('N'))
$sdkFake = Join-Path $sdkTestRoot 'sdk'
New-Item -ItemType Directory -Force -Path (Join-Path $sdkFake 'build-tools\35.0.0') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $sdkFake 'cmdline-tools\latest\bin') | Out-Null
Set-Content -Path (Join-Path $sdkFake 'build-tools\35.0.0\aapt.exe') -Value ''
Set-Content -Path (Join-Path $sdkFake 'cmdline-tools\latest\bin\apkanalyzer.bat') -Value ''
$savedLocalAppData = $env:LOCALAPPDATA
$savedAndroidHome = $env:ANDROID_HOME
$savedAndroidSdkRoot = $env:ANDROID_SDK_ROOT
try {
    $env:LOCALAPPDATA = (Join-Path $sdkTestRoot 'empty-local')
    $env:ANDROID_HOME = $sdkFake
    $env:ANDROID_SDK_ROOT = ''
    $foundAapt = Find-AndroidBuildTool -Name 'aapt.exe'
    $foundAnalyzer = Find-ApkAnalyzer
    Check 'build tool is found through ANDROID_HOME' ($foundAapt -eq (Join-Path $sdkFake 'build-tools\35.0.0\aapt.exe'))
    Check 'apkanalyzer is found through ANDROID_HOME' ($foundAnalyzer -eq (Join-Path $sdkFake 'cmdline-tools\latest\bin\apkanalyzer.bat'))
} finally {
    $env:LOCALAPPDATA = $savedLocalAppData
    $env:ANDROID_HOME = $savedAndroidHome
    $env:ANDROID_SDK_ROOT = $savedAndroidSdkRoot
    Remove-Item -LiteralPath $sdkTestRoot -Recurse -Force -ErrorAction SilentlyContinue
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
Check 'PUBLIC_BASE_URL is not the workers.dev origin' ($publicBase -notmatch '(^|\.)workers\.dev$')
$hasPublicBase = -not [string]::IsNullOrWhiteSpace($publicBase)
$publishedLink = if ($hasPublicBase) { [System.Uri]($publicBase + '/p/0123456789') } else { $null }
Check 'published url uses the public host' ($hasPublicBase -and ($publishedLink.Scheme -ceq 'https') -and ($publishedLink.Host -ceq $publicHost) -and ($publishedLink.AbsolutePath -ceq '/p/0123456789'))
Check 'og:url uses the public host' ($hasPublicBase -and ($publishedLink.Host -ceq $publicHost))
Check 'manifest has a complete App Links filter for PUBLIC_BASE_URL' (Test-AppLinkFilter -ManifestText $manifestText -HostName $publicHost)
Check 'manifest rejects a different https host' (-not (Test-AppLinkFilter -ManifestText $manifestText -HostName 'example.com'))
$appLinkHosts = @(Get-AppLinkHosts -ManifestText $manifestText)
Check 'manifest declares exactly one https app-link host' ($appLinkHosts.Count -eq 1)

function New-TestManifest {
    param(
        [string]$Body,
        [string]$ActivityAttributes = 'android:name=".MainActivity" android:exported="true"',
        [string]$ApplicationAttributes = ''
    )
    return ('<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application ' +
        $ApplicationAttributes + '><activity ' + $ActivityAttributes + '>' + $Body +
        '</activity></application></manifest>')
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

$upperHost = $validBody.Replace('android:host="share.example"', 'android:host="Share.Example"')
Check 'uppercase host is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $upperHost) -HostName 'share.example'))

$explicitPort = $validBody.Replace('android:host="share.example"', 'android:host="share.example" android:port="8443"')
Check 'explicit port is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $explicitPort) -HostName 'share.example'))

$mimeType = $validBody.Replace('android:host="share.example"', 'android:host="share.example" android:mimeType="application/json"')
Check 'mimeType is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $mimeType) -HostName 'share.example'))

$extraPrefix = $validBody.Replace('android:host="share.example"', 'android:host="share.example" android:pathPrefix="/p/"')
Check 'extra pathPrefix is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $extraPrefix) -HostName 'share.example'))

$secondData = $validBody.Replace(
    '<data android:scheme="https" android:host="share.example" android:pathPattern="/p/.........."/>',
    '<data android:scheme="https" android:host="share.example" android:pathPattern="/p/.........."/>' + "`n" +
    '  <data android:scheme="https" android:host="evil.example" android:pathPattern="/p/.........."/>'
)
Check 'second data element with another host is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $secondData) -HostName 'share.example'))

$secondFilter = $validBody + $validBody
Check 'second HTTPS filter is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $secondFilter) -HostName 'share.example'))

$extraAction = $validBody.Replace(
    '<action android:name="android.intent.action.VIEW"/>',
    '<action android:name="android.intent.action.VIEW"/>' + "`n" +
    '  <action android:name="android.intent.action.SEND"/>'
)
Check 'extra action is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $extraAction) -HostName 'share.example'))

$extraCategory = $validBody.Replace(
    '<category android:name="android.intent.category.DEFAULT"/>',
    '<category android:name="android.intent.category.DEFAULT"/>' + "`n" +
    '  <category android:name="android.intent.category.LAUNCHER"/>'
)
Check 'extra category is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $extraCategory) -HostName 'share.example'))

$noScheme = $validBody.Replace('android:scheme="https" ', '')
Check 'data without an explicit scheme is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $noScheme) -HostName 'share.example'))

$wildcardScheme = $validBody.Replace('android:scheme="https"', 'android:scheme="*"')
Check 'wildcard scheme is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $wildcardScheme) -HostName 'share.example'))

$applicationDisabled = New-TestManifest -Body $validBody -ApplicationAttributes 'android:enabled="false"'
Check 'disabled application is rejected' (-not (Test-AppLinkFilter -ManifestText $applicationDisabled -HostName 'share.example'))

$activityDisabled = New-TestManifest -Body $validBody -ActivityAttributes 'android:name=".MainActivity" android:exported="true" android:enabled="false"'
Check 'disabled MainActivity is rejected' (-not (Test-AppLinkFilter -ManifestText $activityDisabled -HostName 'share.example'))

$activityPermission = New-TestManifest -Body $validBody -ActivityAttributes 'android:name=".MainActivity" android:exported="true" android:permission="com.example.OPEN"'
Check 'permission on MainActivity is rejected' (-not (Test-AppLinkFilter -ManifestText $activityPermission -HostName 'share.example'))

$applicationPermission = New-TestManifest -Body $validBody -ApplicationAttributes 'android:permission="com.example.OPEN"'
Check 'permission on application is rejected' (-not (Test-AppLinkFilter -ManifestText $applicationPermission -HostName 'share.example'))

$duplicateMain = '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application>' +
    '<activity android:name=".MainActivity" android:exported="true">' + $validBody + '</activity>' +
    '<activity android:name=".MainActivity" android:exported="true" android:permission="com.example.OPEN"/>' +
    '</application></manifest>'
Check 'duplicate MainActivity with a permission is rejected' (-not (Test-AppLinkFilter -ManifestText $duplicateMain -HostName 'share.example'))

# Android 15+ <uri-relative-filter-group> adds routes next to <data>. A broad
# /p/ pathPrefix there must not be accepted by the exact HTTPS-filter check.
$relativeGroup = $validBody.Replace(
    '</intent-filter>',
    '  <uri-relative-filter-group android:allow="true">' + "`n" +
    '    <uri android:scheme="https" android:host="share.example" android:pathPrefix="/p/"/>' + "`n" +
    '  </uri-relative-filter-group>' + "`n" +
    '</intent-filter>'
)
Check 'nested uri-relative-filter-group is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $relativeGroup) -HostName 'share.example'))

$nestedData = $validBody.Replace(
    '<data android:scheme="https" android:host="share.example" android:pathPattern="/p/.........."/>',
    '<data android:scheme="https" android:host="share.example" android:pathPattern="/p/..........">' + "`n" +
    '  <uri-relative-filter-group android:allow="true"><uri android:pathPrefix="/p/"/></uri-relative-filter-group>' + "`n" +
    '</data>'
)
Check 'nested rule inside data is rejected' (-not (Test-AppLinkFilter -ManifestText (New-TestManifest -Body $nestedData) -HostName 'share.example'))

$otherRelative = '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application>' +
    '<activity android:name=".MainActivity" android:exported="true">' + $validBody + '</activity>' +
    '<activity android:name=".OtherActivity" android:exported="true">' +
    '<intent-filter><action android:name="android.intent.action.VIEW"/>' +
    '<category android:name="android.intent.category.DEFAULT"/>' +
    '<category android:name="android.intent.category.BROWSABLE"/>' +
    '<uri-relative-filter-group android:allow="true"><uri android:scheme="https" android:host="share.example" android:pathPrefix="/p/"/></uri-relative-filter-group>' +
    '</intent-filter></activity></application></manifest>'
Check 'nested rule on another activity is rejected' (-not (Test-AppLinkFilter -ManifestText $otherRelative -HostName 'share.example'))

$wrongMainClass = New-TestManifest -Body $validBody -ActivityAttributes 'android:name=".bad.MainActivity" android:exported="true"'
Check 'a similarly named non-MainActivity class is rejected' (-not (Test-AppLinkFilter -ManifestText $wrongMainClass -HostName 'share.example'))

$aliasManifest = '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application>' +
    '<activity android:name=".MainActivity" android:exported="true">' + $validBody + '</activity>' +
    '<activity-alias android:name=".Alias" android:targetActivity=".MainActivity" android:exported="true">' + $validBody + '</activity-alias>' +
    '</application></manifest>'
Check 'exact activity-alias with an HTTPS filter is rejected' (-not (Test-AppLinkFilter -ManifestText $aliasManifest -HostName 'share.example'))

$aliasBroadManifest = '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application>' +
    '<activity android:name=".MainActivity" android:exported="true">' + $validBody + '</activity>' +
    '<activity-alias android:name=".Alias" android:targetActivity=".MainActivity" android:exported="true">' + $pathPrefix + '</activity-alias>' +
    '</application></manifest>'
Check 'activity-alias with a broad /p/ filter is rejected' (-not (Test-AppLinkFilter -ManifestText $aliasBroadManifest -HostName 'share.example'))

$otherActivityManifest = '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application>' +
    '<activity android:name=".MainActivity" android:exported="true">' + $validBody + '</activity>' +
    '<activity android:name=".OtherActivity" android:exported="true">' + $validBody + '</activity>' +
    '</application></manifest>'
Check 'another activity with an HTTPS filter is rejected' (-not (Test-AppLinkFilter -ManifestText $otherActivityManifest -HostName 'share.example'))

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
$jsoncRootVsVars = '{ "PUBLIC_BASE_URL": "https://root.example", "vars": { "PUBLIC_BASE_URL": "https://vars.example" } }'
Check 'Worker value comes from vars, not a root-level key' ((Get-PublicShareBaseUrl -WranglerText $jsoncRootVsVars) -ceq 'https://vars.example')
$jsoncRootOnly = '{ "PUBLIC_BASE_URL": "https://root.example", "vars": {} }'
Check 'root-level PUBLIC_BASE_URL without vars is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncRootOnly))
$jsoncLowercase = '{ "vars": { "public_base_url": "https://share.example" } }'
Check 'lowercase public_base_url is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncLowercase))
$jsoncTrailingSpace = '{ "vars": { "PUBLIC_BASE_URL": "https://share.example " } }'
Check 'PUBLIC_BASE_URL with trailing space is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncTrailingSpace))
Check 'base URL with internal whitespace is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://share.example /api'))
$checkedBase = Get-NormalizedHttpsBaseUrl -Value 'https://share.example'
$checkedLink = [System.Uri]($checkedBase + '/p/0123456789')
Check 'the actual shared link uses the checked origin' (($checkedLink.Scheme -ceq 'https') -and ($checkedLink.Host -ceq 'share.example') -and ($checkedLink.AbsolutePath -ceq '/p/0123456789'))
Check 'backslashes in the base URL are rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https:\\share.example'))
Check 'a single backslash in the base URL is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https:\share.example'))
Check 'empty userinfo before @ is rejected' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://@share.example'))
Check 'a dot-dot path is rejected before normalization' ($null -eq (Get-NormalizedHttpsBaseUrl -Value 'https://share.example/a/..'))
Check 'a trailing slash normalizes to a root origin' ((Get-NormalizedHttpsBaseUrl -Value 'https://share.example/') -ceq 'https://share.example')
$jsoncBackslash = '{ "vars": { "PUBLIC_BASE_URL": "https:\\\\share.example" } }'
Check 'PUBLIC_BASE_URL with backslashes is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncBackslash))
$jsoncAt = '{ "vars": { "PUBLIC_BASE_URL": "https://@share.example" } }'
Check 'PUBLIC_BASE_URL with empty userinfo is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncAt))
$jsoncDotPath = '{ "vars": { "PUBLIC_BASE_URL": "https://share.example/a/.." } }'
Check 'PUBLIC_BASE_URL with a dot-dot path is rejected' ($null -eq (Get-PublicShareBaseUrl -WranglerText $jsoncDotPath))

# The served Digital Asset Links file is canonical JSON. Strict comparison
# rejects a second element, an object instead of an array, computed/wrong
# values, uppercase relation/namespace, extra keys and strings instead of
# arrays. The Worker imports this exact file.
$assetLinksPath = Join-Path $projectRoot 'share-server\assetlinks.json'
$assetLinksText = Get-Content $assetLinksPath -Raw
$certColon = ConvertTo-ColonSha256 -Hex $script:ExpectedReleaseCertificateSha256
Check 'assetlinks package id matches the release id' ((Get-AssetLinksPackageName -Text $assetLinksText) -ceq $script:ExpectedApplicationId)
Check 'assetlinks certificate matches the release certificate' ((Get-AssetLinksCertificateSha256 -Text $assetLinksText) -ceq $script:ExpectedReleaseCertificateSha256)
Check 'assetlinks serves one complete handle_all_urls statement' (Test-AssetLinksJson -Text $assetLinksText)

$validAssetLinks = @"
[
  {
    "relation": ["delegate_permission/common.handle_all_urls"],
    "target": {
      "namespace": "android_app",
      "package_name": "io.github.goddammit1.player",
      "sha256_cert_fingerprints": ["$certColon"]
    }
  }
]
"@
$assetObject = @"
{
  "relation": ["delegate_permission/common.handle_all_urls"],
  "target": {
    "namespace": "android_app",
    "package_name": "io.github.goddammit1.player",
    "sha256_cert_fingerprints": ["$certColon"]
  }
}
"@
Check 'valid JSON statement passes' (Test-AssetLinksJson -Text $validAssetLinks)
Check 'empty JSON array is rejected' (-not (Test-AssetLinksJson -Text '[]'))
Check 'second JSON element is rejected' (-not (Test-AssetLinksJson -Text ("[`n" + $assetObject + ",`n" + $assetObject + "`n]")))
Check 'JSON object instead of an array is rejected' (-not (Test-AssetLinksJson -Text $assetObject))
Check 'uppercase relation is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('delegate_permission/common.handle_all_urls', 'DELEGATE_PERMISSION/common.handle_all_urls')))
Check 'uppercase namespace is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('"android_app"', '"ANDROID_APP"')))
Check 'wrong package value is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('io.github.goddammit1.player', 'com.other.player')))
Check 'wrong certificate value is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace($certColon, ('00' + $certColon.Substring(2)))))
Check 'string instead of relation array is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('["delegate_permission/common.handle_all_urls"]', '"delegate_permission/common.handle_all_urls"')))
Check 'string instead of fingerprint array is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('["' + $certColon + '"]', '"' + $certColon + '"')))
Check 'space inside the relation string is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('handle_all_urls"', 'handle_all_urls "')))
Check 'space inside the namespace string is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('"android_app"', '"android_app "')))
$nbsp = [char]0x00A0
Check 'U+00A0 between JSON tokens is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('"relation": [', ('"relation": ' + $nbsp + '['))))
Check 'U+00A0 inside the relation string is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('handle_all_urls"', ('handle_all_urls' + $nbsp + '"'))))
Check 'extra JSON key is rejected' (-not (Test-AssetLinksJson -Text $validAssetLinks.Replace('"relation"', '"extra": true, "relation"')))
Check 'JSON comments are rejected' (-not (Test-AssetLinksJson -Text ("// comment`n" + $validAssetLinks)))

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

if ($javaReady -and $apkanalyzer -and (Test-Path $debugApk)) {
    Check 'built debug APK is rejected for App Links (wrong package)' (-not (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $debugApk -HostName $publicHost))
} else {
    Write-Host 'SKIP  built debug APK App Links check (apkanalyzer or APK missing)' -ForegroundColor Yellow
}

if ($javaReady -and $apkanalyzer) {
    if (Test-Path $releaseApk) {
        $releaseManifest = Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $releaseApk -HostName $publicHost
        if (-not $releaseManifest -and $script:LastApkManifestError) {
            Write-Host "apkanalyzer: $script:LastApkManifestError" -ForegroundColor Red
        }
        Check 'built release APK has the complete App Links filter' $releaseManifest
        Check 'built release APK rejects another App Links host' (-not (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $releaseApk -HostName 'example.com'))
    } else {
        Write-Host 'SKIP  built release APK App Links check (APK missing)' -ForegroundColor Yellow
    }

    # A tool failure must keep its output for diagnostics instead of looking
    # like a manifest mismatch.
    $badApk = Join-Path ([System.IO.Path]::GetTempPath()) ("player-not-an-apk-" + [guid]::NewGuid().ToString('N') + ".apk")
    try {
        Set-Content -Path $badApk -Value 'not an android package'
        $badXml = Get-ApkManifestXml -ApkAnalyzer $apkanalyzer -Apk $badApk
        Check 'apkanalyzer failure reason is preserved' (($null -eq $badXml) -and (-not [string]::IsNullOrWhiteSpace($script:LastApkManifestError)))
    } finally {
        Remove-Item -LiteralPath $badApk -Force -ErrorAction SilentlyContinue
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
            $abiManifest = Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $abiApk.FullName -HostName $publicHost
            if (-not $abiManifest -and $script:LastApkManifestError) {
                Write-Host "apkanalyzer: $script:LastApkManifestError" -ForegroundColor Red
            }
            Check "built ABI APK $($abiApk.Name) has the complete App Links filter" $abiManifest
        }
    }
} else {
    Write-Host 'SKIP  built APK App Links checks (apkanalyzer missing)' -ForegroundColor Yellow
}

# Store builds must drop the self-update surface; the direct-release build
# must keep it.  Check the built APKs when they are present.
$storeApk = Join-Path $projectRoot 'build\store\player-store-unsigned.apk'
if ($javaReady -and $apkanalyzer -and (Test-Path $storeApk)) {
    Check 'built store APK has no installer permission or update provider' (Test-ApkStoreManifest -ApkAnalyzer $apkanalyzer -Apk $storeApk)
} else {
    Write-Host 'SKIP  built store APK self-update check (apkanalyzer or APK missing)' -ForegroundColor Yellow
}
if ($javaReady -and $apkanalyzer -and (Test-Path $releaseApk)) {
    Check 'built direct-release APK keeps the installer permission and update provider' (-not (Test-ApkStoreManifest -ApkAnalyzer $apkanalyzer -Apk $releaseApk))
} else {
    Write-Host 'SKIP  built direct-release APK self-update check (apkanalyzer or APK missing)' -ForegroundColor Yellow
}

# Signature guard: apksigner may reject a file while PowerShell continues.
# The helper must return Ok=false and the release certificate must be checked.
$apksigner = Find-AndroidBuildTool -Name 'apksigner.bat'
if ($javaReady -and $apksigner) {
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

# Mono runtime guard: a synthetic APK with all required entries passes;
# deleting libmonodroid.so (used by the Java runtime at startup) must fail.
$tempMonoApk = Join-Path ([System.IO.Path]::GetTempPath()) ("player-mono-" + [guid]::NewGuid().ToString('N') + ".apk")
try {
    Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $zip = [System.IO.Compression.ZipFile]::Open($tempMonoApk, [System.IO.Compression.ZipArchiveMode]::Create)
    foreach ($entryName in @(
        'lib/x86_64/libmonosgen-2.0.so',
        'lib/x86_64/libmonodroid.so',
        'lib/x86_64/libxamarin-app.so',
        'lib/x86_64/libassemblies.x86_64.blob.so'
    )) {
        $zip.CreateEntry($entryName) | Out-Null
    }
    $zip.Dispose()

    Check 'complete Mono runtime is accepted' ($null -eq (Test-ApkMonoRuntime -Apk $tempMonoApk -Abis @('x86_64')))

    $zip = [System.IO.Compression.ZipFile]::Open($tempMonoApk, [System.IO.Compression.ZipArchiveMode]::Update)
    $zip.GetEntry('lib/x86_64/libmonodroid.so').Delete()
    $zip.Dispose()

    $monoResult = Test-ApkMonoRuntime -Apk $tempMonoApk -Abis @('x86_64')
    Check 'missing libmonodroid is rejected' ($monoResult -match 'libmonodroid')
} finally {
    Remove-Item -LiteralPath $tempMonoApk -Force -ErrorAction SilentlyContinue
}

if ($failures -gt 0) {
    Write-Host "$failures release guard check(s) failed." -ForegroundColor Red
    exit 1
}
Write-Host 'All release guard checks passed.' -ForegroundColor Green
