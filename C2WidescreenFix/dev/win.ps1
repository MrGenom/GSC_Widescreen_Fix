# Dev helper: show game window state; -Focus brings it to foreground
param([switch]$Focus)
Add-Type @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class W {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out RECT p);
}
'@
[void][W]::SetProcessDPIAware()
$p = Get-Process engine -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { "DMCR not running"; return }
$h = $p.MainWindowHandle
if ($Focus) {
  if ([W]::IsIconic($h)) { [void][W]::ShowWindow($h, 9) }
  [W]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [void][W]::SetForegroundWindow($h); [W]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 700
}
$r = New-Object W+RECT; [void][W]::GetWindowRect($h, [ref]$r)
$c = New-Object W+RECT; [void][W]::GetClientRect($h, [ref]$c)
$fg = [W]::GetForegroundWindow(); $sb = New-Object Text.StringBuilder 200; [void][W]::GetWindowText($fg, $sb, 200)
$fpid = 0; [void][W]::GetWindowThreadProcessId($fg, [ref]$fpid)
$cp = New-Object W+RECT; [void][W]::GetCursorPos([ref]$cp)
"pid $($p.Id) hwnd $h responding $($p.Responding) iconic $([W]::IsIconic($h)) style 0x{0:X} ex 0x{1:X}" -f [W]::GetWindowLong($h, -16), [W]::GetWindowLong($h, -20)
"window rect $($r.L),$($r.T) - $($r.R),$($r.B)  client $($c.R)x$($c.B)"
"foreground: pid $fpid '$($sb.ToString())'  game is foreground: $($fg -eq $h)"
"cursor $($cp.L),$($cp.T)  cpu $([int]$p.TotalProcessorTime.TotalSeconds)s ws $([int]($p.WorkingSet64/1MB))MB"
