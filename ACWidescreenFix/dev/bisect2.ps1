# Dev helper: remove one link at a time from the full replica; report entries whose absence lifts the elevation demand.
param([string]$Src, [string]$Rep)
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class CP3 {
 [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct SI { public int cb; public string r, d, t; public int x, y, xs, ys, xc, yc, fa, fl; public short sw, cb2; public IntPtr r2, i, o, e; }
 [StructLayout(LayoutKind.Sequential)] public struct PI { public IntPtr hp, ht; public int pid, tid; }
 [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool CreateProcessW(string app, string cmd, IntPtr pa, IntPtr ta, bool inh, uint flags, IntPtr env, string dir, ref SI si, out PI pi);
 [DllImport("kernel32.dll")] public static extern bool TerminateProcess(IntPtr h, uint code);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
 public static int Try(string exe, string dir) { SI si = new SI(); si.cb = Marshal.SizeOf(typeof(SI)); PI pi;
   if (!CreateProcessW(exe, null, IntPtr.Zero, IntPtr.Zero, false, 0x4, IntPtr.Zero, dir, ref si, out pi)) return Marshal.GetLastWin32Error();
   TerminateProcess(pi.hp, 0); CloseHandle(pi.ht); CloseHandle(pi.hp); return 0; }
}
'@
$exe = Join-Path $Rep 'DMCR.EXE'
"full replica: " + [CP3]::Try($exe, $Rep)
foreach ($e in Get-ChildItem -LiteralPath $Src -Force | Where-Object { $_.Name -notin @('ACWidescreenFix', 'DMCR.EXE') }) {
  $dst = Join-Path $Rep $e.Name
  $isDir = $e.PSIsContainer
  if (-not (Test-Path -LiteralPath $dst)) { continue }
  if ($isDir) { [IO.Directory]::Delete($dst, $false) } else { [IO.File]::Delete($dst) }
  $r = [CP3]::Try($exe, $Rep)
  if ($isDir) { New-Item -ItemType Junction -Path $dst -Target $e.FullName | Out-Null } else { New-Item -ItemType HardLink -Path $dst -Target $e.FullName | Out-Null }
  if ($r -eq 0) { "REQUIRED: $($e.Name)" }
}
"full replica again: " + [CP3]::Try($exe, $Rep)
