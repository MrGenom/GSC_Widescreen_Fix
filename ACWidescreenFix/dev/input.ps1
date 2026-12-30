# Dev helper: mouse click / key press at desktop coordinates
param([int]$X = -1, [int]$Y = -1, [string]$Key = "", [switch]$Right, [int]$HoldMs = 60)
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Inp {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
}
'@
[void][Inp]::SetProcessDPIAware()
if ($X -ge 0) {
  [void][Inp]::SetCursorPos($X, $Y); Start-Sleep -Milliseconds 150
  [void][Inp]::SetCursorPos($X + 1, $Y); Start-Sleep -Milliseconds 150
  if ($Right) { [Inp]::mouse_event(8, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds $HoldMs; [Inp]::mouse_event(16, 0, 0, 0, [UIntPtr]::Zero) }
  else { [Inp]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds $HoldMs; [Inp]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }
}
if ($Key) {
  $vk = [byte][int]$Key; $sc = [byte][Inp]::MapVirtualKey($vk, 0)
  [Inp]::keybd_event($vk, $sc, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds $HoldMs; [Inp]::keybd_event($vk, $sc, 2, [UIntPtr]::Zero)
}
