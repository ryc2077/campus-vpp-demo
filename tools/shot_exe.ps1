# Launch the built campus-vpp-demo.exe on a Windows runner, wait for the
# overview scene to load, screenshot the real running window, optionally
# click given screen coordinates (scene bar buttons) and screenshot each.
# Usage:
#   .\tools\shot_exe.ps1 -ExePath ".\exe-pkg\campus-vpp-demo.exe" `
#     -OutDir ".\shots" -Clicks "368,700;520,700" -ShotNames "pv;classroom"
param(
  [string]$ExePath,
  [string]$OutDir,
  [string]$Clicks = "",
  [string]$ShotNames = "",
  [string]$ExtraArgs = "",
  [int]$WaitSeconds = 150,
  [int]$AfterClickSeconds = 12,
  [switch]$NoArgs
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class NativeMouse {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, UIntPtr dwExtraInfo);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
}
"@

function Save-Screenshot([string]$Path) {
  $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap($bounds.Width, $bounds.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
  $g.Dispose()
  $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
  # brightness probe: sample a grid to detect an all-black capture
  $sum = 0; $n = 0
  for ($x = 0; $x -lt $bounds.Width; $x += 64) {
    for ($y = 0; $y -lt $bounds.Height; $y += 64) {
      $c = $bmp.GetPixel($x, $y)
      $sum += ($c.R + $c.G + $c.B) / 3; $n++
    }
  }
  $mean = [math]::Round($sum / $n, 1)
  $size = (Get-Item $Path).Length
  Write-Output "SHOT $Path size=$size mean_brightness=$mean screen=$($bounds.Width)x$($bounds.Height)"
  if ($mean -lt 5) { Write-Output "WARN: screenshot looks all black" }
  $bmp.Dispose()
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if (-not (Test-Path $ExePath)) { throw "exe not found: $ExePath" }
$exeArgs = @()
if (-not $NoArgs) { $exeArgs += "--resolution", "1024x720" }
if ($ExtraArgs -ne "") { $exeArgs += $ExtraArgs -split " " }
Write-Output "Launching $ExePath $($exeArgs -join ' ')"
$proc = Start-Process -FilePath $ExePath -ArgumentList $exeArgs -PassThru
Write-Output "PID=$($proc.Id) ProcessName=$($proc.ProcessName)"

# wait for the main window to appear (up to 90s)
$deadline = (Get-Date).AddSeconds(90)
while ($true) {
  $p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
  if (-not $p) { throw "exe exited early" }
  if ($p.MainWindowHandle -ne 0) { break }
  if ((Get-Date) -gt $deadline) { Write-Output "WARN: no main window after 90s, continuing anyway"; break }
  Start-Sleep -Seconds 1
}
$p = Get-Process -Id $proc.Id
Write-Output "MainWindowTitle='$($p.MainWindowTitle)' HasExited=$($p.HasExited)"
# Boot splash check: the engine shows the boot splash while the .pck loads.
# Capture it in the first seconds (it is gone by the 150s overview shot).
for ($t = 0; $t -le 6; $t += 2) {
  Save-Screenshot (Join-Path $OutDir ("00-splash-{0}s.png" -f $t))
  if ($t -lt 6) { Start-Sleep -Seconds 2 }
}
Write-Output "Waiting $WaitSeconds s for the overview scene to load..."
Start-Sleep -Seconds $WaitSeconds
$p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
if (-not $p -or $p.HasExited) { throw "exe exited before screenshot" }
Write-Output "Still running. Title='$($p.MainWindowTitle)'"
Save-Screenshot (Join-Path $OutDir "00-overview.png")

if ($Clicks -ne "") {
  # shots3 (run 48378332798): every click landed on the button (hover/focus
  # outline visible) but no scene ever switched — the press was swallowed,
  # most likely by window activation (first click on an unfocused window).
  # Bring the exe to the foreground first, and click each point twice: the
  # second press is a no-op re-entry if the first already worked.
  $p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
  if ($p -and $p.MainWindowHandle -ne 0) { [NativeMouse]::SetForegroundWindow($p.MainWindowHandle) | Out-Null; Start-Sleep -Milliseconds 500 }
  $points = $Clicks -split ";"
  $names = $ShotNames -split ";"
  for ($i = 0; $i -lt $points.Count; $i++) {
    $xy = $points[$i] -split ","
    $x = [int]$xy[0]; $y = [int]$xy[1]
    $name = if ($i -lt $names.Count -and $names[$i] -ne "") { $names[$i] } else { "shot$($i+1)" }
    Write-Output "Clicking ($x,$y) for $name"
    [NativeMouse]::SetCursorPos($x, $y)
    Start-Sleep -Milliseconds 300
    [NativeMouse]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 150
    [NativeMouse]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    # Only scene-bar buttons (y 660-715) get a second click: re-entering a
    # scene is idempotent, and the first click there can be swallowed by
    # window activation (shots3). Top-bar toggles (e.g. 开始仿真 at y~33)
    # must NOT be double-clicked — that would toggle twice and cancel it.
    if ($y -ge 660 -and $y -le 715) {
      Start-Sleep -Milliseconds 400
      [NativeMouse]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
      Start-Sleep -Milliseconds 150
      [NativeMouse]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    }
    # Release insurance (shots6): the Runner sometimes drops a mouse-up, so
    # a Button stays pressed (blue, stuck) and its `pressed` signal never
    # fires — shots6 lost both 放大图表 and 暴雨 this way. A spare LEFTUP
    # over the same button completes the click if its release was lost, and
    # is a no-op if the release already landed (nothing is pressed then).
    Start-Sleep -Milliseconds 200
    [NativeMouse]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Seconds $AfterClickSeconds
    $p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
    if (-not $p -or $p.HasExited) { Write-Output "WARN: exe exited after click $name"; break }
    Save-Screenshot (Join-Path $OutDir "$name.png")
  }
}

Write-Output "Stopping exe PID $($proc.Id)"
Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
Get-ChildItem $OutDir | Select-Object Name, Length
