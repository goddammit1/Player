# Installs the release APK onto a connected device via adb.
# Verifies the APK package id before touching the device. A signature or
# version conflict is reported; replacing the installed app requires the
# explicit -AllowUninstall switch and deletes its data.
# NOTE: keep this file ASCII-only. Windows PowerShell 5.1 reads .ps1 as ANSI,
# so non-ASCII text without a BOM corrupts string literals and breaks parsing.
param([switch]$AllowUninstall, [string]$Apk)
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'release_id_guard.ps1')
$apkDir = Join-Path $root 'build\app\outputs\flutter-apk'

if ($Apk) {
    if (-not (Test-Path -LiteralPath $Apk)) {
        Write-Error "APK not found: $Apk"
        exit 1
    }
    $apk = (Resolve-Path -LiteralPath $Apk).Path
} else {
    # Flutter --split-per-abi writes standalone per-ABI APKs and no universal
    # app-release.apk. Prefer the universal file, then ARM64 for phones.
    $universal = Join-Path $apkDir 'app-release.apk'
    $arm64 = Join-Path $apkDir 'app-arm64-v8a-release.apk'
    if (Test-Path $universal) {
        $apk = $universal
    } elseif (Test-Path $arm64) {
        $apk = $arm64
        Write-Host "Using split ARM64 APK: $arm64"
    } else {
        $candidates = @(Get-ChildItem -Path $apkDir -Filter '*-release.apk' -ErrorAction SilentlyContinue)
        if ($candidates.Count -gt 0) {
            Write-Warning 'No universal app-release.apk. Available release APKs:'
            $candidates | ForEach-Object { Write-Warning "  $($_.FullName)" }
            Write-Warning 'Pass one with: tools\install_release.ps1 -Apk <path>'
        }
        Write-Error "No installable release APK in $apkDir. Build it first: .\tools\build_release.ps1"
        exit 1
    }
}

# Locate adb. Prefer the real SDK adb.exe over any PATH shim, because a broken
# C:\Windows\system32\adb.cmd can shadow it and fail with "cannot find path".
$adb = $null
$sdkAdb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (Test-Path $sdkAdb) {
    $adb = $sdkAdb
} else {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { $adb = $cmd.Source }
}
if (-not $adb) {
    Write-Error 'adb not found (checked SDK platform-tools and PATH).'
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
    Write-Error 'apksigner not found (checked Android SDK build-tools and PATH). Refusing to install an unverified APK.'
    exit 1
}

# aapt reads the package id from the APK manifest. Never trust the file name.
$aapt = Find-AndroidBuildTool -Name 'aapt.exe'
if (-not $aapt) {
    Write-Error 'aapt.exe not found (checked Android SDK build-tools and PATH). Cannot verify the APK package id before install.'
    exit 1
}
$builtAppId = Get-ApkApplicationId -Aapt $aapt -Apk $apk
if (-not (Test-ExpectedApplicationId -Actual $builtAppId)) {
    $actual = if ($builtAppId) { $builtAppId } else { '<unreadable>' }
    Write-Error "APK package is '$actual', expected '$($script:ExpectedApplicationId)'. Refusing to touch the device."
    exit 1
}

$appId = $script:ExpectedApplicationId
Write-Host "APK package: $builtAppId"

# Verify the signature before touching the device. A non-zero apksigner exit
# must abort even in PowerShell 7, where native failures are not terminating.
$javaHomeCandidates = @(
    "$env:LOCALAPPDATA\Android\Android Studio\jbr"
    "C:\Program Files\Android\Android Studio\jbr"
    "C:\Program Files\Java\jdk-17.0.3"
)
foreach ($jh in $javaHomeCandidates) {
    if (Test-Path $jh) { $env:JAVA_HOME = $jh; break }
}
$signature = Get-ApkSignerInfo -Apksigner $apksigner -Apk $apk
if (-not $signature.Ok) {
    Write-Host $signature.Output
    Write-Error "APK failed apksigner verify (exit $($signature.ExitCode)). Refusing to install."
    exit 1
}
if (-not (Test-ExpectedReleaseCertificate -Sha256 $signature.Sha256)) {
    $actual = if ($signature.Sha256) { $signature.Sha256 } else { '<missing>' }
    Write-Error "APK is signed with '$actual', expected release certificate '$($script:ExpectedReleaseCertificateSha256)'. Refusing to install."
    exit 1
}
Write-Host "APK certificate SHA-256: $($signature.Sha256)"

Write-Host "Using adb: $adb"

# Make sure a device is actually connected and authorized.
$devicesRaw = & $adb devices
$devicesRaw | Write-Host
$connected = @($devicesRaw | Select-Object -Skip 1 | Where-Object { $_ -match '\tdevice$' })
$unauthorized = @($devicesRaw | Where-Object { $_ -match '\tunauthorized$' })
$offline = @($devicesRaw | Where-Object { $_ -match '\toffline$' })

if ($unauthorized.Count -gt 0) {
    Write-Error 'Device connected but unauthorized. Unlock the phone and confirm the USB debugging (RSA) prompt, then rerun.'
    exit 1
}
if ($offline.Count -gt 0) {
    Write-Error 'Device is offline. Reconnect the cable or run: adb kill-server; adb start-server, then retry.'
    exit 1
}
if ($connected.Count -eq 0) {
    Write-Error 'No connected devices. Enable USB debugging, use a data cable, and check adb devices.'
    exit 1
}

# Print installed app certificate fingerprint, if the app is already installed.
$installedFingerprint = $null
$pmList = & $adb shell pm list packages $appId 2>&1
if (($pmList | Out-String) -match "package:$appId") {
    Write-Host ''
    Write-Host 'Installed app signing certificate (SHA-256):' -ForegroundColor Cyan
    $dump = & $adb shell pm dump $appId 2>&1 | Out-String
    # Android 7+ prints fingerprints as "signatures=[PackageSignatures{...}]" with hex hashes.
    $fingerprints = $dump -split "`r?`n" | Select-String -Pattern '\b([0-9A-Fa-f]{2}:){15,31}[0-9A-Fa-f]{2}\b'
    if ($fingerprints) {
        $fingerprints | ForEach-Object { Write-Host "  $_" }
        $installedFingerprint = ($fingerprints | Select-Object -First 1).ToString()
    } else {
        Write-Host '  (could not extract fingerprint from pm dump)'
    }
}

# adb writes install failures to stderr; with ErrorActionPreference=Stop the
# merged 2>&1 stream is turned into a terminating error and the script dies
# before we can inspect it. Relax it here so we can detect the signature
# conflict and auto-reinstall.
$ErrorActionPreference = 'Continue'
Write-Host ""
Write-Host "Installing $apk ..."
$output = & $adb install -r $apk 2>&1
$output | Write-Host
$joined = ($output | Out-String)

if ($joined -match 'Success') {
    Write-Host 'Installed successfully.' -ForegroundColor Green
    exit 0
}

# Signature/version conflict. Replacing the installed app deletes its data,
# so it only happens with an explicit switch.
if ($joined -match 'INSTALL_FAILED_UPDATE_INCOMPATIBLE' -or
    $joined -match 'signatures do not match' -or
    $joined -match 'INSTALL_FAILED_VERSION_DOWNGRADE') {
    Write-Warning ''
    Write-Warning "Signature/version conflict with installed $appId."
    if ($apksigner -and $installedFingerprint) {
        Write-Warning 'The APK and the installed app have different signing certificates.'
        Write-Warning 'This usually means the old build was signed with a different keystore.'
    }
    if (-not $AllowUninstall) {
        Write-Host ''
        Write-Host 'Refusing to uninstall the installed app automatically.' -ForegroundColor Yellow
        Write-Host "Its data would be deleted. If replacement is intended, run:" -ForegroundColor Yellow
        Write-Host "  adb uninstall $appId" -ForegroundColor Yellow
        Write-Host 'then rerun this script. Or rerun with -AllowUninstall to do both steps.' -ForegroundColor Yellow
        exit 1
    }
    Write-Warning "Uninstalling installed build and reinstalling (app data will be reset)."
    & $adb uninstall $appId 2>&1 | Write-Host
    $retry = & $adb install $apk 2>&1
    $retry | Write-Host
    if (($retry | Out-String) -match 'Success') {
        Write-Host 'Installed successfully after reinstall.' -ForegroundColor Green
        exit 0
    }
    Write-Error 'Reinstall failed. See adb output above.'
    exit 1
}

Write-Error 'Install failed. See adb output above.'
exit 1
