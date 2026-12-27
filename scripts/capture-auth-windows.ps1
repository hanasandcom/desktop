param([Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
$appPath = (Resolve-Path 'build/windows/x64/runner/Release/hanasand_desktop.exe').Path
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AuthCaptureNative {
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out Rect rect);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd, out Rect rect);
  [DllImport("user32.dll", SetLastError=true)] public static extern bool MoveWindow(IntPtr hwnd, int x, int y, int w, int h, bool repaint);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
  public static void Tap(byte key) { keybd_event(key, 0, 0, UIntPtr.Zero); keybd_event(key, 0, 2, UIntPtr.Zero); }
}
'@

function Start-Hanasand {
  $p = Start-Process -FilePath $appPath -WorkingDirectory (Split-Path $appPath) -PassThru
  $deadline = [DateTime]::UtcNow.AddSeconds(35)
  do {
    Start-Sleep -Milliseconds 200
    $p.Refresh()
    if ($p.HasExited) { throw "Desktop exited during launch ($($p.ExitCode))" }
    if ($p.MainWindowHandle -ne [IntPtr]::Zero -and $p.Responding) { break }
    if ([DateTime]::UtcNow -ge $deadline) { throw 'Desktop window did not appear' }
  } while ($true)
  $moved = [AuthCaptureNative]::MoveWindow($p.MainWindowHandle, 40, 40, 860, 800, $true)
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
  $rect = [AuthCaptureNative+Rect]::new()
  if (![AuthCaptureNative]::GetWindowRect($Process.MainWindowHandle, [ref]$rect)) { throw 'Could not read Hanasand window bounds' }
  $width = $rect.Right - $rect.Left
  $height = $rect.Bottom - $rect.Top
  $client = [AuthCaptureNative+Rect]::new()
  if (![AuthCaptureNative]::GetClientRect($Process.MainWindowHandle, [ref]$client)) { throw 'Could not read Hanasand client bounds' }
  Write-Host ("CAPTURE_GEOMETRY state={0} outer={1}x{2}+{3}+{4} client={5}x{6}" -f `
    $Name, $width, $height, $rect.Left, $rect.Top,
    ($client.Right - $client.Left), ($client.Bottom - $client.Top))
  if ($width -lt 800 -or $height -lt 700) { throw "Unexpected Hanasand window size ${width}x${height}" }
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

$process = Start-Hanasand
try {
  Save-Window $process 'sign-in'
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
  foreach ($key in 1..5) { [AuthCaptureNative]::Tap(0x09); Start-Sleep -Milliseconds 100 }
  [AuthCaptureNative]::Tap(0x0D)
  Start-Sleep -Seconds 1
  Save-Window $process 'sign-up'
} finally { Stop-Hanasand $process }

$process = Start-Hanasand
try {
  foreach ($key in 1..6) { [AuthCaptureNative]::Tap(0x09); Start-Sleep -Milliseconds 100 }
  [AuthCaptureNative]::Tap(0x0D)
  Start-Sleep -Seconds 1
  Save-Window $process 'recovery-code'
} finally { Stop-Hanasand $process }

@{capture_surface='native application window';logical_window_size=@{width=860;height=800};states=@('sign-in','sign-in-empty-error','sign-up','recovery-code')} |
  ConvertTo-Json -Depth 4 | Set-Content -Encoding utf8 (Join-Path $OutputDirectory 'manifest.json')
