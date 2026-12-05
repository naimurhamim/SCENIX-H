# SCENIX-H Chrome Launcher (Proxy + Flutter Web)
# Run from inside SCENIX-H directory: .\run_chrome.ps1

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $scriptDir

$portBusy = $false
try {
    $tcp = Test-NetConnection -ComputerName 127.0.0.1 -Port 8787 -WarningAction SilentlyContinue
    $portBusy = $tcp.TcpTestSucceeded
} catch {
    $portBusy = $false
}

$proxyProcess = $null
if (-not $portBusy) {
    Write-Host "[SCENIX-H] Starting BDIX Companion Proxy on http://127.0.0.1:8787 ..." -ForegroundColor Cyan
    $proxyProcess = Start-Process -FilePath "dart" -ArgumentList "run tools/bdix_proxy.dart --port 8787" -PassThru -WindowStyle Minimized
    Start-Sleep -Seconds 2
} else {
    Write-Host "[SCENIX-H] BDIX Companion Proxy already running on port 8787." -ForegroundColor Green
}

try {
    Write-Host "[SCENIX-H] Launching Flutter in Chrome..." -ForegroundColor Cyan
    flutter run -d chrome
} finally {
    if ($null -ne $proxyProcess -and -not $proxyProcess.HasExited) {
        Write-Host "[SCENIX-H] Stopping companion proxy..." -ForegroundColor Yellow
        Stop-Process -Id $proxyProcess.Id -Force -ErrorAction SilentlyContinue
    }
}
