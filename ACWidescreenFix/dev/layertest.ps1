# Dev helper: which __COMPAT_LAYER value lifts the elevation demand for DMCR.EXE + gw_server.dll?
# Fresh scratch folder per probe; the process is created suspended and terminated at once.
param([string]$Src, [string]$Base)
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class CP5 {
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
$i = 0
foreach ($layer in @('', 'RunAsInvoker', '!RunAsInvoker', '! RunAsInvoker', '~ RunAsInvoker', '#RunAsInvoker', '!', 'RUNASINVOKER', '!RUNASINVOKER')) {
  $i++
  $dir = Join-Path $Base ("L{0:D2}" -f $i); New-Item -ItemType Directory -Path $dir | Out-Null
  $made = @()
  foreach ($nm in 'DMCR.EXE', 'gw_server.dll') { $d = Join-Path $dir $nm; New-Item -ItemType HardLink -Path $d -Target (Join-Path $Src $nm) | Out-Null; $made += $d }
  if ($layer) { $env:__COMPAT_LAYER = $layer } else { Remove-Item Env:__COMPAT_LAYER -ErrorAction SilentlyContinue }
  $r = [CP5]::Try((Join-Path $dir 'DMCR.EXE'), $dir)
  foreach ($m in $made) { [IO.File]::Delete($m) }; [IO.Directory]::Delete($dir, $false)
  "{0,-18} -> {1}" -f "'$layer'", $(if ($r -eq 0) { 'OK, no elevation' } else { "error $r" })
}
