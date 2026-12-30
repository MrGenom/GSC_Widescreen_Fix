# Dev helper: scripted test run of the game. Results go to files so they can be read afterwards:
#   cache\<tag>.log, cache\shots\<name>.png, cache\<tag>.done (written last).
#   runner.ps1 -Tag t1 -Steps "launch 115200; wait 14; key 27; wait 3; shot menu; info; stop"
param([string]$Steps, [string]$Tag = "run", [string]$Root = "")      # -Root: game folder (default: the one this package sits in)
$ErrorActionPreference = 'Continue'
$root = if ($Root) { $Root.TrimEnd('\') } else { Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
$cache = Join-Path (Split-Path -Parent $PSScriptRoot) 'cache'
$log = Join-Path $cache "$Tag.log"; $done = Join-Path $cache "$Tag.done"
Remove-Item $done -ErrorAction SilentlyContinue
"start $(Get-Date -Format HH:mm:ss)" | Set-Content $log
function Log([string]$m) { "$(Get-Date -Format HH:mm:ss) $m" | Add-Content $log }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class RN {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll", CharSet = CharSet.Ansi)] public static extern IntPtr LoadKeyboardLayoutA(string id, uint flags);
  [DllImport("user32.dll")] public static extern bool PostMessageA(IntPtr h, uint msg, IntPtr wp, IntPtr lp);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Ansi)] public static extern IntPtr FindWindowA(string cls, string title);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out RECT p);
  [DllImport("user32.dll")] public static extern int ChangeDisplaySettings(IntPtr dm, int flags);
  [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint acc, bool inh, int pid);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int read);
  [DllImport("kernel32.dll")] public static extern bool WriteProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int written);
  public static bool W32(int pid, long addr, int v) { IntPtr h = OpenProcess(0x0438, false, pid); if (h == IntPtr.Zero) return false; int n; bool ok = WriteProcessMemory(h, (IntPtr)addr, BitConverter.GetBytes(v), 4, out n); CloseHandle(h); return ok; }
  [StructLayout(LayoutKind.Sequential)] public struct MBI { public IntPtr Base, AllocBase; public uint AllocProtect; public IntPtr RegionSize; public uint State, Protect, Type; }
  [DllImport("kernel32.dll")] public static extern int VirtualQueryEx(IntPtr h, IntPtr addr, out MBI m, int len);
  // finds objects by their first dword (vtable pointer) in private read/write memory; returns text lines
  public static string FindObj(int pid, uint vt, int ndw, int max) { IntPtr h = OpenProcess(0x0410, false, pid); if (h == IntPtr.Zero) return "open failed"; var sb = new StringBuilder(); int found = 0; long a = 0x10000; MBI m; int n;
    while (a < 0x7FFE0000 && VirtualQueryEx(h, (IntPtr)a, out m, Marshal.SizeOf(typeof(MBI))) != 0) { long sz = (long)m.RegionSize; if (sz <= 0) break;
      if (m.State == 0x1000 && (m.Protect & 0x04) != 0 && (m.Protect & 0x100) == 0 && sz <= 0x8000000) { byte[] buf = new byte[sz]; if (ReadProcessMemory(h, m.Base, buf, (int)sz, out n)) {
          for (int i = 0; i + 4 * ndw <= n; i += 4) if (BitConverter.ToUInt32(buf, i) == vt) { found++; if (found <= max) { sb.Append(((long)m.Base + i).ToString("X8") + ":"); for (int k = 0; k < ndw; k++) sb.Append(" " + BitConverter.ToUInt32(buf, i + 4 * k).ToString("X")); sb.Append("\n"); } } } }
      a = (long)m.Base + sz; }
    CloseHandle(h); return "found " + found + "\n" + sb.ToString(); }
  static byte[] Rd(IntPtr h, long a, int n) { byte[] b = new byte[n]; int r; ReadProcessMemory(h, (IntPtr)a, b, n, out r); return b; }
  static void Node(IntPtr h, long p, int depth, int maxDepth, StringBuilder sb, int maxKids) {
    byte[] b = Rd(h, p, 0xA4); uint vt = BitConverter.ToUInt32(b, 0);
    int x = BitConverter.ToInt32(b, 0x3E), y = BitConverter.ToInt32(b, 0x42), x1 = BitConverter.ToInt32(b, 0x46), y1 = BitConverter.ToInt32(b, 0x4A);
    uint kids = BitConverter.ToUInt32(b, 0x99); int n = BitConverter.ToInt32(b, 0x9D);
    sb.Append(new string((char)32, depth * 2) + p.ToString("X8") + " vt=" + vt.ToString("X") + " rect=" + x + "," + y + "-" + x1 + "," + y1 + " par=" + BitConverter.ToUInt32(b, 0x58).ToString("X") +
      " al=" + BitConverter.ToInt32(b, 0x61) + BitConverter.ToInt32(b, 0x65) + BitConverter.ToInt32(b, 0x69) + BitConverter.ToInt32(b, 0x6D) + BitConverter.ToInt32(b, 0x71) + BitConverter.ToInt32(b, 0x75) + " kids=" + n + " vis=" + b[0x56] + b[0x57] + "\n");
    if (depth >= maxDepth || n <= 0 || n > 400 || kids == 0) return;
    byte[] arr = Rd(h, kids, 4 * Math.Min(n, maxKids));
    for (int i = 0; i < Math.Min(n, maxKids); i++) { uint c = BitConverter.ToUInt32(arr, 4 * i); if (c != 0) Node(h, c, depth + 1, maxDepth, sb, maxKids); }
  }
  // dialog trees: every object whose vtable is vt, found in RW memory
  public static string DlgTree(int pid, uint vt, int maxDepth, int maxKids) { IntPtr h = OpenProcess(0x0410, false, pid); if (h == IntPtr.Zero) return "open failed"; var sb = new StringBuilder(); long a = 0x10000; MBI m; int n; int found = 0;
    while (a < 0x7FFE0000 && VirtualQueryEx(h, (IntPtr)a, out m, Marshal.SizeOf(typeof(MBI))) != 0) { long sz = (long)m.RegionSize; if (sz <= 0) break;
      if (m.State == 0x1000 && (m.Protect & 0x04) != 0 && (m.Protect & 0x100) == 0 && sz <= 0x8000000) { byte[] buf = new byte[sz]; if (ReadProcessMemory(h, m.Base, buf, (int)sz, out n)) {
          for (int i = 0; i + 4 <= n; i += 4) if (BitConverter.ToUInt32(buf, i) == vt) { found++; if (found <= 40) Node(h, (long)m.Base + i, 0, maxDepth, sb, maxKids); } } }
      a = (long)m.Base + sz; }
    CloseHandle(h); return "found " + found + "\n" + sb.ToString(); }
  // sets x (+0x3E) of every root dialog system (vtable vt, no parent) whose right edge is wantX1; returns count
  public static int PokeRoots(int pid, uint vt, int wantX1, int newX) { IntPtr h = OpenProcess(0x0438, false, pid); if (h == IntPtr.Zero) return -1; long a = 0x10000; MBI m; int n, cnt = 0;
    while (a < 0x7FFE0000 && VirtualQueryEx(h, (IntPtr)a, out m, Marshal.SizeOf(typeof(MBI))) != 0) { long sz = (long)m.RegionSize; if (sz <= 0) break;
      if (m.State == 0x1000 && (m.Protect & 0x04) != 0 && (m.Protect & 0x100) == 0 && sz <= 0x8000000) { byte[] buf = new byte[sz]; if (ReadProcessMemory(h, m.Base, buf, (int)sz, out n)) {
          for (int i = 0; i + 0x60 <= n; i += 4) if (BitConverter.ToUInt32(buf, i) == vt && BitConverter.ToInt32(buf, i + 0x58) == 0 && BitConverter.ToInt32(buf, i + 0x46) == wantX1) { int w; WriteProcessMemory(h, (IntPtr)((long)m.Base + i + 0x3E), BitConverter.GetBytes(newX), 4, out w); cnt++; } } }
      a = (long)m.Base + sz; }
    CloseHandle(h); return cnt; }
  [DllImport("psapi.dll", CharSet = CharSet.Ansi)] public static extern int GetMappedFileNameA(IntPtr h, IntPtr addr, StringBuilder name, int n);
  // address space of a 32-bit process: totals and the largest allocations
  public static string VmMap(int pid, int top) { IntPtr h = OpenProcess(0x0410, false, pid); if (h == IntPtr.Zero) return "open failed"; long a = 0x10000, free = 0, maxFree = 0, res = 0, com = 0, img = 0, map = 0; MBI m;
    var allocs = new System.Collections.Generic.Dictionary<long, long[]>();
    while (a < 0x7FFF0000 && VirtualQueryEx(h, (IntPtr)a, out m, Marshal.SizeOf(typeof(MBI))) != 0) { long sz = (long)m.RegionSize; if (sz <= 0) break; if ((long)m.Base + sz > 0x7FFF0000) sz = 0x7FFF0000 - (long)m.Base;
      if (m.State == 0x10000) { free += sz; if (sz > maxFree) maxFree = sz; }
      else { if (m.State == 0x2000) res += sz; else { com += sz; if (m.Type == 0x1000000) img += sz; if (m.Type == 0x40000) map += sz; }
        long k = (long)m.AllocBase; if (!allocs.ContainsKey(k)) allocs[k] = new long[3]; allocs[k][0] += sz; if (m.State == 0x1000) allocs[k][1] += sz; allocs[k][2] = m.Type; }
      a = (long)m.Base + sz; }
    var sb = new StringBuilder(); sb.AppendFormat("free {0}MB (largest block {1}MB), reserved-only {2}MB, committed {3}MB (images {4}MB, mapped {5}MB)\n", free >> 20, maxFree >> 20, res >> 20, com >> 20, img >> 20, map >> 20);
    var list = new System.Collections.Generic.List<System.Collections.Generic.KeyValuePair<long, long[]>>(allocs); list.Sort((x, y) => y.Value[0].CompareTo(x.Value[0]));
    for (int i = 0; i < top && i < list.Count; i++) { var e = list[i]; var nm = new StringBuilder(260); if (e.Value[2] != 0x20000) GetMappedFileNameA(h, (IntPtr)e.Key, nm, 260); string n = nm.ToString(); int p = n.LastIndexOf((char)92); if (p >= 0) n = n.Substring(p + 1);
      sb.AppendFormat("  {0:X8} {1,5}MB committed {2,5}MB {3} {4}\n", e.Key, e.Value[0] >> 20, e.Value[1] >> 20, e.Value[2] == 0x1000000 ? "image" : e.Value[2] == 0x40000 ? "mapped" : "private", n); }
    CloseHandle(h); return sb.ToString(); }
  public static int I32(int pid, long addr) { IntPtr h = OpenProcess(0x0410, false, pid); if (h == IntPtr.Zero) return int.MinValue; byte[] b = new byte[4]; int n; bool ok = ReadProcessMemory(h, (IntPtr)addr, b, 4, out n); CloseHandle(h); return ok ? BitConverter.ToInt32(b, 0) : int.MinValue; }
  public static bool Dump(int pid, long from, long to, string path) { IntPtr h = OpenProcess(0x0410, false, pid); if (h == IntPtr.Zero) return false; byte[] buf = new byte[to - from]; byte[] pg = new byte[0x10000]; int n;
    for (long a = from; a < to; a += 0x10000) { int c = (int)Math.Min(0x10000, to - a); if (ReadProcessMemory(h, (IntPtr)a, pg, c, out n)) Array.Copy(pg, 0, buf, a - from, c); } CloseHandle(h); System.IO.File.WriteAllBytes(path, buf); return true; }
}
'@
[void][RN]::SetProcessDPIAware()
function Game { Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'engine.exe' -and $_.ExecutablePath -like "$root\*" } | Select-Object -First 1 }
function Shot([string]$name, [string]$crop, [double]$scale) {
  try {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    if ($crop) { $c = $crop.Split(','); $x = [int]$c[0]; $y = [int]$c[1]; $w = [int]$c[2]; $h = [int]$c[3] } else { $x = $b.X; $y = $b.Y; $w = $b.Width; $h = $b.Height }
    $bmp = New-Object System.Drawing.Bitmap $w, $h; $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $w, $h)); $g.Dispose()
    if ($scale -gt 0 -and $scale -ne 1) { $nw = [int]($w * $scale); $nh = [int]($h * $scale); $s = New-Object System.Drawing.Bitmap $nw, $nh; $g2 = [System.Drawing.Graphics]::FromImage($s); $g2.InterpolationMode = 'HighQualityBicubic'; $g2.DrawImage($bmp, 0, 0, $nw, $nh); $g2.Dispose(); $bmp.Dispose(); $bmp = $s }
    $bmp.Save((Join-Path $cache "shots\$name.png"), [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    Log "shot $name desktop=$($b.Width)x$($b.Height) area=${w}x${h}"
  } catch { Log "shot $name FAILED: $($_.Exception.Message)" }
}
foreach ($st in ($Steps -split ';')) {
  $a = @($st.Trim() -split '\s+' | Where-Object { $_ }); if (-not $a.Count) { continue }
  switch ($a[0]) {
    'launch' { if (Game) { Log "ABORT: the game is already running (not started by this script) - nothing was sent to it"; "done $(Get-Date -Format HH:mm:ss)" | Set-Content $done; exit 1 }
               Start-Process ("steam://rungameid/" + $a[1]); $script:Launched = $true; Log "launch $($a[1])" }
    # lang 00000409: asks the foreground window (the game) to switch its keyboard layout, e.g. to US English
    'lang'   { $hkl = [RN]::LoadKeyboardLayoutA($a[1], 1); $ok = [RN]::PostMessageA([RN]::GetForegroundWindow(), 0x50, [IntPtr]::Zero, $hkl); Log "lang $($a[1]): $ok" }
    'wait'   { Start-Sleep -Milliseconds ([int]([double]$a[1] * 1000)) }
    'key'    { $vk = [byte][int]$a[1]; $sc = [byte][RN]::MapVirtualKey($vk, 0); [RN]::keybd_event($vk, $sc, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [RN]::keybd_event($vk, $sc, 2, [UIntPtr]::Zero); Log "key $vk" }
    'move'   { [void][RN]::SetCursorPos([int]$a[1], [int]$a[2]); Start-Sleep -Milliseconds 150; [void][RN]::SetCursorPos([int]$a[1] + 1, [int]$a[2]); Log "move $($a[1]) $($a[2])" }
    'click'  { [void][RN]::SetCursorPos([int]$a[1], [int]$a[2]); Start-Sleep -Milliseconds 150; [void][RN]::SetCursorPos([int]$a[1] + 1, [int]$a[2]); Start-Sleep -Milliseconds 150
               [RN]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 120; [RN]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero); Log "click $($a[1]) $($a[2])" }
    'rclick' { [void][RN]::SetCursorPos([int]$a[1], [int]$a[2]); Start-Sleep -Milliseconds 300; [RN]::mouse_event(8, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 120; [RN]::mouse_event(16, 0, 0, 0, [UIntPtr]::Zero); Log "rclick $($a[1]) $($a[2])" }
    'drag'   { $btn = if ($a.Count -gt 5 -and $a[5] -eq 'm') { @(0x20, 0x40) } else { @(2, 4) }
               [void][RN]::SetCursorPos([int]$a[1], [int]$a[2]); Start-Sleep -Milliseconds 250; [RN]::mouse_event($btn[0], 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 150
               for ($i = 1; $i -le 20; $i++) { [void][RN]::SetCursorPos([int]([int]$a[1] + ([int]$a[3] - [int]$a[1]) * $i / 20), [int]([int]$a[2] + ([int]$a[4] - [int]$a[2]) * $i / 20)); Start-Sleep -Milliseconds 40 }
               Start-Sleep -Milliseconds 150; [RN]::mouse_event($btn[1], 0, 0, 0, [UIntPtr]::Zero); Log "drag $($a[1..4] -join ' ')" }
    'shot'   { Shot $a[1] $(if ($a.Count -gt 2 -and $a[2] -ne '-') { $a[2] } else { '' }) $(if ($a.Count -gt 3) { [double]$a[3] } else { 1.0 }) }
    'focus'  { $g = Game; if ($g) { $p = Get-Process -Id $g.ProcessId; [RN]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [void][RN]::SetForegroundWindow($p.MainWindowHandle); [RN]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero); Log "focus" } }
    'defocus' { $t = [RN]::FindWindowA('Shell_TrayWnd', $null); [RN]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); $ok = [RN]::SetForegroundWindow($t); [RN]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero); Log "defocus ok=$ok" }
    'info'   { $g = Game; if (-not $g) { Log "info: game not running" } else { $p = Get-Process -Id $g.ProcessId; $h = $p.MainWindowHandle; $r = New-Object RN+RECT; [void][RN]::GetWindowRect($h, [ref]$r)
               $fg = [RN]::GetForegroundWindow(); $sb = New-Object Text.StringBuilder 200; [void][RN]::GetWindowText($fg, $sb, 200); $cp = New-Object RN+RECT; [void][RN]::GetCursorPos([ref]$cp)
               $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
               Log ("info: pid {0} hwnd {1} rect {2},{3}-{4},{5} style 0x{6:X} ex 0x{7:X} fg=[{8}] isfg={9} cursor {10},{11} desktop {12}x{13} cpu {14}s ws {15}MB vm {16}MB priv {17}MB" -f $p.Id, $h, $r.L, $r.T, $r.R, $r.B, [RN]::GetWindowLong($h, -16), [RN]::GetWindowLong($h, -20), $sb.ToString(), ($fg -eq $h), $cp.L, $cp.T, $vs.Width, $vs.Height, [int]$p.TotalProcessorTime.TotalSeconds, [int]($p.WorkingSet64 / 1MB), [int]($p.VirtualMemorySize64 / 1MB), [int]($p.PrivateMemorySize64 / 1MB)) } }
    'vmmap'  { $g = Game; if ($g) { Log ("vmmap: " + [RN]::VmMap($g.ProcessId, 14)) } else { Log 'vmmap: game not running' } }
    'mem'    { $g = Game; if ($g) { $v = @(); foreach ($x in $a[1..($a.Count - 1)]) { $n = $x.Split('='); $v += ("{0}={1}" -f $n[0], [RN]::I32($g.ProcessId, [Convert]::ToInt64($n[1], 16))) }; Log ("mem: " + ($v -join ' ')) } else { Log "mem: game not running" } }
    'poke'   { $g = Game; if ($g) { foreach ($x in $a[1..($a.Count - 1)]) { $n = $x.Split('='); $ok = [RN]::W32($g.ProcessId, [Convert]::ToInt64($n[0], 16), [int]$n[1]); Log "poke $x ok=$ok" } } }
    'findobj' { $g = Game; if ($g) { $r = [RN]::FindObj($g.ProcessId, [Convert]::ToUInt32($a[1], 16), [int]$a[2], 12); Log ("findobj $($a[1]): " + $r) } }
    'dlgtree' { $g = Game; if ($g) { $r = [RN]::DlgTree($g.ProcessId, [Convert]::ToUInt32($a[1], 16), [int]$a[2], [int]$a[3]); [IO.File]::WriteAllText((Join-Path $cache "$Tag.tree.txt"), $r); Log "dlgtree written" } }
    'pokeroots' { $g = Game; if ($g) { $c = [RN]::PokeRoots($g.ProcessId, [Convert]::ToUInt32($a[1], 16), [int]$a[2], [int]$a[3]); Log "pokeroots: $c roots" } }
    'dump'   { $g = Game; if ($g) { $ok = [RN]::Dump($g.ProcessId, [Convert]::ToInt64($a[2], 16), [Convert]::ToInt64($a[3], 16), (Join-Path $cache $a[1])); Log "dump $($a[1]) ok=$ok" } }
    'cpu'    { $g = Game; if ($g) { $p = Get-Process -Id $g.ProcessId; $t = $p.TotalProcessorTime.TotalMilliseconds; Start-Sleep -Seconds 5; $p.Refresh(); Log ("cpu: {0} ms of 5000" -f [int]($p.TotalProcessorTime.TotalMilliseconds - $t)) } }
    'stop'   { $g = Game; if ($g -and -not $script:Launched) { Log "stop: the game was not started by this script - left running" } elseif ($g) { Stop-Process -Id $g.ProcessId -Force -ErrorAction SilentlyContinue; Log "stopped game" } else { Log "stop: game not running" }
               # the game switches the desktop mode permanently (flags = 0); a killed game leaves it switched
               Start-Sleep -Milliseconds 800; $rc = [RN]::ChangeDisplaySettings([IntPtr]::Zero, 0); Start-Sleep -Milliseconds 1500
               $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen; Log "display restored rc=$rc" }
    default  { Log "unknown step: $st" }
  }
}
Log "done"; "done" | Set-Content $done
