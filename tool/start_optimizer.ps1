$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# Stop any existing listener on port 8765.
$existing = Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue
if ($existing) {
    $existing | Select-Object -ExpandProperty OwningProcess -Unique | ForEach-Object {
        Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 300
}

$config = Get-Content (Join-Path $root 'config\supabase.json') -Raw | ConvertFrom-Json
$env:UNI360_SUPABASE_URL = $config.SUPABASE_URL
$env:UNI360_SUPABASE_PUBLISHABLE_KEY = $config.SUPABASE_PUBLISHABLE_KEY

$python = Join-Path $root 'services\cleaning_optimizer\.venv\Scripts\python.exe'
$server = Join-Path $root 'services\cleaning_optimizer\server.py'
& $python $server
