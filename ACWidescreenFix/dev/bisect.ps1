# Dev helper: which neighbour of DMCR.EXE makes Windows demand elevation (error 740)?
# Works in a scratch folder with hardlinks/junctions only; junctions are removed with a non-recursive delete.
param([string]$Src, [string]$Tmp)
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class CP2 {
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
if (Test-Path -LiteralPath $Tmp) { throw "scratch folder already exists: $Tmp" }
New-Item -ItemType Directory -Path $Tmp | Out-Null
$exe = Join-Path $Tmp 'DMCR.EXE'
New-Item -ItemType HardLink -Path $exe -Target (Join-Path $Src 'DMCR.EXE') | Out-Null
"alone: " + [CP2]::Try($exe, $Tmp)
foreach ($e in Get-ChildItem -LiteralPath $Src -Force | Where-Object { $_.Name -notin @('ACWidescreenFix', 'DMCR.EXE') }) {
  $dst = Join-Path $Tmp $e.Name
  if ($e.PSIsContainer) { New-Item -ItemType Junction -Path $dst -Target $e.FullName | Out-Null } else { New-Item -ItemType HardLink -Path $dst -Target $e.FullName | Out-Null }
  $r = [CP2]::Try($exe, $Tmp)
  if ($e.PSIsContainer) { [IO.Directory]::Delete($dst, $false) } else { [IO.File]::Delete($dst) }
  if ($r -ne 0) { "TRIGGER: $($e.Name) -> error $r" }
}
[IO.File]::Delete($exe); [IO.Directory]::Delete($Tmp, $false)
"done"
