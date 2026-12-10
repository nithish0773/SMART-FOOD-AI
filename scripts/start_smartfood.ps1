$ErrorActionPreference = "Stop"

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  SmartFood AI - One-Click Startup" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$BackendWin = Join-Path $RepoRoot "backend"
$EnvFile = Join-Path $BackendWin ".env"
$LogsDir = Join-Path $RepoRoot "logs"
if (-not (Test-Path $LogsDir)) {
    New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null
}
$LogWin = Join-Path $LogsDir "smartfood-backend.log"
$BackendWsl = "/mnt/" + $BackendWin.Substring(0, 1).ToLower() + $BackendWin.Substring(2).Replace("\", "/")
$LogWsl = "/mnt/" + $LogWin.Substring(0, 1).ToLower() + $LogWin.Substring(2).Replace("\", "/")

if (-not (Test-Path $EnvFile)) {
    Write-Host "[ERROR] Missing $EnvFile. Configure database credentials in backend\.env first." -ForegroundColor Red
    exit 1
}

function Show-SanitizedBackendLog {
    param([string]$Path)
    if (Test-Path $Path) {
        Write-Host "--- Recent Backend Log (sanitized) ---" -ForegroundColor DarkGray
        Get-Content $Path -Tail 20 | ForEach-Object {
            $_ -replace '(?i)(password|secret|token|api_key)\s*[:=]\s*\S+', '$1=***'
        } | Write-Host -ForegroundColor DarkGray
        Write-Host "--------------------------------------" -ForegroundColor DarkGray
    }
}

# 1. Start Ubuntu WSL & detect WSL IP
Write-Host "[1/6] Starting Ubuntu WSL..." -ForegroundColor Yellow
wsl -e bash -lc "true" | Out-Null
$wslIpRaw = "$(wsl -e bash -lc 'hostname -I' 2>$null)".Trim()
$wslIp = ($wslIpRaw -split "\s+" | Where-Object { $_ -match "^\d+\.\d+\.\d+\.\d+$" } | Select-Object -First 1)
if (-not $wslIp) {
    Write-Host "[ERROR] Could not detect WSL IP address." -ForegroundColor Red
    exit 1
}
Write-Host "      WSL IP: $wslIp" -ForegroundColor Gray

# 2. Check & start PostgreSQL inside WSL if needed
Write-Host "[2/6] Checking PostgreSQL inside WSL..." -ForegroundColor Yellow
wsl -e bash -lc "service postgresql status >/dev/null 2>&1 || sudo service postgresql start"
if ($LASTEXITCODE -ne 0) {
    Write-Host "[ERROR] Failed to start PostgreSQL inside WSL." -ForegroundColor Red
    exit 1
}

# 3. Verify real backend health in WSL; recover stale processes if port/HTTP is dead
Write-Host "[3/6] Checking SmartFood FastAPI backend in WSL..." -ForegroundColor Yellow
$wslHealthy = $false
$wslProbe = "$(wsl -e bash -lc 'ss -ltn | grep -q :8000 && curl -sf http://127.0.0.1:8000/api/v1/health/ready | grep -q ready && echo READY || echo NOT_READY' 2>$null)".Trim()
if ($wslProbe -eq "READY") {
    $wslHealthy = $true
    $livePid = "$(wsl -e bash -lc 'pgrep -f [u]vicorn | head -n 1 || true')".Trim()
    Write-Host "      Backend already running and healthy in WSL (PID: $livePid)." -ForegroundColor Green
} else {
    $stalePids = "$(wsl -e bash -lc 'pgrep -f [u]vicorn || true')".Trim()
    if ($stalePids) {
        Write-Host "      Detected stale/unhealthy backend process ($stalePids); restarting..." -ForegroundColor DarkYellow
        wsl -e bash -lc 'pkill -f [u]vicorn || true'
        Start-Sleep -Seconds 1
    }

    Write-Host "      Starting uvicorn in WSL (~/.venvs/smartfood-ai)..." -ForegroundColor Gray
    wsl -e bash -lc "cd '$BackendWsl' && setsid -f ~/.venvs/smartfood-ai/bin/python -m uvicorn app.main:app --host 0.0.0.0 --port 8000 >'$LogWsl' 2>&1 </dev/null"

    for ($i = 1; $i -le 15; $i++) {
        $probe = "$(wsl -e bash -lc 'ss -ltn | grep -q :8000 && curl -sf http://127.0.0.1:8000/api/v1/health/ready | grep -q ready && echo READY || true' 2>$null)".Trim()
        if ($probe -eq "READY") {
            $wslHealthy = $true
            break
        }
        Start-Sleep -Seconds 1
    }
    if (-not $wslHealthy) {
        Write-Host "[ERROR] FastAPI backend failed to become ready inside WSL." -ForegroundColor Red
        Show-SanitizedBackendLog -Path $LogWin
        exit 1
    }
    Write-Host "      WSL backend is listening and database-ready." -ForegroundColor Green
}

# 4. Detect laptop Hotspot / Wi-Fi IPv4 address
Write-Host "[4/6] Detecting Wi-Fi / Hotspot IP..." -ForegroundColor Yellow
$ipCandidates = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object {
        $_.IPAddress -notlike "127.*" -and
        $_.IPAddress -notlike "169.254.*" -and
        $_.InterfaceAlias -notlike "*vEthernet*" -and
        $_.InterfaceAlias -notlike "*Loopback*"
    }
$hotspotIp = ($ipCandidates | Where-Object { $_.IPAddress -eq "192.168.137.1" -or $_.InterfaceAlias -like "*Local Area Connection*" } | Select-Object -First 1 -ExpandProperty IPAddress)
$wifiIp = if ($hotspotIp) { $hotspotIp } else { ($ipCandidates | Where-Object { $_.InterfaceAlias -like "*Wi-Fi*" } | Select-Object -First 1 -ExpandProperty IPAddress) }
if (-not $wifiIp) {
    $wifiIp = ($ipCandidates | Select-Object -First 1 -ExpandProperty IPAddress)
}
Write-Host "      Host Wi-Fi/Hotspot IP: $(if ($wifiIp) { $wifiIp } else { 'Not detected (offline/USB mode)' })" -ForegroundColor Gray

# 5. Configure port forwarding & firewall only when needed
Write-Host "[5/6] Configuring port forwarding & firewall (port 8000)..." -ForegroundColor Yellow
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$proxyDump = (netsh interface portproxy show v4tov4 2>$null | Out-String)
$needsProxyUpdate = ($proxyDump -notmatch [regex]::Escape($wslIp)) -or ($wifiIp -and ($proxyDump -notmatch [regex]::Escape($wifiIp)))
$fwExists = [bool](Get-NetFirewallRule -DisplayName "SmartFood-AI-API-8000" -ErrorAction SilentlyContinue)

if ($needsProxyUpdate -or -not $fwExists) {
    $netCmd = @"
netsh interface portproxy delete v4tov4 listenport=8000 listenaddress=127.0.0.1 2>`$null
netsh interface portproxy delete v4tov4 listenport=8000 listenaddress=0.0.0.0 2>`$null
netsh interface portproxy add v4tov4 listenport=8000 listenaddress=127.0.0.1 connectport=8000 connectaddress=$wslIp
netsh interface portproxy add v4tov4 listenport=8000 listenaddress=0.0.0.0 connectport=8000 connectaddress=$wslIp
if ('$wifiIp') {
    netsh interface portproxy delete v4tov4 listenport=8000 listenaddress=$wifiIp 2>`$null
    netsh interface portproxy add v4tov4 listenport=8000 listenaddress=$wifiIp connectport=8000 connectaddress=$wslIp
}
if (-not (Get-NetFirewallRule -DisplayName 'SmartFood-AI-API-8000' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName 'SmartFood-AI-API-8000' -Direction Inbound -Protocol TCP -LocalPort 8000 -Action Allow | Out-Null
}
"@
    if ($isAdmin) {
        Invoke-Expression $netCmd
        Write-Host "      Port forwarding and firewall rule updated." -ForegroundColor Green
    } else {
        Write-Host "      Requesting Administrator permission for portproxy/firewall..." -ForegroundColor Cyan
        try {
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($netCmd))
            $proc = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
            if ($proc.ExitCode -ne 0) {
                Write-Host "[ERROR] Network forwarding setup failed (exit code $($proc.ExitCode))." -ForegroundColor Red
                exit 1
            }
        } catch {
            Write-Host "[ERROR] Elevation failed ($($_.Exception.Message)). Right-click START-SMARTFOOD.bat -> Run as administrator." -ForegroundColor Red
            exit 1
        }
    }
} else {
    Write-Host "      Port forwarding and firewall rule already up to date." -ForegroundColor Green
}

# 6. Verify WSL, Windows localhost, and Wi-Fi API readiness independently
Write-Host "[6/6] Verifying WSL, localhost, and Wi-Fi API readiness..." -ForegroundColor Yellow

$localOk = $false
for ($i = 1; $i -le 10; $i++) {
    try {
        $resp = Invoke-RestMethod -Uri "http://127.0.0.1:8000/api/v1/health/ready" -TimeoutSec 3
        if ($resp.status -eq "ready" -and $resp.database -eq "connected") {
            $localOk = $true
            break
        }
    } catch {
        Start-Sleep -Seconds 1
    }
}
if (-not $localOk) {
    Write-Host "[ERROR] Windows localhost (127.0.0.1:8000) readiness check failed." -ForegroundColor Red
    Show-SanitizedBackendLog -Path $LogWin
    exit 1
}

$wifiOk = $true
if ($wifiIp) {
    $wifiOk = $false
    try {
        $wResp = Invoke-RestMethod -Uri "http://${wifiIp}:8000/api/v1/health/ready" -TimeoutSec 3
        if ($wResp.status -eq "ready" -and $wResp.database -eq "connected") {
            $wifiOk = $true
        }
    } catch {
        $wifiOk = $false
    }
    if (-not $wifiOk) {
        Write-Host "[ERROR] Wi-Fi API readiness check failed at http://${wifiIp}:8000/api/v1/health/ready." -ForegroundColor Red
        exit 1
    }
}

Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "  SMARTFOOD AI READY" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host "  WSL IP        : $wslIp (verified)" -ForegroundColor Gray
Write-Host "  Local API URL : http://127.0.0.1:8000/api/v1 (verified)" -ForegroundColor White
if ($wifiIp) {
    Write-Host "  Mobile API URL: http://${wifiIp}:8000/api/v1 (verified)" -ForegroundColor Cyan
}
Write-Host "  Backend Log   : $LogWin" -ForegroundColor Gray
Write-Host "========================================" -ForegroundColor Green
