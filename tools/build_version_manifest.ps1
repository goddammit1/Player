# Генерирует статический version.json для GitHub Release (INF-03).
#
# Файл кладётся в ассеты релиза рядом с APK/zip. Приложение читает его по
# адресу releases/latest/download/version.json (CDN GitHub, без лимита
# REST API 60 запросов/час на IP) и падает обратно на api.github.com,
# только если манифест недоступен или в нём нет пакета платформы.
#
# Пример:
#   tools\build_version_manifest.ps1 -Version 4.1.0 -NotesPath CHANGELOG.md
#
# Результат: build\version.json.

param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    # Тег релиза; по умолчанию "v<Version>".
    [string]$Tag = '',

    # Человеческое имя релиза; по умолчанию "Player <Version>".
    [string]$Name = '',

    # Текст заметок: либо -Notes "...", либо -NotesPath путь к файлу.
    [string]$Notes = '',
    [string]$NotesPath = '',

    [string]$Repository = 'goddammit1/Player',
    [string]$AndroidAsset = 'app-release.apk',
    [string]$WindowsAsset = 'player-windows-x64.zip',
    [string]$OutFile = ''
)

$ErrorActionPreference = 'Stop'

$cleanVersion = $Version.Trim() -replace '^v', ''
if ([string]::IsNullOrWhiteSpace($cleanVersion)) {
    Write-Error 'Version must not be empty.'
    exit 1
}
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = "v$cleanVersion" }
if ([string]::IsNullOrWhiteSpace($Name)) { $Name = "Player $cleanVersion" }

if (-not [string]::IsNullOrWhiteSpace($NotesPath)) {
    if (-not (Test-Path $NotesPath)) {
        Write-Error "Notes file not found: $NotesPath"
        exit 1
    }
    $Notes = Get-Content -LiteralPath $NotesPath -Raw -Encoding UTF8
}

$root = Split-Path $PSScriptRoot -Parent
if ([string]::IsNullOrWhiteSpace($OutFile)) {
    $OutFile = Join-Path $root 'build\version.json'
}
$outDir = Split-Path $OutFile -Parent
if (-not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}

$downloadBase = "https://github.com/$Repository/releases/download/$Tag"
$pageUrl = "https://github.com/$Repository/releases/tag/$Tag"

$manifest = [ordered]@{
    schema   = 1
    version  = $cleanVersion
    tag      = $Tag
    name     = $Name
    notes    = $Notes
    page_url = $pageUrl
    assets   = [ordered]@{
        android = "$downloadBase/$AndroidAsset"
        windows = "$downloadBase/$WindowsAsset"
    }
}

# ConvertTo-Json в PowerShell 5.1 не умеет -Depth по умолчанию для
# вложенных объектов: глубина 5 с запасом.
$json = $manifest | ConvertTo-Json -Depth 5
[System.IO.File]::WriteAllText(
    $OutFile,
    $json + [Environment]::NewLine,
    (New-Object System.Text.UTF8Encoding($false))
)

Write-Host "version.json written: $OutFile" -ForegroundColor Green
Write-Host "  version: $cleanVersion  tag: $Tag"
Write-Host "  android: $downloadBase/$AndroidAsset"
Write-Host "  windows: $downloadBase/$WindowsAsset"
