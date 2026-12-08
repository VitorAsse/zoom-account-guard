# Zoom Account Guard - runs every time a zoommtg:// / zoomus:// link is opened.
# Decides which job/account the meeting belongs to, shows a reminder, then
# hands the link to the handler that was registered before (Zoom, Fathom, ...).
param([string]$Uri)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$DataDir    = Join-Path $env:APPDATA 'zoom-account-guard'
$ConfigPath = Join-Path $DataDir 'config.json'
$LogPath    = Join-Path $DataDir 'guard.log'

function Write-Log([string]$msg) {
    try { Add-Content -Path $LogPath -Value ("{0:s} {1}" -f (Get-Date), $msg) } catch {}
}

$T = @{
    en = @{ title='Zoom Account Guard'; known='This meeting belongs to'; check='Make sure Zoom is signed in as'; join='Join'; cancel='Cancel';
            unknown='Which account is this meeting for?'; remember='Remember this meeting'; meeting='Meeting';
            switching='Switching Zoom to'; switchFailed='could not switch automatically'; inMeeting='you are in a meeting, not switched' }
    pt = @{ title='Zoom Account Guard'; known='Esta reunião é do'; check='Confira se o Zoom está na conta'; join='Entrar'; cancel='Cancelar';
            unknown='De qual conta é esta reunião?'; remember='Lembrar desta reunião'; meeting='Reunião';
            switching='Trocando o Zoom para'; switchFailed='não consegui trocar sozinho'; inMeeting='você está em reunião, não troquei' }
}

function Read-Config {
    if (-not (Test-Path $ConfigPath)) { throw "Config not found: $ConfigPath. Run install.ps1." }
    Get-Content $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Save-Config($cfg) {
    $cfg | ConvertTo-Json -Depth 6 | Set-Content -Path $ConfigPath -Encoding UTF8
}

function Get-MeetingInfo([string]$u) {
    $hostName = if ($u -match '^[a-z]+://([^/?#]+)') { $Matches[1].ToLower() } else { '' }
    $id = if ($u -match '(?i)[?&]confno=(\d+)') { $Matches[1] } elseif ($u -match '/j/(\d+)') { $Matches[1] } else { '' }
    [pscustomobject]@{ Host = $hostName; Id = $id }
}

function Find-Account($cfg, $info) {
    foreach ($a in $cfg.accounts) {
        if ($info.Id -and ($a.meetingIds -contains $info.Id)) { return $a }
    }
    foreach ($a in $cfg.accounts) {
        foreach ($d in @($a.domains)) {
            if ($d -and ($info.Host -eq $d.ToLower() -or $info.Host.EndsWith('.' + $d.ToLower()))) { return $a }
        }
    }
    $null
}

# Calendar lookup: each account may have a private iCal feed (Google Calendar ->
# Settings -> "Secret address in iCal format"). The meeting belongs to the account
# whose calendar contains its ID. Feeds live in calendars.json, next to config.json,
# because the secret URLs are credentials and must not be copied around with the config.
$CalendarsPath = Join-Path $DataDir 'calendars.json'
$CacheDir = Join-Path $env:LOCALAPPDATA 'zoom-account-guard\cache'

function Get-CalendarText([string]$name, [string]$url) {
    New-Item -ItemType Directory -Force $CacheDir | Out-Null
    $file = Join-Path $CacheDir (($name -replace '[^\w-]', '_') + '.ics')
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $url -OutFile $file -UseBasicParsing -TimeoutSec 8
    } catch { Write-Log "calendar ${name}: download failed, using cache ($($_.Exception.Message))" }
    if (Test-Path $file) { Get-Content $file -Raw -Encoding UTF8 }
}

function Find-ByCalendar($cfg, $info) {
    if (-not $info.Id -or -not (Test-Path $CalendarsPath)) { return $null }
    $feeds = Get-Content $CalendarsPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $hits = @()
    foreach ($a in $cfg.accounts) {
        $url = [string]$feeds.($a.name)
        if (-not $url) { continue }
        $text = Get-CalendarText $a.name $url
        if (-not $text) { continue }
        # iCal folds long lines and invites write IDs as "858 9337 5827": compare digits only.
        $flat = ($text -replace "\r?\n[ \t]", '') -replace '[  ]', ''
        if ($flat.Contains($info.Id)) { $hits += $a }
    }
    Write-Log ("calendar match: {0}" -f (($hits | ForEach-Object name) -join ','))
    if ($hits.Count -eq 1) { return $hits[0] }
    $null
}

function New-Form([string]$title) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $title; $f.TopMost = $true; $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.ClientSize = New-Object System.Drawing.Size(520, 230)
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 11)
    $f
}

function New-Label($text, $y, $size, $bold) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.AutoSize = $false; $l.TextAlign = 'MiddleCenter'
    $l.SetBounds(10, $y, 500, [int]($size * 2.4))
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font('Segoe UI', $size, $style)
    $l
}

function New-Button($text, $x, $w, $result) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.SetBounds($x, 170, $w, 42); $b.DialogResult = $result
    $b
}

# Known meeting: big colored reminder, Join / Cancel.
function Show-Known($cfg, $acct, $info, $s, [string]$warning = '') {
    $f = New-Form $s.title
    if ($warning) { $f.Text = "$($s.title) - $warning" }
    $color = try { [System.Drawing.ColorTranslator]::FromHtml($acct.color) } catch { [System.Drawing.Color]::SteelBlue }
    $f.BackColor = $color
    $fore = if ($color.GetBrightness() -gt 0.6) { [System.Drawing.Color]::Black } else { [System.Drawing.Color]::White }
    $f.ForeColor = $fore
    $f.Controls.Add((New-Label $s.known 15 12 $false))
    $f.Controls.Add((New-Label $acct.name 45 24 $true))
    $who = if ($acct.email) { $acct.email } else { $acct.name }
    $f.Controls.Add((New-Label ("{0}: {1}" -f $s.check, $who) 115 10 $false))
    $join = New-Button $s.join 140 140 ([System.Windows.Forms.DialogResult]::OK)
    $join.BackColor = [System.Drawing.Color]::White; $join.ForeColor = [System.Drawing.Color]::Black
    $cancel = New-Button $s.cancel 290 100 ([System.Windows.Forms.DialogResult]::Cancel)
    $cancel.BackColor = [System.Drawing.Color]::White; $cancel.ForeColor = [System.Drawing.Color]::Black
    $f.Controls.AddRange(@($join, $cancel)); $f.AcceptButton = $join; $f.CancelButton = $cancel
    $f.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK
}

# Unknown meeting: one button per account, optional "remember".
function Show-Unknown($cfg, $info, $s) {
    $f = New-Form $s.title
    $f.Controls.Add((New-Label $s.unknown 20 14 $true))
    $idText = if ($info.Id) { "{0} {1}  ({2})" -f $s.meeting, $info.Id, $info.Host } else { $info.Host }
    $f.Controls.Add((New-Label $idText 65 10 $false))
    $chk = New-Object System.Windows.Forms.CheckBox
    $chk.Text = $s.remember; $chk.Checked = [bool]$info.Id; $chk.Enabled = [bool]$info.Id
    $chk.SetBounds(160, 120, 300, 30); $f.Controls.Add($chk)
    $script:picked = $null
    $n = @($cfg.accounts).Count; $w = [int]((500 - 110 - 10 * $n) / [math]::Max($n,1)); $x = 10
    foreach ($a in $cfg.accounts) {
        $b = New-Button $a.name $x $w ([System.Windows.Forms.DialogResult]::OK)
        try { $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml($a.color) } catch {}
        if ($b.BackColor.GetBrightness() -le 0.6) { $b.ForeColor = [System.Drawing.Color]::White }
        $b.Tag = $a; $b.Add_Click({ $script:picked = $this.Tag })
        $f.Controls.Add($b); $x += $w + 10
    }
    $cancel = New-Button $s.cancel 410 100 ([System.Windows.Forms.DialogResult]::Cancel)
    $f.Controls.Add($cancel); $f.CancelButton = $cancel
    if ($f.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK -or -not $script:picked) { return $null }
    if ($chk.Checked -and $info.Id) {
        $script:picked.meetingIds = @(@($script:picked.meetingIds) + $info.Id | Where-Object { $_ } | Select-Object -Unique)
        Save-Config $cfg
    }
    $script:picked
}

# Small always-on-top banner shown while the account is being switched.
function Show-Banner($acct, [string]$text) {
    $f = New-Object System.Windows.Forms.Form
    $f.FormBorderStyle = 'None'; $f.TopMost = $true; $f.ShowInTaskbar = $false; $f.StartPosition = 'Manual'
    $f.Size = New-Object System.Drawing.Size(420, 70)
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $f.Location = New-Object System.Drawing.Point(($wa.Right - 440), ($wa.Bottom - 90))
    try { $f.BackColor = [System.Drawing.ColorTranslator]::FromHtml($acct.color) } catch { $f.BackColor = [System.Drawing.Color]::SteelBlue }
    $l = New-Label $text 0 12 $true; $l.SetBounds(10, 10, 400, 50); $l.ForeColor = [System.Drawing.Color]::White
    $f.Controls.Add($l); $f.Show(); [System.Windows.Forms.Application]::DoEvents()
    $f
}

# Runs switch-zoom-account.ps1 in Windows PowerShell 5.1 (needs WinRT OCR).
function Invoke-Switch($acct) {
    $script = Join-Path $PSScriptRoot 'switch-zoom-account.ps1'
    $out = & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $script -Email $acct.email 2>&1 | Out-String
    $out = $out.Trim(); Write-Log "switch $($acct.email): $out"
    $out
}

function Get-FathomExe {
    $root = Join-Path $env:LOCALAPPDATA 'FathomVideo'
    $app = Get-ChildItem $root -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
        Sort-Object { [version]($_.Name -replace '^app-', '') } -Descending | Select-Object -First 1
    if ($app) { Join-Path $app.FullName 'Fathom.exe' }
}

function Invoke-Next($cfg, [string]$u, $acct = $null) {
    # Account with its own Fathom profile: hand the link to that Fathom instance.
    if ($acct -and $acct.fathomUserDataDir) {
        $exe = Get-FathomExe
        if ($exe) {
            $dir = [Environment]::ExpandEnvironmentVariables([string]$acct.fathomUserDataDir)
            Write-Log "launch fathom profile: $dir"
            Start-Process -FilePath $exe -ArgumentList "--user-data-dir=`"$dir`"", "`"$u`""
            return
        }
    }
    $cmd = [string]$cfg.nextHandler
    if (-not $cmd) { $cmd = '"' + (Join-Path $env:APPDATA 'Zoom\bin\Zoom.exe') + '" --url="%1"' }
    if ($cmd -match '^\s*"([^"]+)"\s*(.*)$') { $exe = $Matches[1]; $argStr = $Matches[2] }
    else { $exe, $argStr = $cmd -split '\s+', 2 }
    $argStr = $argStr.Replace('%1', $u).Replace('%l', $u).Replace('%L', $u)
    Write-Log "launch: $exe"
    Start-Process -FilePath $exe -ArgumentList $argStr
}

try {
    $cfg = Read-Config
    $s = $T[[string]$cfg.language]; if (-not $s) { $s = $T.en }
    $info = Get-MeetingInfo $Uri
    Write-Log ("open host={0} id={1}" -f $info.Host, $info.Id)

    # fathom:// links (start recording from Fathom's calendar/notifications): pick the Fathom.
    if ($Uri -match '^fathom:') {
        $acct = Show-Unknown $cfg ([pscustomobject]@{ Host = 'Fathom'; Id = '' }) $s
        if ($acct) { Invoke-Next $cfg $Uri $acct } else { Write-Log 'cancelled' }
        exit 0
    }

    # Links without a meeting (e.g. plain "open Zoom") pass straight through.
    if (-not $info.Id) { Invoke-Next $cfg $Uri; exit 0 }

    $acct = Find-Account $cfg $info
    if (-not $acct) { $acct = Find-ByCalendar $cfg $info }
    if (-not $acct) { $acct = Show-Unknown $cfg $info $s }
    if (-not $acct) { Write-Log 'cancelled'; exit 0 }

    $ok = $false
    if ($cfg.autoSwitch -and $acct.email) {
        $banner = Show-Banner $acct ("{0} {1}..." -f $s.switching, $acct.name)
        $r = Invoke-Switch $acct
        $banner.Close()
        if ($r -match 'switched|already-active') { $ok = $true }
        elseif ($r -match 'in-meeting') { $ok = Show-Known $cfg $acct $info $s $s.inMeeting }
        else { $ok = Show-Known $cfg $acct $info $s $s.switchFailed }
    } else {
        $ok = Show-Known $cfg $acct $info $s
    }
    if ($ok) { Invoke-Next $cfg $Uri $acct } else { Write-Log 'cancelled' }
} catch {
    Write-Log "error: $_"
    [System.Windows.Forms.MessageBox]::Show("Zoom Account Guard: $_", 'Zoom Account Guard') | Out-Null
}
