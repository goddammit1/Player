# flutter run s SHARE_BASE_URL/GENIUS_TOKEN iz env.json (--dart-define-from-file).
# Vse dopolnitelnye argumenty probrasyvayutsya v flutter run.
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$envFile = Join-Path $root 'env.json'

if (-not (Test-Path $envFile)) {
    Write-Error "env.json not found: $envFile. Copy env.json.example -> env.json and set SHARE_BASE_URL."
    exit 1
}

$config = Get-Content $envFile -Raw | ConvertFrom-Json
$shareBase = [string]$config.SHARE_BASE_URL
$token = [string]$config.GENIUS_TOKEN
if ([string]::IsNullOrWhiteSpace($shareBase) -and [string]::IsNullOrWhiteSpace($token)) {
    Write-Warning 'SHARE_BASE_URL and GENIUS_TOKEN are empty in env.json - Genius will be skipped.'
}

Push-Location $root
try {
    flutter run --dart-define-from-file=env.json @args
} finally {
    Pop-Location
}
