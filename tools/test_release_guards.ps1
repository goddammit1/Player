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

# Integration check: a real APK with the .debug suffix must not pass the
# release package guard. Skipped when the debug APK has not been built.
$debugApk = Join-Path (Split-Path $PSScriptRoot -Parent) 'build\app\outputs\flutter-apk\app-debug.apk'
$aapt = Find-AndroidBuildTool -Name 'aapt.exe'
if ($aapt -and (Test-Path $debugApk)) {
    $debugId = Get-ApkApplicationId -Aapt $aapt -Apk $debugApk
    Check 'built debug APK is rejected for release' (-not (Test-ExpectedApplicationId -Actual $debugId))
} else {
    Write-Host 'SKIP  built debug APK check (aapt or APK missing)' -ForegroundColor Yellow
}

if ($failures -gt 0) {
    Write-Host "$failures release guard check(s) failed." -ForegroundColor Red
    exit 1
}
Write-Host 'All release guard checks passed.' -ForegroundColor Green
