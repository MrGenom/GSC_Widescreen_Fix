# Dev helper: does CreateProcess on an exe demand elevation? The process is created SUSPENDED and terminated at once.
param([string]$Exe)
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class CP {
 [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct SI { public int cb; public string r, d, t; public int x, y, xs, ys, xc, yc, fa, fl; public short sw, cb2; public IntPtr r2, i, o, e; }
 [StructLayout(LayoutKind.Sequential)] public struct PI { public IntPtr hp, ht; public int pid, tid; }
 [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool CreateProcessW(string app, string cmd, IntPtr pa, IntPtr ta, bool inh, uint flags, IntPtr env, string dir, ref SI si, out PI pi);
 [DllImport("kernel32.dll")] public static extern bool TerminateProcess(IntPtr h, uint code);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
 public static string Try(string exe, string dir) { SI si = new SI(); si.cb = Marshal.SizeOf(typeof(SI)); PI pi;
   if (!CreateProcessW(exe, null, IntPtr.Zero, IntPtr.Zero, false, 0x4 /*CREATE_SUSPENDED*/, IntPtr.Zero, dir, ref si, out pi)) return "FAILED, error " + Marshal.GetLastWin32Error();
   TerminateProcess(pi.hp, 0); CloseHandle(pi.ht); CloseHandle(pi.hp); return "OK (no elevation needed), suspended pid " + pi.pid + " terminated"; }
}
'@
$dir = Split-Path -Parent $Exe
"plain:        " + [CP]::Try($Exe, $dir)
$env:__COMPAT_LAYER = 'RunAsInvoker'
"RunAsInvoker: " + [CP]::Try($Exe, $dir)
