# Dev helper: left-button drag from (X1,Y1) to (X2,Y2) in desktop coordinates (box selection)
param([int]$X1, [int]$Y1, [int]$X2, [int]$Y2, [switch]$Middle)
$dn = 2; $up = 4; if ($Middle) { $dn = 0x20; $up = 0x40 }
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Drg {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
}
'@
[void][Drg]::SetProcessDPIAware()
[void][Drg]::SetCursorPos($X1, $Y1); Start-Sleep -Milliseconds 200
[void][Drg]::SetCursorPos($X1 + 1, $Y1); Start-Sleep -Milliseconds 150
[Drg]::mouse_event($dn, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 150
for ($i = 1; $i -le 24; $i++) { [void][Drg]::SetCursorPos([int]($X1 + ($X2 - $X1) * $i / 24), [int]($Y1 + ($Y2 - $Y1) * $i / 24)); Start-Sleep -Milliseconds 40 }
Start-Sleep -Milliseconds 150
[Drg]::mouse_event($up, 0, 0, 0, [UIntPtr]::Zero)
