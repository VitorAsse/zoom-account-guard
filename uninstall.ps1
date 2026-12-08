# Gives Zoom (and Fathom) links back to the handlers that owned them before the guard.
$ErrorActionPreference = 'Stop'
$Config = Join-Path $env:APPDATA 'zoom-account-guard\config.json'
$cfg = if (Test-Path $Config) { Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json }
$fallback = '"' + (Join-Path $env:APPDATA 'Zoom\bin\Zoom.exe') + '" --url="%1"'

foreach ($s in 'zoommtg', 'zoomus', 'fathom') {
    $k = "HKCU:\Software\Classes\$s\shell\open\command"
    if (-not (Test-Path $k)) { continue }
    if ((Get-ItemProperty $k).'(default)' -notmatch 'zoom-account-guard') { continue }
    $prev = if ($cfg -and $cfg.previousHandlers.$s) { $cfg.previousHandlers.$s } elseif ($cfg -and $cfg.nextHandler) { $cfg.nextHandler } else { $fallback }
    Set-ItemProperty $k '(default)' $prev
    Write-Host "$s -> $prev"
}
Remove-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' 'ZoomAccountGuardWatcher' -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "name='powershell.exe'" | Where-Object { $_.CommandLine -match 'focus-watcher' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Remove-Item (Join-Path $env:LOCALAPPDATA 'zoom-account-guard') -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Uninstalled. Your config was kept in $Config (delete it if you want)."
