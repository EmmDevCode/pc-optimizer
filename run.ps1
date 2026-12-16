# emmdevcode PC Optimizer - lanzador
# Uso (en cmd o PowerShell):
#   powershell -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/EmmDevCode/pc-optimizer/main/run.ps1 | iex"
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$url = 'https://raw.githubusercontent.com/EmmDevCode/pc-optimizer/main/Optimizador.ps1'
$dst = Join-Path $env:TEMP 'emmdevcode-optimizer.ps1'
Write-Host ''
Write-Host '  emmdevcode PC Optimizer' -ForegroundColor Magenta
Write-Host '  Descargando la ultima version...' -ForegroundColor Gray
$ProgressPreference = 'SilentlyContinue'
Invoke-WebRequest -Uri "$url`?t=$([DateTime]::UtcNow.Ticks)" -OutFile $dst -UseBasicParsing
Unblock-File -Path $dst
Write-Host '  Abriendo (acepta el permiso de administrador)...' -ForegroundColor Gray
Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dst`""
