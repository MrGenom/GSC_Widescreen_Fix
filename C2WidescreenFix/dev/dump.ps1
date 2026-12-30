# Dev helper: dump a memory range of the running game to a file (analysis only)
param([string]$Out, [string]$From = "0x644000", [string]$To = "0x28e6c00")
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PD {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint acc, bool inh, int pid);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int read);
 public static int Dump(int pid, long from, long to, string path) {
   IntPtr h = OpenProcess(0x0410, false, pid); if (h == IntPtr.Zero) return -1;
   byte[] buf = new byte[to - from]; byte[] page = new byte[0x1000]; int bad = 0, n;
   for (long a = from; a < to; a += 0x1000) { int c = (int)Math.Min(0x1000, to - a); if (ReadProcessMemory(h, (IntPtr)a, page, c, out n)) Array.Copy(page, 0, buf, a - from, c); else bad++; }
   CloseHandle(h); System.IO.File.WriteAllBytes(path, buf); return bad; }
}
'@
$p = Get-Process engine -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { 'DMCR not running'; return }
$bad = [PD]::Dump($p.Id, [Convert]::ToInt64($From, 16), [Convert]::ToInt64($To, 16), $Out)
"dumped $From..$To -> $Out (unreadable pages: $bad)"
