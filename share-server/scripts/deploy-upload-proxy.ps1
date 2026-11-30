# Deploy the Yandex Cloud Function upload proxy and route POST /api/p through it.
# The gateway keeps its HTTP integration for health, Genius, pages and snapshot GET;
# only POST /api/p goes through the function, which retries the lossy
# Yandex Cloud -> Cloudflare upload path.
#
# ASCII-only: Windows PowerShell 5.1 reads .ps1 as ANSI without a BOM.
param(
    [string]$GatewayName = 'player-share-gw',
    [string]$FunctionName = 'player-share-upload',
    [string]$ServiceAccountName = 'player-share-upload-sa',
    [string]$WorkerUploadUrl = 'https://player-share-server.player-share-server.workers.dev/api/p',
    [string]$Runtime = 'nodejs22',
    [string]$Memory = '256MB',
    [string]$FunctionTimeout = '28s',
    [string]$GatewayTimeout = '30s'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$specPath = Join-Path $root 'gateway.yaml'
$sourcePath = Join-Path $root 'upload-proxy'

if (-not (Get-Command yc -ErrorAction SilentlyContinue)) {
    Write-Error 'yc is not on PATH. Add the Yandex Cloud CLI bin directory to PATH first.'
    exit 1
}
if (-not (Test-Path $specPath)) {
    Write-Error "Gateway spec not found: $specPath"
    exit 1
}
if (-not (Test-Path (Join-Path $sourcePath 'index.js'))) {
    Write-Error "Function source not found: $sourcePath\index.js"
    exit 1
}

# The gateway variable is the source of truth for the shared secret. It is also
# copied into the function environment; never print it in the console.
$ErrorActionPreference = 'Continue'
$gatewayJson = yc serverless api-gateway get --name $GatewayName --format json 2>$null
$gatewayExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($gatewayExit -ne 0) {
    Write-Error "Cannot read gateway $GatewayName"
    exit $gatewayExit
}
$gateway = $gatewayJson | ConvertFrom-Json
$token = [string]$gateway.variables.gateway_token.string_value
if ([string]::IsNullOrWhiteSpace($token) -or $token -eq 'unset') {
    Write-Error 'gateway_token is not set on the gateway. Set it before deploying the upload proxy.'
    exit 1
}

$ErrorActionPreference = 'Continue'
$saJson = yc iam service-account get --name $ServiceAccountName --format json 2>$null
$saExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($saExit -eq 0) {
    $serviceAccount = $saJson | ConvertFrom-Json
} else {
    $ErrorActionPreference = 'Continue'
    $serviceAccount = yc iam service-account create $ServiceAccountName --description 'Upload proxy for the Player share gateway' --format json 2>$null | ConvertFrom-Json
    $createExit = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($createExit -ne 0 -or -not $serviceAccount.id) {
        Write-Error "Cannot create service account $ServiceAccountName"
        exit 1
    }
}

$ErrorActionPreference = 'Continue'
$fnJson = yc serverless function get --name $FunctionName --format json 2>$null
$fnExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($fnExit -eq 0) {
    $function = $fnJson | ConvertFrom-Json
} else {
    $ErrorActionPreference = 'Continue'
    $function = yc serverless function create $FunctionName --description 'Retrying upload proxy for the Player share gateway' --format json 2>$null | ConvertFrom-Json
    $createExit = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($createExit -ne 0 -or -not $function.id) {
        Write-Error "Cannot create function $FunctionName"
        exit 1
    }
}

$zipPath = Join-Path $env:TEMP ("player-share-upload-" + [guid]::NewGuid().ToString('N') + ".zip")
try {
    Compress-Archive -Path @(
        (Join-Path $sourcePath 'index.js'),
        (Join-Path $sourcePath 'package.json')
    ) -DestinationPath $zipPath -Force
    $environment = "GATEWAY_TOKEN=$token,WORKER_UPLOAD_URL=$WorkerUploadUrl"
    $ErrorActionPreference = 'Continue'
    $versionOutput = yc serverless function version create `
        --function-id $function.id `
        --runtime $Runtime `
        --entrypoint index.handler `
        --memory $Memory `
        --execution-timeout $FunctionTimeout `
        --service-account-id $serviceAccount.id `
        --source-path $zipPath `
        --environment $environment `
        --description 'Retrying upload proxy' 2>&1
    $versionExit = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($versionExit -ne 0) {
        $versionOutput | ForEach-Object { $_.ToString().Replace($token, '<redacted>') } | Select-Object -Last 30
        Write-Error "Cannot create function version (exit $versionExit)"
        exit $versionExit
    }
} finally {
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force -ErrorAction SilentlyContinue }
}

# The gateway invokes the function under this service account. Repeating the
# binding is harmless; ignore "already exists" and similar idempotent errors.
$ErrorActionPreference = 'Continue'
yc serverless function add-access-binding --id $function.id --role functions.functionInvoker --service-account-id $serviceAccount.id 2>&1 | Out-Null
$ErrorActionPreference = 'Stop'

$variables = "gateway_token=$token,upload_function_id=$($function.id),upload_service_account_id=$($serviceAccount.id)"
$ErrorActionPreference = 'Continue'
$gatewayOutput = yc serverless api-gateway update $GatewayName `
    --spec $specPath `
    --variables $variables `
    --execution-timeout $GatewayTimeout `
    --no-logging 2>&1
$gatewayExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($gatewayExit -ne 0) {
    $gatewayOutput | ForEach-Object { $_.ToString().Replace($token, '<redacted>') } | Select-Object -Last 30
    Write-Error "Cannot update gateway $GatewayName (exit $gatewayExit)"
    exit $gatewayExit
}

Write-Host 'Upload proxy deployed.' -ForegroundColor Green
Write-Host ("Function:        {0} ({1})" -f $function.name, $function.id)
Write-Host ("Service account: {0} ({1})" -f $serviceAccount.name, $serviceAccount.id)
Write-Host ("Gateway:         {0}, execution timeout {1}" -f $GatewayName, $GatewayTimeout)
Write-Host ("Route:           POST /api/p -> {0}" -f $FunctionName)
Write-Host 'Secret:          GATEWAY_TOKEN copied from the gateway variable; not printed.'
