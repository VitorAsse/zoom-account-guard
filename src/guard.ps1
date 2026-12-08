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
            unknown='Which account is this meeting for?'; remember='Remember this meeting'; meeting='Meeting' }
    pt = @{ title='Zoom Account Guard'; known='Esta reuniao e do'; check='Confira se o Zoom esta na conta'; join='Entrar'; cancel='Cancelar';
            unknown='De qual conta e esta reuniao?'; remember='Lembrar desta reuniao'; meeting='Reuniao' }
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
function Show-Known($cfg, $acct, $info, $s) {
    $f = New-Form $s.title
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

function Invoke-Next($cfg, [string]$u) {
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

    # Links without a meeting (e.g. plain "open Zoom") pass straight through.
    if (-not $info.Id) { Invoke-Next $cfg $Uri; exit 0 }

    $acct = Find-Account $cfg $info
    if ($acct) { $ok = Show-Known $cfg $acct $info $s }
    else {
        $acct = Show-Unknown $cfg $info $s
        $ok = [bool]$acct
        if ($ok) { $ok = Show-Known $cfg $acct $info $s }
    }
    if ($ok) { Invoke-Next $cfg $Uri } else { Write-Log 'cancelled' }
} catch {
    Write-Log "error: $_"
    [System.Windows.Forms.MessageBox]::Show("Zoom Account Guard: $_", 'Zoom Account Guard') | Out-Null
}
