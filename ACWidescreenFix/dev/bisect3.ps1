# Dev helper: minimal set of neighbours of DMCR.EXE that makes Windows demand elevation.
# A fresh scratch folder per probe (the shim cache is keyed by path). Links only; junctions removed non-recursively.
param([string]$Src, [string]$Base)
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class CP4 {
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
$script:n = 0
function Probe($names) {
  $script:n++
  $dir = Join-Path $Base ("p{0:D3}" -f $script:n)
  New-Item -ItemType Directory -Path $dir | Out-Null
  $made = @()
  foreach ($nm in @('DMCR.EXE') + $names) {
    $s = Join-Path $Src $nm; $d = Join-Path $dir $nm
    if (Test-Path -LiteralPath $s -PathType Container) { New-Item -ItemType Junction -Path $d -Target $s | Out-Null; $made += , @($d, 1) }
    else { New-Item -ItemType HardLink -Path $d -Target $s | Out-Null; $made += , @($d, 0) }
  }
  $r = [CP4]::Try((Join-Path $dir 'DMCR.EXE'), $dir)
  foreach ($m in $made) { if ($m[1] -eq 1) { [IO.Directory]::Delete($m[0], $false) } else { [IO.File]::Delete($m[0]) } }
  [IO.Directory]::Delete($dir, $false)
  $r
}
$all = @(Get-ChildItem -LiteralPath $Src -Force | Where-Object { $_.Name -notin @('ACWidescreenFix', 'DMCR.EXE') } | ForEach-Object { $_.Name })
"none: " + (Probe @())
"all ($($all.Count)): " + (Probe $all)
$set = [Collections.Generic.List[string]]$all
foreach ($e in $all) {
  $trial = @($set | Where-Object { $_ -ne $e })
  if ((Probe $trial) -eq 740) { [void]$set.Remove($e) }
}
"minimal trigger set: " + ($set -join ', ')
"check minimal: " + (Probe @($set))
