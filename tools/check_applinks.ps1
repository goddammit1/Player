# Live Android App Links check for the public share host.
# Verifies the served Digital Asset Links file, optionally the signed APK and
# manifest, and the Google Digital Asset Links view. ASCII-only: Windows
# PowerShell 5.1 reads .ps1 as ANSI without a BOM.
param(
    [string]$BaseUrl = '',
    [string]$Apk = '',
    [switch]$SkipGoogle
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'release_id_guard.ps1')

if ([string]::IsNullOrWhiteSpace($BaseUrl)) {
    $envFile = Join-Path $root 'env.json'
    if (-not (Test-Path $envFile)) {
        Write-Error "env.json not found: $envFile. Pass -BaseUrl or create env.json."
        exit 1
    }
    $config = Get-Content $envFile -Raw | ConvertFrom-Json
    $BaseUrl = [string]$config.SHARE_BASE_URL
}

$base = Get-NormalizedHttpsBaseUrl -Value $BaseUrl
if ([string]::IsNullOrWhiteSpace($base)) {
    Write-Error "Base URL must be a root HTTPS origin: '$BaseUrl'."
    exit 1
}
$hostName = ([System.Uri]$base).Host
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

$url = "$base/.well-known/assetlinks.json"
$response = $null
try {
    $response = Invoke-WebRequest -Uri $url -MaximumRedirection 0 -UseBasicParsing
} catch {
    Write-Host "FAIL  GET $url failed before a response: $($_.Exception.Message)" -ForegroundColor Red
    $script:failures++
}
if ($null -ne $response) {
    Check 'assetlinks returns HTTP 200' ($response.StatusCode -eq 200)
    Check 'assetlinks is JSON' (([string]$response.Headers['Content-Type']).ToLowerInvariant().StartsWith('application/json'))
    Check 'assetlinks has no redirect' ([string]::IsNullOrEmpty([string]$response.Headers['Location']))

    $statements = @($response.Content | ConvertFrom-Json)
    Check 'assetlinks contains exactly one statement' ($statements.Count -eq 1)
    if ($statements.Count -ge 1) {
        $statement = $statements[0]
        $target = $statement.target
        $relations = @($statement.relation)
        Check 'statement allows handle_all_urls' ($relations -contains 'delegate_permission/common.handle_all_urls')
        Check 'statement uses android_app' ($target.namespace -ceq 'android_app')
        Check 'statement lists the release package' ($target.package_name -ceq $script:ExpectedApplicationId)
        $fingerprints = @($target.sha256_cert_fingerprints | ForEach-Object { ([string]$_).Replace(':', '').ToLowerInvariant() })
        Check 'statement lists the release certificate' ($fingerprints -contains $script:ExpectedReleaseCertificateSha256)
    }
}

if (-not [string]::IsNullOrWhiteSpace($Apk)) {
    $apkPath = (Resolve-Path -LiteralPath $Apk -ErrorAction SilentlyContinue)
    if ($null -eq $apkPath) {
        Check "APK exists: $Apk" $false
    } else {
        $apkPath = $apkPath.Path
        $apksigner = Find-AndroidBuildTool -Name 'apksigner.bat'
        $apkanalyzer = Find-ApkAnalyzer
        $aapt = Find-AndroidBuildTool -Name 'aapt.exe'

        if (-not $apksigner -or -not $apkanalyzer -or -not $aapt) {
            Check 'APK tools are installed (aapt, apkanalyzer, apksigner)' $false
        } else {
            $signature = Get-ApkSignerInfo -Apksigner $apksigner -Apk $apkPath
            Check 'APK passes apksigner' ($signature.Ok)
            Check 'APK uses the release certificate' (Test-ExpectedReleaseCertificate -Sha256 $signature.Sha256)
            Check 'APK manifest has the complete App Links filter' (Test-ApkAppLinkManifest -ApkAnalyzer $apkanalyzer -Apk $apkPath -HostName $hostName)
            Check 'APK package id matches the release id' ((Get-ApkApplicationId -Aapt $aapt -Apk $apkPath) -ceq $script:ExpectedApplicationId)

            if ($null -ne $response -and $statements.Count -ge 1) {
                $apkFingerprints = @($statements[0].target.sha256_cert_fingerprints | ForEach-Object { ([string]$_).Replace(':', '').ToLowerInvariant() })
                Check 'APK certificate is the one served by assetlinks' ($apkFingerprints -contains $signature.Sha256)
            }
        }
    }
}

if (-not $SkipGoogle) {
    $source = [System.Uri]::EscapeDataString($base)
    $relation = [System.Uri]::EscapeDataString('delegate_permission/common.handle_all_urls')
    $daoUrl = "https://digitalassetlinks.googleapis.com/v1/statements:list?source.web.site=$source&relation=$relation"
    try {
        $daoResponse = Invoke-WebRequest -Uri $daoUrl -UseBasicParsing
        $dao = $daoResponse.Content | ConvertFrom-Json
        $daoStatements = @($dao.statements)
        $matching = @(
            $daoStatements | Where-Object {
                $_.relation -eq 'delegate_permission/common.handle_all_urls' -and
                $_.target.androidApp.packageName -ceq $script:ExpectedApplicationId -and
                (@($_.target.androidApp.certificate.sha256Fingerprint) | ForEach-Object {
                    ([string]$_).Replace(':', '').ToLowerInvariant()
                }) -contains $script:ExpectedReleaseCertificateSha256
            }
        )
        Check 'Google Digital Asset Links sees the statement' ($matching.Count -ge 1)
        $maxAgeText = [string]$dao.maxAge
        $maxAgeMatch = [regex]::Match($maxAgeText, '^([0-9.]+)')
        Check 'Google statement is still fresh' ($maxAgeMatch.Success -and [double]$maxAgeMatch.Groups[1].Value -gt 0)
    } catch {
        Check "Google Digital Asset Links request ($daoUrl)" $false
    }
}

if ($failures -gt 0) {
    Write-Host "$failures App Links check(s) failed." -ForegroundColor Red
    exit 1
}
Write-Host 'App Links check passed.' -ForegroundColor Green
