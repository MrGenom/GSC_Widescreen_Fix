# Dev helper: list top-level windows of the game process
Add-Type @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class EW {
  public delegate bool Cb(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(Cb cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  public static List<string> List(uint pid) { var res = new List<string>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p != pid) return true;
      var sb = new StringBuilder(128); GetClassName(h, sb, 128); RECT r; GetWindowRect(h, out r);
      res.Add(string.Format("{0,8} {1,-24} vis={2} rect={3},{4}-{5},{6} owner={7} ex=0x{8:X}", h, sb, IsWindowVisible(h), r.L, r.T, r.R, r.B, GetWindow(h, 4), GetWindowLong(h, -20))); return true; }, IntPtr.Zero);
    return res; }
}
'@
$p = Get-Process engine -ErrorAction SilentlyContinue | Select-Object -First 1
if ($p) { [EW]::List([uint32]$p.Id) } else { 'DMCR not running' }
