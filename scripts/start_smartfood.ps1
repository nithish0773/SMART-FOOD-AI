$ErrorActionPreference = "Stop"

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  SmartFood AI - One-Click Startup" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$BackendWin = Join-Path $RepoRoot "backend"
$EnvFile = Join-Path $BackendWin ".env"
$BackendWsl = "/mnt/" + $BackendWin.Substring(0, 1).ToLower() + $BackendWin.Substring(2).Replace("\", "/")

if (-not (Test-Path $EnvFile)) {
    Write-Host "[ERROR] Missing $EnvFile. Configure database credentials in backend\.env first." -ForegroundColor Red
    exit 1
}

# 1. Start Ubuntu WSL & detect WSL IP
Write-Host "[1/6] Starting Ubuntu WSL..." -ForegroundColor Yellow
wsl -e bash -lc "true" | Out-Null
$wslIpRaw = (wsl -e bash -lc "hostname -I" 2>$null).Trim()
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

# 3. Start FastAPI backend in WSL if not already running (prevent duplicates)
Write-Host "[3/6] Checking SmartFood FastAPI backend..." -ForegroundColor Yellow
$existingPid = (wsl -e bash -lc "pgrep -f 'uvicorn app.main:app' || true").Trim()
if ($existingPid) {
    Write-Host "      Backend already running in WSL (PID: $existingPid)." -ForegroundColor Green
} else {
    Write-Host "      Starting uvicorn in WSL (~/.venvs/smartfood-ai)..." -ForegroundColor Gray
    wsl -e bash -lc "cd '$BackendWsl' && nohup ~/.venvs/smartfood-ai/bin/python -m uvicorn app.main:app --host 0.0.0.0 --port 8000 >/tmp/smartfood-uvicorn.log 2>&1 </dev/null &"
    Start-Sleep -Seconds 2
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

# 5. Configure port forwarding & firewall (elevate only if rules need updating)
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
    } else {
        Write-Host "      Requesting Administrator permission for portproxy/firewall..." -ForegroundColor Cyan
        try {
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($netCmd))
            $proc = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
            if ($proc.ExitCode -ne 0) {
                Write-Host "[WARN] Network forwarding setup returned exit code $($proc.ExitCode)." -ForegroundColor DarkYellow
            }
        } catch {
            Write-Host "[WARN] Could not elevate automatically ($($_.Exception.Message)). Right-click START-SMARTFOOD.bat -> Run as administrator if Wi-Fi forwarding is needed." -ForegroundColor DarkYellow
        }
    }
} else {
    Write-Host "      Port forwarding and firewall rule already up to date." -ForegroundColor Green
}

# 6. Verify backend & database readiness
Write-Host "[6/6] Verifying backend & database readiness..." -ForegroundColor Yellow
$readyOk = $false
for ($i = 1; $i -le 15; $i++) {
    try {
        $resp = Invoke-RestMethod -Uri "http://127.0.0.1:8000/api/v1/health/ready" -TimeoutSec 3
        if ($resp.status -eq "ready" -and $resp.database -eq "connected") {
            $readyOk = $true
            break
        }
    } catch {
        Start-Sleep -Seconds 1
    }
}

if (-not $readyOk) {
    Write-Host ""
    Write-Host "[ERROR] Backend or database did not become ready in time." -ForegroundColor Red
    Write-Host "        Check WSL log: wsl -e cat /tmp/smartfood-uvicorn.log" -ForegroundColor Gray
    exit 1
}

Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "  SMARTFOOD AI READY" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host "  Local API URL : http://127.0.0.1:8000/api/v1" -ForegroundColor White
if ($wifiIp) {
    Write-Host "  Mobile API URL: http://${wifiIp}:8000/api/v1" -ForegroundColor Cyan
}
Write-Host "  Swagger Docs  : http://127.0.0.1:8000/api/v1/docs" -ForegroundColor Gray
Write-Host "========================================" -ForegroundColor Green
