# Switches the Zoom desktop client to the account with the given e-mail, using the
# profile menu (avatar -> Switch account -> e-mail). Zoom offers no API for this,
# so the menu is found with the built-in Windows OCR. Needs Windows PowerShell 5.1.
# Exit codes: 0 = already active or switched, 2 = in a meeting (skipped), 1 = failed.
param(
    [Parameter(Mandatory)][string]$Email,
    [int]$AvatarOffsetRight = 164,   # avatar position from the window's right edge, at 100% scaling
    [int]$AvatarOffsetTop = 24,
    [switch]$DumpOcr
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes, System.Runtime.WindowsRuntime

Add-Type @'
using System; using System.Runtime.InteropServices;
public static class ZagWin {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
}
'@
[void][ZagWin]::SetProcessDPIAware()

$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
function Wait-Op($op, [type]$t) { $task = $asTask.MakeGenericMethod($t).Invoke($null, @($op)); $task.Wait(); $task.Result }

$ocr = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()

# OCR a screen rectangle; returns lines with screen coordinates.
function Read-Screen([int]$x, [int]$y, [int]$w, [int]$h) {
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size); $g.Dispose()
    $file = Join-Path $env:TEMP 'zag-ocr.png'; $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    $sf = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($file)) ([Windows.Storage.StorageFile])
    $st = Wait-Op ($sf.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $dec = Wait-Op ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($st)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $sb = Wait-Op ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $res = Wait-Op ($ocr.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult])
    $st.Dispose()
    foreach ($l in $res.Lines) {
        $words = @($l.Words); $r = $words[0].BoundingRect; $last = $words[-1].BoundingRect
        [pscustomobject]@{ Text = $l.Text; X = [int]($x + ($r.X + $last.X + $last.Width) / 2); Y = [int]($y + $r.Y + $r.Height / 2) }
    }
}

function Invoke-Click([int]$x, [int]$y) {
    [void][ZagWin]::SetCursorPos($x, $y); Start-Sleep -Milliseconds 120
    [ZagWin]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [ZagWin]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
}
function Send-Escape { [ZagWin]::keybd_event(0x1B, 0, 0, [UIntPtr]::Zero); [ZagWin]::keybd_event(0x1B, 0, 2, [UIntPtr]::Zero) }

# OCR often drops or misreads "@" and dots: compare letters/digits only.
function Get-Norm([string]$s) { ($s.ToLower() -replace '[^a-z0-9]', '') }

$A = [Windows.Automation.AutomationElement]
function Find-ZoomWindow([string]$class) {
    $A::RootElement.FindFirst('Children', (New-Object Windows.Automation.PropertyCondition($A::ClassNameProperty, $class)))
}

# Never switch accounts in the middle of a meeting.
if (Find-ZoomWindow 'ConfMultiTabContentWndClass') { Write-Output 'in-meeting'; exit 2 }

$main = Find-ZoomWindow 'ZPPTMainFrmWndClassEx'
if (-not $main) {
    $zoom = Join-Path $env:APPDATA 'Zoom\bin\Zoom.exe'
    Start-Process $zoom; for ($i = 0; $i -lt 30 -and -not $main; $i++) { Start-Sleep 1; $main = Find-ZoomWindow 'ZPPTMainFrmWndClassEx' }
    if (-not $main) { Write-Output 'zoom-window-not-found'; exit 1 }
    Start-Sleep 3
}
$hwnd = [IntPtr]$main.Current.NativeWindowHandle
if ([ZagWin]::IsIconic($hwnd)) { [void][ZagWin]::ShowWindow($hwnd, 9) }
# Windows only lets a background process take the foreground right after a key event:
# tap Alt first, then retry until Zoom really is in front.
for ($i = 0; $i -lt 10 -and [ZagWin]::GetForegroundWindow() -ne $hwnd; $i++) {
    [ZagWin]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [ZagWin]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    [void][ZagWin]::BringWindowToTop($hwnd); [void][ZagWin]::SetForegroundWindow($hwnd); Start-Sleep -Milliseconds 200
}
if ([ZagWin]::GetForegroundWindow() -ne $hwnd) { Write-Output 'zoom-not-foreground'; exit 1 }
Start-Sleep -Milliseconds 300
$rect = $main.Current.BoundingRectangle
$scale = [ZagWin]::GetDpiForWindow($hwnd) / 96.0; if ($scale -le 0) { $scale = 1 }

$target = Get-Norm $Email
$domain = Get-Norm ($Email -replace '^[^@]*@', '')
$switchLabels = 'alternar conta|trocar de conta|switch account|cambiar cuenta|changer de compte|konto wechseln|cambia account'

function Open-Menu {
    Invoke-Click ([int]($rect.Right - $AvatarOffsetRight * $scale)) ([int]($rect.Top + $AvatarOffsetTop * $scale))
    Start-Sleep -Milliseconds 700
}
# The menu and submenu open to the left of the avatar and can overflow the window.
$scanX = [int][math]::Max(0, $rect.Right - 900 * $scale); $scanW = [int]([math]::Min(1100 * $scale, [System.Windows.Forms.SystemInformation]::VirtualScreen.Width - $scanX))
$scanY = [int]$rect.Top; $scanH = [int](650 * $scale)

for ($attempt = 1; $attempt -le 2; $attempt++) {
    Open-Menu
    $lines = @(Read-Screen $scanX $scanY $scanW $scanH)
    if ($DumpOcr) { $lines | ForEach-Object { '{0},{1} {2}' -f $_.X, $_.Y, $_.Text }; Send-Escape; exit 0 }
    $sw =$lines | Where-Object { $_.Text -match "(?i)$switchLabels" } | Select-Object -First 1
    if (-not $sw) { Send-Escape; Start-Sleep -Milliseconds 400; continue }

    # Header under the name shows the active account (masked, but the domain is readable).
    $header = $lines | Where-Object { $_.Y -lt $sw.Y -and $_.Text -match '@' } | Select-Object -First 1
    if ($header -and ((Get-Norm $header.Text) -like "*$domain*")) { Send-Escape; Write-Output 'already-active'; exit 0 }

    Invoke-Click $sw.X $sw.Y; Start-Sleep -Milliseconds 900
    $lines = @(Read-Screen $scanX $scanY $scanW $scanH)
    $hit = $lines | Where-Object { (Get-Norm $_.Text) -like "*$target*" } | Select-Object -First 1
    if (-not $hit) { Send-Escape; Send-Escape; Write-Output 'account-not-in-menu'; exit 1 }
    Invoke-Click $hit.X $hit.Y
    Start-Sleep -Seconds 4
    Write-Output 'switched'; exit 0
}
Write-Output 'menu-not-found'; exit 1
