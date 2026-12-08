# Gives Zoom links back to the handler that owned them before the guard.
$ErrorActionPreference = 'Stop'
$Config = Join-Path $env:APPDATA 'zoom-account-guard\config.json'
$next = if (Test-Path $Config) { (Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json).nextHandler } else { '' }
if (-not $next) { $next = '"' + (Join-Path $env:APPDATA 'Zoom\bin\Zoom.exe') + '" --url="%1"' }

foreach ($s in 'zoommtg', 'zoomus') {
    $k = "HKCU:\Software\Classes\$s\shell\open\command"
    if (Test-Path $k) { Set-ItemProperty $k '(default)' $next }
}
Remove-Item (Join-Path $env:LOCALAPPDATA 'zoom-account-guard') -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Uninstalled. Zoom links go to: $next"
Write-Host "Your config was kept in $Config (delete it if you want)."
