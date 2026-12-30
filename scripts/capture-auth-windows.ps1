param(
  [Parameter(Mandatory=$true)][string]$OutputDirectory,
  [int]$Width = 1080,
  [int]$Height = 752
)
$ErrorActionPreference = 'Stop'
$appPath = (Resolve-Path 'build/windows/x64/runner/Release/hanasand_desktop.exe').Path
$script:CaptureWidth = $Width
$script:CaptureHeight = $Height
function Layout-Y([int]$Value) {
  $baseInset = [Math]::Min(152, [Math]::Max(0, 752 - 600)) * 0.87
  $inset = [Math]::Min(152, [Math]::Max(0, $script:CaptureHeight - 600)) * 0.87
  return [int][Math]::Round($Value + ($script:CaptureHeight - 752 + $inset - $baseInset) / 2.0)
}
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AuthCaptureNative {
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct Point { public int X, Y; }
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct DevMode {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string DeviceName;
    public short SpecVersion, DriverVersion, Size, DriverExtra;
    public int Fields, PositionX, PositionY, DisplayOrientation, DisplayFixedOutput;
    public short Color, Duplex, YResolution, TTOption, Collate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string FormName;
    public short LogPixels;
    public int BitsPerPixel, PelsWidth, PelsHeight, DisplayFlags, DisplayFrequency;
    public int ICMMethod, ICMIntent, MediaType, DitherType, Reserved1, Reserved2;
    public int PanningWidth, PanningHeight;
  }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out Rect rect);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd, out Rect rect);
  [DllImport("user32.dll", SetLastError=true)] public static extern bool MoveWindow(IntPtr hwnd, int x, int y, int w, int h, bool repaint);
  [DllImport("user32.dll", EntryPoint="EnumDisplaySettingsW", ExactSpelling=true, SetLastError=true)] public static extern bool EnumDisplaySettings(IntPtr deviceName, int modeNumber, ref DevMode mode);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int ChangeDisplaySettings(ref DevMode mode, int flags);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll", SetLastError=true)] public static extern bool GetCursorPos(out Point point);
  [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
  [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(Point point);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd, System.Text.StringBuilder name, int max);
  [DllImport("user32.dll", SetLastError=true)] private static extern IntPtr SendMessage(IntPtr hwnd, uint message, UIntPtr wParam, IntPtr lParam);
  public static string Wheel(IntPtr fallback, int x, int y, short delta) {
    var target = WindowFromPoint(new Point { X = x, Y = y });
    if (target == IntPtr.Zero) target = fallback;
    var wParam = new UIntPtr(((uint)(ushort)delta) << 16);
    var lParam = new IntPtr(unchecked((int)(((uint)(ushort)y << 16) | (ushort)x)));
    SendMessage(target, 0x020A, wParam, lParam);
    var className = new System.Text.StringBuilder(128);
    GetClassName(target, className, className.Capacity);
    return target.ToString("X") + ":" + className.ToString();
  }
  public static void Tap(byte key) { keybd_event(key, 0, 0, UIntPtr.Zero); keybd_event(key, 0, 2, UIntPtr.Zero); }
  public static void Click(int x, int y) { SetCursorPos(x, y); mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero); mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero); }
}
'@

function Set-CaptureDisplay {
  $current = [AuthCaptureNative+DevMode]::new()
  $modeSize = [Runtime.InteropServices.Marshal]::SizeOf([type][AuthCaptureNative+DevMode])
  $current.Size = $modeSize
  if (![AuthCaptureNative]::EnumDisplaySettings([IntPtr]::Zero, -1, [ref]$current)) {
    $win32 = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
    throw "Could not read current Windows display mode (DEVMODE size=$modeSize dmSize=$($current.Size) Win32=$win32)"
  }
  $original = $current
  $best = $null
  for ($index = 0; $index -lt 256; $index++) {
    $mode = [AuthCaptureNative+DevMode]::new()
    $mode.Size = $modeSize
    if (![AuthCaptureNative]::EnumDisplaySettings([IntPtr]::Zero, $index, [ref]$mode)) { break }
    if ($mode.PelsWidth -lt ($Width + 80) -or $mode.PelsHeight -lt $Height) { continue }
    if ($null -eq $best -or ($mode.PelsWidth * $mode.PelsHeight) -lt ($best.PelsWidth * $best.PelsHeight)) { $best = $mode }
  }
  if ($null -eq $best) { throw "No supported Windows mode can fit a ${Width}x${Height} capture at y=0 (current $($current.PelsWidth)x$($current.PelsHeight))" }
  if ([AuthCaptureNative]::ChangeDisplaySettings([ref]$best, 4) -ne 0) {
    throw "Could not switch Windows display to $($best.PelsWidth)x$($best.PelsHeight)"
  }
  Start-Sleep -Milliseconds 500
  Write-Host ("DISPLAY_GEOMETRY capture={0}x{1} original={2}x{3}" -f `
    $best.PelsWidth, $best.PelsHeight, $original.PelsWidth, $original.PelsHeight)
  return $original
}

function Restore-CaptureDisplay([AuthCaptureNative+DevMode]$Mode) {
  if ([AuthCaptureNative]::ChangeDisplaySettings([ref]$Mode, 4) -ne 0) { throw 'Could not restore the original Windows display mode' }
}

function Start-Hanasand([string[]]$Arguments = @(), [string]$ReviewRoute = '') {
  $previousRoute = [Environment]::GetEnvironmentVariable('HANASAND_REVIEW_ROUTE', 'Process')
  $previousScrollLog = [Environment]::GetEnvironmentVariable('HANASAND_REVIEW_SCROLL_LOG', 'Process')
  [Environment]::SetEnvironmentVariable('HANASAND_REVIEW_ROUTE', $ReviewRoute, 'Process')
  try {
    $startParameters = @{
      FilePath = $appPath
      WorkingDirectory = (Split-Path $appPath)
      ArgumentList = $Arguments
      PassThru = $true
    }
    if ($ReviewRoute -in @('sidebar-wheel', 'sidebar-help-wheel', 'history-wheel', 'top-help', 'gallery-wheel')) {
      $stdout = Join-Path $OutputDirectory "$ReviewRoute-application.log"
      $stderr = Join-Path $OutputDirectory "$ReviewRoute-application-error.log"
      $timings = Join-Path $OutputDirectory "$ReviewRoute-scroll-timings.log"
      Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath $timings -Force -ErrorAction SilentlyContinue
      [Environment]::SetEnvironmentVariable('HANASAND_REVIEW_SCROLL_LOG', $timings, 'Process')
      $Arguments += "--hanasand-review-scroll-log=`"$timings`""
      $startParameters.ArgumentList = $Arguments
      $startParameters.RedirectStandardOutput = $stdout
      $startParameters.RedirectStandardError = $stderr
    }
    $p = Start-Process @startParameters
  } finally {
    [Environment]::SetEnvironmentVariable('HANASAND_REVIEW_ROUTE', $previousRoute, 'Process')
    [Environment]::SetEnvironmentVariable('HANASAND_REVIEW_SCROLL_LOG', $previousScrollLog, 'Process')
  }
  $deadline = [DateTime]::UtcNow.AddSeconds(35)
  do {
    Start-Sleep -Milliseconds 200
    $p.Refresh()
    if ($p.HasExited) { throw "Desktop exited during launch ($($p.ExitCode))" }
    if ($p.MainWindowHandle -ne [IntPtr]::Zero -and $p.Responding) { break }
    if ([DateTime]::UtcNow -ge $deadline) { throw 'Desktop window did not appear' }
  } while ($true)
  $moved = [AuthCaptureNative]::MoveWindow($p.MainWindowHandle, 40, 0, $Width, $Height, $true)
  if (!$moved) { throw "MoveWindow failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
  $windowRect = [AuthCaptureNative+Rect]::new()
  $clientRect = [AuthCaptureNative+Rect]::new()
  if (![AuthCaptureNative]::GetWindowRect($p.MainWindowHandle, [ref]$windowRect) -or
      ![AuthCaptureNative]::GetClientRect($p.MainWindowHandle, [ref]$clientRect)) {
    throw 'Could not inspect Hanasand window geometry after MoveWindow'
  }
  Write-Host ("WINDOW_GEOMETRY outer={0}x{1}+{2}+{3} client={4}x{5}" -f `
    ($windowRect.Right - $windowRect.Left), ($windowRect.Bottom - $windowRect.Top),
    $windowRect.Left, $windowRect.Top,
    ($clientRect.Right - $clientRect.Left), ($clientRect.Bottom - $clientRect.Top))
  [AuthCaptureNative]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
  Start-Sleep -Seconds 1
  return $p
}

function Save-Window([System.Diagnostics.Process]$Process, [string]$Name) {
  # Keep transient hover tooltips and pointer highlights out of the captured
  # application state. The review window begins at x=40 on the virtual display.
  [AuthCaptureNative]::SetCursorPos(0, 0) | Out-Null
  Start-Sleep -Milliseconds 700
  $rect = [AuthCaptureNative+Rect]::new()
  if (![AuthCaptureNative]::GetWindowRect($Process.MainWindowHandle, [ref]$rect)) { throw 'Could not read Hanasand window bounds' }
  $width = $rect.Right - $rect.Left
  $height = $rect.Bottom - $rect.Top
  $client = [AuthCaptureNative+Rect]::new()
  if (![AuthCaptureNative]::GetClientRect($Process.MainWindowHandle, [ref]$client)) { throw 'Could not read Hanasand client bounds' }
  Write-Host ("CAPTURE_GEOMETRY state={0} outer={1}x{2}+{3}+{4} client={5}x{6}" -f `
    $Name, $width, $height, $rect.Left, $rect.Top,
    ($client.Right - $client.Left), ($client.Bottom - $client.Top))
  if ($width -ne $script:CaptureWidth -or $height -ne $script:CaptureHeight) { throw "Unexpected Hanasand window size ${width}x${height}; expected $($script:CaptureWidth)x$($script:CaptureHeight)" }
  $bitmap = [System.Drawing.Bitmap]::new($width, $height)
  try {
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try { $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bitmap.Size) } finally { $graphics.Dispose() }
    $bitmap.Save((Join-Path $OutputDirectory "$Name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
  } finally { $bitmap.Dispose() }
}

function Stop-Hanasand([System.Diagnostics.Process]$Process) {
  if (!$Process.HasExited) { $Process.Kill(); $Process.WaitForExit(10000) | Out-Null }
  $Process.Dispose()
}

function Test-LanguagePopup([string]$Baseline, [string]$Popup) {
  $before = [System.Drawing.Bitmap]::new($Baseline)
  $after = [System.Drawing.Bitmap]::new($Popup)
  try {
    $changed = 0
    $left = [int]($script:CaptureWidth / 2 - 110)
    $top = Layout-Y 550
    $bottom = Layout-Y 690
    for ($y = $top; $y -lt $bottom; $y++) {
      for ($x = $left; $x -lt ($left + 220); $x++) {
        $a = $before.GetPixel($x, $y); $b = $after.GetPixel($x, $y)
        if ([Math]::Abs($a.R - $b.R) + [Math]::Abs($a.G - $b.G) + [Math]::Abs($a.B - $b.B) -gt 24) { $changed++ }
      }
    }
    if ($changed -le 500) { throw "Language popup did not visibly open (changed pixels: $changed)" }
    Write-Host "LANGUAGE_POPUP_CHANGED_PIXELS=$changed"
  } finally { $before.Dispose(); $after.Dispose() }
}

function Test-DistinctState([string]$Baseline, [string]$Candidate, [string]$State) {
  $before = [System.Drawing.Bitmap]::new($Baseline)
  $after = [System.Drawing.Bitmap]::new($Candidate)
  try {
    if ($before.Size -ne $after.Size) { throw "$State capture has a different window size" }
    # Sample a regular 4×4 grid. PowerShell's per-pixel GetPixel loop over every
    # 1.4M-pixel frame makes the two-viewport matrix scale poorly. These route
    # transitions alter large regions; a 16× estimate retains the existing
    # 1,000-pixel minimum while keeping each check bounded.
    $changedSamples = 0
    for ($y = 0; $y -lt $before.Height; $y += 4) {
      for ($x = 0; $x -lt $before.Width; $x += 4) {
        $a = $before.GetPixel($x, $y); $b = $after.GetPixel($x, $y)
        if ([Math]::Abs($a.R - $b.R) + [Math]::Abs($a.G - $b.G) + [Math]::Abs($a.B - $b.B) -gt 24) { $changedSamples++ }
      }
    }
    $estimatedChangedPixels = $changedSamples * 16
    if ($estimatedChangedPixels -le 1000) { throw "$State capture did not visibly differ from sign-in (estimated changed pixels: $estimatedChangedPixels)" }
    Write-Host ("AUTH_STATE_CHANGED_PIXELS state={0} estimatedPixels={1} sampled={2}" -f $State, $estimatedChangedPixels, $changedSamples)
  } finally { $before.Dispose(); $after.Dispose() }
}

function Send-Wheel([System.Diagnostics.Process]$Process, [int]$X, [int]$Y, [int]$Delta = -120, [int]$Count = 12) {
  $rect = [AuthCaptureNative+Rect]::new()
  if (![AuthCaptureNative]::GetWindowRect($Process.MainWindowHandle, [ref]$rect)) { throw 'Could not read window bounds for wheel input' }
  [AuthCaptureNative]::SetForegroundWindow($Process.MainWindowHandle) | Out-Null
  $targetX = $rect.Left + $X
  $targetY = $rect.Top + $Y
  if (![AuthCaptureNative]::SetCursorPos($targetX, $targetY)) {
    throw "Could not move pointer to wheel target: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
  }
  Start-Sleep -Milliseconds 120
  $cursor = [AuthCaptureNative+Point]::new()
  if (![AuthCaptureNative]::GetCursorPos([ref]$cursor) -or
      $cursor.X -ne $targetX -or $cursor.Y -ne $targetY) {
    throw "Wheel pointer missed target: expected ${targetX},${targetY}; got $($cursor.X),$($cursor.Y)"
  }
  Write-Host ("NATIVE_WHEEL_TARGET screen={0},{1} window={2}" -f $cursor.X, $cursor.Y, $Process.MainWindowHandle)
  $wheelTarget = ''
  for ($index = 0; $index -lt $Count; $index++) {
    $wheelTarget = [AuthCaptureNative]::Wheel($Process.MainWindowHandle, $cursor.X, $cursor.Y, [int16]$Delta)
    Start-Sleep -Milliseconds 25
  }
  Write-Host ("NATIVE_WHEEL_DELIVERY target={0}" -f $wheelTarget)
  Start-Sleep -Milliseconds 1500
}

function Test-RegionChanged([string]$Baseline, [string]$Candidate, [string]$State, [int]$Left, [int]$Top, [int]$RegionWidth, [int]$RegionHeight) {
  $before = [System.Drawing.Bitmap]::new($Baseline)
  $after = [System.Drawing.Bitmap]::new($Candidate)
  try {
    $changedSamples = 0
    for ($y = $Top; $y -lt ($Top + $RegionHeight); $y += 4) {
      for ($x = $Left; $x -lt ($Left + $RegionWidth); $x += 4) {
        $a = $before.GetPixel($x, $y); $b = $after.GetPixel($x, $y)
        if ([Math]::Abs($a.R - $b.R) + [Math]::Abs($a.G - $b.G) + [Math]::Abs($a.B - $b.B) -gt 24) { $changedSamples++ }
      }
    }
    $estimatedChangedPixels = $changedSamples * 16
    if ($estimatedChangedPixels -le 500) { throw "$State wheel input did not visibly move the expected region (estimated changed pixels: $estimatedChangedPixels)" }
    Write-Host ("NATIVE_WHEEL_SCROLL_PASS state={0} estimatedChangedPixels={1}" -f $State, $estimatedChangedPixels)
  } finally { $before.Dispose(); $after.Dispose() }
}

function Write-ScrollTimings([string]$Route, [string]$State) {
  $log = Join-Path $OutputDirectory "$Route-scroll-timings.log"
  $timing = Get-Content -LiteralPath $log | Where-Object { $_ -like '*VISUAL_SCROLL_FRAME_TIMINGS *' } | Select-Object -Last 1
  if (!$timing) { throw "Scroll timing probe did not record frames for $State ($log)" }
  if ($timing -notmatch 'frames=[1-9][0-9]*') { throw "Scroll timing probe saw no rendered frames for ${State}: $timing" }
  Write-Host "NATIVE_$($State.ToUpperInvariant().Replace('-', '_')) $timing"
}

$originalDisplay = Set-CaptureDisplay
try {
  $process = Start-Hanasand
  try {
    Save-Window $process 'sign-in'
    $rect = [AuthCaptureNative+Rect]::new()
    if (![AuthCaptureNative]::GetWindowRect($process.MainWindowHandle, [ref]$rect)) { throw 'Could not read window origin for language menu' }
    [AuthCaptureNative]::Click($rect.Left + [int]($Width / 2), $rect.Top + (Layout-Y 692))
    Start-Sleep -Milliseconds 350
    Save-Window $process 'language-menu'
    Test-LanguagePopup (Join-Path $OutputDirectory 'sign-in.png') (Join-Path $OutputDirectory 'language-menu.png')
    [AuthCaptureNative]::Tap(0x1B)
    Start-Sleep -Milliseconds 150
    [AuthCaptureNative]::Click($rect.Left + [int]($Width / 2), $rect.Top + (Layout-Y 323))
    # Username is initially focused; two tabs reach Sign in. Empty-form validation
    # is local and does not submit an authentication request.
    [AuthCaptureNative]::Tap(0x09)
    [AuthCaptureNative]::Tap(0x09)
    [AuthCaptureNative]::Tap(0x0D)
    Start-Sleep -Milliseconds 500
    Save-Window $process 'sign-in-empty-error'
  } finally { Stop-Hanasand $process }

  $process = Start-Hanasand
  try {
    $rect = [AuthCaptureNative+Rect]::new()
    if (![AuthCaptureNative]::GetWindowRect($process.MainWindowHandle, [ref]$rect)) { throw 'Could not read window origin for signup' }
    [AuthCaptureNative]::Click($rect.Left + [int]($Width / 2 - 184), $rect.Top + (Layout-Y 614))
    Start-Sleep -Milliseconds 800
    Save-Window $process 'sign-up'
  } finally { Stop-Hanasand $process }

  $process = Start-Hanasand
  try {
    $rect = [AuthCaptureNative+Rect]::new()
    if (![AuthCaptureNative]::GetWindowRect($process.MainWindowHandle, [ref]$rect)) { throw 'Could not read window origin for recovery' }
    [AuthCaptureNative]::Click($rect.Left + [int]($Width / 2 + 184), $rect.Top + (Layout-Y 614))
    Start-Sleep -Milliseconds 800
    Save-Window $process 'recovery-code'
  } finally { Stop-Hanasand $process }

  Test-DistinctState (Join-Path $OutputDirectory 'sign-in.png') (Join-Path $OutputDirectory 'sign-up.png') 'sign-up'
  Test-DistinctState (Join-Path $OutputDirectory 'sign-in.png') (Join-Path $OutputDirectory 'recovery-code.png') 'recovery-code'

  foreach ($state in @(
    'top-chat', 'top-mail', 'top-shared-album', 'top-file-preview', 'top-gallery',
    'gallery-recent', 'gallery-images', 'gallery-favorites', 'gallery-videos', 'gallery-trash', 'gallery-no-matches','gallery-loading',
    'top-infra','top-overview','sidebar-search-empty','sidebar-search-mail', 'top-workspace', 'top-updates', 'top-control', 'top-explore',
    'top-team', 'top-org-settings', 'top-repositories', 'top-projects', 'top-support',
    'top-notes', 'top-documents', 'top-cases', 'top-findings', 'top-logs', 'top-articles', 'top-help',
    'top-activity', 'top-api-reference', 'top-status', 'top-ai-metrics', 'top-rate-limits', 'top-traffic', 'top-traffic-loaded', 'top-settings','top-subscription','subscription-active','subscription-analytics','subscription-weekly',
    'shared-album', 'file-preview', 'help', 'service-status', 'vm-inventory',
    'vm-inventory-scrolled', 'chat-vm-targets', 'chat-vm-targets-scrolled')) {
    $process = Start-Hanasand -Arguments @("--hanasand-review-route=$state") -ReviewRoute $state
    try {
      if ($state -eq 'top-traffic-loaded') {
        Start-Sleep -Milliseconds 1200
      } else {
        Start-Sleep -Milliseconds 700
      }
      Save-Window $process $state
    } finally { Stop-Hanasand $process }
    Test-DistinctState (Join-Path $OutputDirectory 'sign-in.png') (Join-Path $OutputDirectory "$state.png") $state
  }
  $process = Start-Hanasand -Arguments @('--hanasand-review-route=gallery-scrolled') -ReviewRoute 'gallery-scrolled'
  try {
    Start-Sleep -Milliseconds 900
    Save-Window $process 'gallery-scrolled'
  } finally { Stop-Hanasand $process }
  Test-DistinctState (Join-Path $OutputDirectory 'top-gallery.png') (Join-Path $OutputDirectory 'gallery-scrolled.png') 'gallery-auto-pagination'

  foreach ($surface in @('sidebar-wheel', 'sidebar-help-wheel', 'history-wheel')) {
    $process = Start-Hanasand -Arguments @("--hanasand-review-route=$surface") -ReviewRoute $surface
    try {
      Save-Window $process "$surface-before"
      Send-Wheel $process 150 420 -Count 3
      Save-Window $process $surface
      Test-RegionChanged (Join-Path $OutputDirectory "$surface-before.png") (Join-Path $OutputDirectory "$surface.png") $surface 0 90 ([Math]::Min(360, $Width)) ([Math]::Max(1, $Height - 180))
      # Reverse for the warm pass; the first burst may reach the list edge.
      Send-Wheel $process 150 420 -Count 3 -Delta 120
      Save-Window $process "$surface-warm"
      Test-RegionChanged (Join-Path $OutputDirectory "$surface.png") (Join-Path $OutputDirectory "$surface-warm.png") "$surface warm repeat" 0 90 ([Math]::Min(360, $Width)) ([Math]::Max(1, $Height - 180))
      Write-Host "NATIVE_WARM_WHEEL_SCROLL_PASS surface=$surface platform=windows"
      Write-ScrollTimings $surface $surface
    } finally { Stop-Hanasand $process }

  }

  $process = Start-Hanasand -Arguments @('--hanasand-review-route=top-help') -ReviewRoute 'top-help'
  try {
    Save-Window $process 'content-wheel-before'
    Send-Wheel $process ([int]($Width * 2 / 3)) ([int]($Height / 2)) -Count 3
    Save-Window $process 'content-wheel'
    Test-RegionChanged (Join-Path $OutputDirectory 'content-wheel-before.png') (Join-Path $OutputDirectory 'content-wheel.png') 'content-wheel' 360 90 ([Math]::Max(1, $Width - 360)) ([Math]::Max(1, $Height - 180))
    Send-Wheel $process ([int]($Width * 2 / 3)) ([int]($Height / 2)) -Count 3 -Delta 120
    Save-Window $process 'content-wheel-warm'
    Test-RegionChanged (Join-Path $OutputDirectory 'content-wheel.png') (Join-Path $OutputDirectory 'content-wheel-warm.png') 'content-wheel warm repeat' 360 90 ([Math]::Max(1, $Width - 360)) ([Math]::Max(1, $Height - 180))
    Write-Host 'NATIVE_WARM_WHEEL_SCROLL_PASS surface=content platform=windows'
    Write-ScrollTimings 'top-help' 'content-wheel'
  } finally { Stop-Hanasand $process }

  $process = Start-Hanasand -Arguments @('--hanasand-review-route=gallery-wheel') -ReviewRoute 'gallery-wheel'
  try {
    Save-Window $process 'gallery-wheel-before'
    $galleryX = [int]($Width * 2 / 3); $galleryY = [int]($Height / 2)
    $galleryDelta = -120
    Send-Wheel $process $galleryX $galleryY -Delta $galleryDelta -Count 3
    Save-Window $process 'gallery-wheel'
    try {
      Test-RegionChanged (Join-Path $OutputDirectory 'gallery-wheel-before.png') (Join-Path $OutputDirectory 'gallery-wheel.png') 'gallery-wheel' 360 90 ([Math]::Max(1, $Width - 360)) ([Math]::Max(1, $Height - 180))
    } catch {
      # Reverse if the initial offset is already on this platform's wheel edge.
      $galleryDelta = 120
      Send-Wheel $process $galleryX $galleryY -Delta $galleryDelta -Count 3
      Save-Window $process 'gallery-wheel'
      Test-RegionChanged (Join-Path $OutputDirectory 'gallery-wheel-before.png') (Join-Path $OutputDirectory 'gallery-wheel.png') 'gallery-wheel' 360 90 ([Math]::Max(1, $Width - 360)) ([Math]::Max(1, $Height - 180))
    }
    Write-Host ("NATIVE_WHEEL_DIRECTION surface=gallery platform=windows delta={0}" -f $galleryDelta)
    Write-Host 'NATIVE_WHEEL_SCROLL_PASS surface=gallery platform=windows'
    # Reverse the direction that actually moved, so the warm pass stays away
    # from whichever end the first burst reached.
    Send-Wheel $process $galleryX $galleryY -Delta (-$galleryDelta) -Count 3
    Save-Window $process 'gallery-wheel-warm'
    Test-RegionChanged (Join-Path $OutputDirectory 'gallery-wheel.png') (Join-Path $OutputDirectory 'gallery-wheel-warm.png') 'gallery-wheel warm repeat' 360 90 ([Math]::Max(1, $Width - 360)) ([Math]::Max(1, $Height - 180))
    Write-Host 'NATIVE_WARM_WHEEL_SCROLL_PASS surface=gallery platform=windows direction=reverse'
    Write-ScrollTimings 'gallery-wheel' 'gallery-wheel'
  } finally { Stop-Hanasand $process }

  Test-DistinctState (Join-Path $OutputDirectory 'vm-inventory.png') (Join-Path $OutputDirectory 'vm-inventory-scrolled.png') 'vm-inventory-scrolled-from-first-page'
  Test-DistinctState (Join-Path $OutputDirectory 'chat-vm-targets.png') (Join-Path $OutputDirectory 'chat-vm-targets-scrolled.png') 'chat-vm-targets-scrolled-from-first-page'
} finally {
  Restore-CaptureDisplay $originalDisplay
}

@{capture_surface='native application window';logical_window_size=@{width=$Width;height=$Height};states=@('sign-in','language-menu','sign-in-empty-error','sign-up','recovery-code','top-chat','top-mail','top-shared-album','top-file-preview','top-gallery','gallery-scrolled','gallery-recent','gallery-images','gallery-favorites','gallery-videos','gallery-trash','gallery-no-matches','gallery-loading','top-infra','top-overview','sidebar-search-empty','sidebar-search-mail','top-workspace','top-updates','top-control','top-explore','top-team','top-org-settings','top-repositories','top-projects','top-support','top-notes','top-documents','top-cases','top-findings','top-logs','top-articles','top-help','top-activity','top-api-reference','top-status','top-ai-metrics','top-rate-limits','top-traffic','top-traffic-loaded','top-settings','top-subscription','subscription-active','subscription-analytics','subscription-weekly','shared-album','file-preview','help','service-status','sidebar-wheel','sidebar-help-wheel','history-wheel-before','history-wheel','content-wheel','vm-inventory','vm-inventory-scrolled','chat-vm-targets','chat-vm-targets-scrolled');state_notes=@{ 'language-menu'='The Swift signed-out screen has no language popup; the Flutter popup is a user-requested signed-out control.'; 'shared-album'='Empty public album link entry; no token or private media supplied.'; 'file-preview'='Empty public file link entry; no private media supplied.'; 'help'='Actual Help page in the native application, launched with an isolated local visual-review fixture.'; 'service-status'='Public read-only service status view; content may change between captures.'; 'top-ai-metrics'='Authenticated AI Metrics page; local fixture has no model data and no prompt is sent.'; 'top-rate-limits'='Authenticated Rate Limits page; deterministic local response fixture only. Controls are read-only in this candidate.'; 'top-traffic'='Authenticated Traffic overview in its deterministic unloaded visual-review state; production fetches authenticated domains, metrics, and recent records.'; 'top-traffic-loaded'='Authenticated Traffic overview with deterministic local domain, metric, and request-record fixtures; no production data or mutations.'; 'top-overview'='Synthetic local overview data is shared by the Swift and Flutter review fixtures; no account data or live writes are used.'; 'sidebar-wheel'='Native wheel test in the Flutter visual fixture with every sidebar category expanded so the list must overflow; pixel changes are checked only in the sidebar region.'; 'sidebar-help-wheel'='Native wheel input over the navigation sidebar while Help is open; the visual fixture expands every sidebar category to force overflow.'; 'content-wheel'='After native wheel events over the long Help page; the capture is checked in page content.'; 'gallery-scrolled'='Synthetic local photo fixture; scrolling to the older end requests page two automatically without a load-more control.'; 'vm-inventory'='Authenticated VM inventory opening view; deterministic local review fixture only.'; 'vm-inventory-scrolled'='Authenticated VM inventory after scrolling to later rows; deterministic local review fixture only.'; 'chat-vm-targets'='First five VM targets, with power controls disabled in the local review fixture.'; 'chat-vm-targets-scrolled'='The second page of the VM target list, positioned at target six by a deterministic local review fixture; no account or VM was contacted.' }} |
  ConvertTo-Json -Depth 4 | Set-Content -Encoding utf8 (Join-Path $OutputDirectory 'manifest.json')
