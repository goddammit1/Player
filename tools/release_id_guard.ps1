# Shared package-id checks for the release scripts.
# ASCII-only: Windows PowerShell 5.1 reads .ps1 as ANSI without a BOM.

$script:ExpectedApplicationId = 'io.github.goddammit1.player'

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
