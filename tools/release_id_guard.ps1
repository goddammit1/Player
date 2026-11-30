# Shared package-id checks for the release scripts.
# ASCII-only: Windows PowerShell 5.1 reads .ps1 as ANSI without a BOM.

$script:ExpectedApplicationId = 'io.github.goddammit1.player'
$script:ExpectedReleaseCertificateSha256 = '42c133e78e8eaff393118b639faa9ad9900cfde10c72ae312d1409c64478ee08'

# Reads the real applicationId from build.gradle.kts, ignoring comments.
# A commented-out or documentation line must never satisfy the guard.
function Get-ConfiguredApplicationId {
    param([Parameter(Mandatory = $true)][string]$GradleText)

    $withoutBlocks = [regex]::Replace(
        $GradleText,
        '/\*.*?\*/',
        '',
        [System.Text.RegularExpressions.RegexOptions]::Singleline
    )
    $withoutComments = [regex]::Replace($withoutBlocks, '(?m)//.*$', '')
    $match = [regex]::Match($withoutComments, '(?m)^\s*applicationId\s*=\s*"([^"]+)"')
    if ($match.Success) { return $match.Groups[1].Value }
    return $null
}

# Package ids are case-sensitive: io.github...Player is a different app.
function Test-ExpectedApplicationId {
    param([string]$Actual)
    return ($Actual -ceq $script:ExpectedApplicationId)
}

# Reads the package id from the built APK manifest, not from the source file.
function Get-ApkApplicationId {
    param(
        [Parameter(Mandatory = $true)][string]$Aapt,
        [Parameter(Mandatory = $true)][string]$Apk
    )

    $badging = & $Aapt dump badging $Apk 2>&1
    if ($LASTEXITCODE -ne 0) { return $null }
    $match = [regex]::Match(($badging | Out-String), "package: name='([^']+)'")
    if ($match.Success) { return $match.Groups[1].Value }
    return $null
}

# Runs apksigner and captures its exit code explicitly. PowerShell 7 does
# not turn a native non-zero exit into a terminating error by itself, and a
# piped Select-String would hide it.
function Get-ApkSignerInfo {
    param(
        [Parameter(Mandatory = $true)][string]$Apksigner,
        [Parameter(Mandatory = $true)][string]$Apk
    )

    # Windows PowerShell 5.1 turns native stderr into a terminating error
    # when ErrorActionPreference is Stop. Keep this call non-terminating so
    # the exit code can be inspected; callers still fail on Ok=false.
    $previousEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $Apksigner verify --print-certs $Apk 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousEap
    }
    $text = ($output | Out-String)
    $digest = $null
    $match = [regex]::Match($text, 'certificate SHA-256 digest:\s*([0-9A-Fa-f:]+)')
    if ($match.Success) {
        $digest = $match.Groups[1].Value.Replace(':', '').ToLowerInvariant()
    }
    return [pscustomobject]@{
        Ok = ($exitCode -eq 0)
        ExitCode = $exitCode
        Sha256 = $digest
        Output = $text
    }
}

function Test-ExpectedReleaseCertificate {
    param([string]$Sha256)
    return ($Sha256 -ceq $script:ExpectedReleaseCertificateSha256)
}

# Locates a build-tools executable, preferring the newest SDK version.
function Find-AndroidBuildTool {
    param([Parameter(Mandatory = $true)][string]$Name)

    $root = Join-Path $env:LOCALAPPDATA 'Android\Sdk\build-tools'
    if (Test-Path $root) {
        $file = Get-ChildItem -Path $root -Filter $Name -Recurse -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending |
            Select-Object -First 1
        if ($file) { return $file.FullName }
    }
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}
