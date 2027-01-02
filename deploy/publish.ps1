# Builds the browser version and serves it with nginx in Docker.
param(
    [string]$Godot = 'C:\Programs\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe',
    [string]$LanHost = (Get-NetIPConfiguration | Where-Object IPv4DefaultGateway | Select-Object -First 1).IPv4Address.IPAddress
)
$root = Split-Path $PSScriptRoot

New-Item -ItemType Directory -Force "$root\build\web" | Out-Null
New-Item -ItemType File -Force "$root\build\.gdignore" | Out-Null
& $Godot --headless --path $root --export-release Web build/web/index.html
if ($LASTEXITCODE -ne 0) { throw 'Web export failed. Are the 4.7.2 web export templates installed?' }

if (-not $LanHost) { $LanHost = 'localhost' }
$env:LAN_HOST = $LanHost
docker compose -f "$PSScriptRoot\docker-compose.yml" up -d --build
if ($LASTEXITCODE -ne 0) { throw 'Could not start the web server container.' }

Write-Host "This PC:        http://localhost:8060"
Write-Host "Other devices:  https://${LanHost}:8443  (accept the self-signed certificate warning)"
