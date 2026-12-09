$ErrorActionPreference = "Continue"

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  SmartFood AI - Safe Shutdown" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

# 1. Stop only SmartFood uvicorn inside WSL (preserve PostgreSQL and data)
Write-Host "[1/2] Stopping SmartFood FastAPI backend in WSL..." -ForegroundColor Yellow
$pids = "$(wsl -e bash -lc 'pgrep -f [u]vicorn || true')".Trim()
if ($pids) {
    wsl -e bash -lc 'pkill -f [u]vicorn || true'
    Start-Sleep -Seconds 1
    $remaining = "$(wsl -e bash -lc 'pgrep -f [u]vicorn || true')".Trim()
    if ($remaining) {
        wsl -e bash -lc 'pkill -9 -f [u]vicorn || true'
    }
    Write-Host "      Stopped SmartFood backend (PIDs: $pids)." -ForegroundColor Green
} else {
    Write-Host "      SmartFood backend is not running." -ForegroundColor Gray
}

# 2. Remove SmartFood portproxy rules on port 8000 if elevated (or inform)
Write-Host "[2/2] Cleaning up SmartFood port forwarding rules (port 8000)..." -ForegroundColor Yellow
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$proxyLines = netsh interface portproxy show v4tov4 2>$null | Select-String "\s8000\s"
if ($proxyLines) {
    if ($isAdmin) {
        netsh interface portproxy delete v4tov4 listenport=8000 listenaddress=127.0.0.1 2>$null | Out-Null
        netsh interface portproxy delete v4tov4 listenport=8000 listenaddress=0.0.0.0 2>$null | Out-Null
        foreach ($line in $proxyLines) {
            if ($line.ToString() -match "^\s*(\d+\.\d+\.\d+\.\d+)\s+8000\s+") {
                $addr = $Matches[1]
                netsh interface portproxy delete v4tov4 listenport=8000 listenaddress=$addr 2>$null | Out-Null
            }
        }
        Write-Host "      Removed SmartFood port 8000 forwarding rules." -ForegroundColor Green
    } else {
        Write-Host "      Skipped portproxy cleanup (run as Administrator to remove port 8000 rules)." -ForegroundColor Gray
    }
} else {
    Write-Host "      No SmartFood port 8000 forwarding rules found." -ForegroundColor Gray
}

Write-Host ""
Write-Host "SmartFood AI stopped safely (database preserved)." -ForegroundColor Green
