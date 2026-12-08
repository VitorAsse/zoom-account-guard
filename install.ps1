# Installs Zoom Account Guard for the current Windows user (no admin needed).
# Run again after Zoom/Fathom/etc. updates if the guard stops appearing.
param([ValidateSet('en','pt')][string]$Language = 'en')
$ErrorActionPreference = 'Stop'

$AppDir  = Join-Path $env:LOCALAPPDATA 'zoom-account-guard'
$DataDir = Join-Path $env:APPDATA 'zoom-account-guard'
$Config  = Join-Path $DataDir 'config.json'
$Schemes = 'zoommtg', 'zoomus'

New-Item -ItemType Directory -Force $AppDir, $DataDir | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'src\*') $AppDir -Force

$ourCmd = 'wscript.exe "' + (Join-Path $AppDir 'launch.vbs') + '" "%1"'

# Remember whoever handled Zoom links before us (Zoom itself, Fathom, ...).
$current = (Get-ItemProperty 'Registry::HKEY_CLASSES_ROOT\zoommtg\shell\open\command' -ErrorAction SilentlyContinue).'(default)'

if (Test-Path $Config) {
    $cfg = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json
} else {
    $cfg = Get-Content (Join-Path $PSScriptRoot 'config.example.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $cfg.language = $Language
    foreach ($a in $cfg.accounts) { $a.domains = @(); $a.meetingIds = @(); $a.email = '' }
}
if ($current -and $current -notmatch 'zoom-account-guard') { $cfg.nextHandler = $current }
if (-not $cfg.nextHandler) {
    $zoom = Join-Path $env:APPDATA 'Zoom\bin\Zoom.exe'
    if (-not (Test-Path $zoom)) { $zoom = 'C:\Program Files\Zoom\bin\Zoom.exe' }
    $cfg.nextHandler = '"' + $zoom + '" --url="%1"'
}
$cfg | ConvertTo-Json -Depth 6 | Set-Content $Config -Encoding UTF8

foreach ($s in $Schemes) {
    $k = "HKCU:\Software\Classes\$s"
    New-Item -Force "$k\shell\open\command" | Out-Null
    Set-ItemProperty $k '(default)' "URL:$s Protocol"
    Set-ItemProperty $k 'URL Protocol' ''
    Set-ItemProperty "$k\shell\open\command" '(default)' $ourCmd
}

Write-Host "Installed. Links now go through the guard, then to:"
Write-Host "  $($cfg.nextHandler)"
Write-Host "Edit your accounts in: $Config"
