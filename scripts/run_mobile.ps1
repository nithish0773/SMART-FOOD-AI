$ErrorActionPreference = "Stop"

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  SmartFood AI - Mobile Runner" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$MobileDir = Join-Path $RepoRoot "mobile"

# 1. Check backend readiness
Write-Host "[1/4] Checking SmartFood backend readiness..." -ForegroundColor Yellow
try {
    $ready = Invoke-RestMethod -Uri "http://127.0.0.1:8000/api/v1/health/ready" -TimeoutSec 4
    if ($ready.status -ne "ready") {
        throw "Backend returned status '$($ready.status)'."
    }
    Write-Host "      Backend is ready." -ForegroundColor Green
} catch {
    Write-Host "[ERROR] SmartFood backend is not reachable on http://127.0.0.1:8000." -ForegroundColor Red
    Write-Host "        Run START-SMARTFOOD.bat first, then retry RUN-MOBILE.bat." -ForegroundColor Yellow
    exit 1
}

# 2. Detect connected Android device
Write-Host "[2/4] Detecting connected Android device..." -ForegroundColor Yellow
$adbLines = (adb devices 2>$null) | Where-Object { $_ -match "^(\S+)\s+device$" }
$devices = @()
foreach ($ln in $adbLines) {
    if ($ln -match "^(\S+)\s+device$") {
        $devices += $Matches[1]
    }
}
if ($devices.Count -eq 0) {
    Write-Host "[ERROR] No Android device or emulator detected via ADB." -ForegroundColor Red
    Write-Host "        Plug in your phone with USB Debugging enabled, or start an emulator." -ForegroundColor Yellow
    exit 1
}
$targetDevice = ($devices | Where-Object { $_ -notlike "emulator-*" } | Select-Object -First 1)
if (-not $targetDevice) {
    $targetDevice = $devices[0]
}
Write-Host "      Using Android device: $targetDevice" -ForegroundColor Green

# 3. Configure ADB reverse + detect Wi-Fi IP
Write-Host "[3/4] Configuring ADB reverse (tcp:8000 -> tcp:8000)..." -ForegroundColor Yellow
adb -s $targetDevice reverse tcp:8000 tcp:8000 | Out-Null
$apiUrl = "http://127.0.0.1:8000/api/v1"

$wifiIp = (Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object {
        $_.IPAddress -notlike "127.*" -and
        $_.IPAddress -notlike "169.254.*" -and
        $_.InterfaceAlias -notlike "*vEthernet*"
    } |
    Select-Object -First 1 -ExpandProperty IPAddress)
if ($wifiIp) {
    Write-Host "      Wireless/Hotspot URL (for in-app Server URL): http://${wifiIp}:8000/api/v1" -ForegroundColor Cyan
}

# 4. Run Flutter
Write-Host "[4/4] Launching SmartFood AI on $targetDevice..." -ForegroundColor Yellow
Push-Location $MobileDir
try {
    flutter run -d $targetDevice --dart-define=API_BASE_URL=$apiUrl
} finally {
    Pop-Location
}
