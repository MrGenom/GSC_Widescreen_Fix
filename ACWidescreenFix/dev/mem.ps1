# Dev helper: elevation state + live engine globals of the running game (addresses = exports of DMCR.EXE 1.46)
param([string]$Dump = "")
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PA {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint acc, bool inh, int pid);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
 [DllImport("advapi32.dll", SetLastError=true)] public static extern bool OpenProcessToken(IntPtr h, uint acc, out IntPtr tok);
 [DllImport("advapi32.dll", SetLastError=true)] public static extern bool GetTokenInformation(IntPtr tok, int cls, out int val, int len, out int ret);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int read);
 public static int I32(IntPtr h, int addr) { byte[] b = new byte[4]; int n; if (!ReadProcessMemory(h, (IntPtr)addr, b, 4, out n)) return int.MinValue; return BitConverter.ToInt32(b, 0); }
 public static byte[] Bytes(IntPtr h, int addr, int len) { byte[] b = new byte[len]; int n; ReadProcessMemory(h, (IntPtr)addr, b, len, out n); return b; }
}
'@
$p = Get-Process DMCR -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { 'DMCR not running'; return }
$q = [PA]::OpenProcess(0x1000, $false, $p.Id); $t = [IntPtr]::Zero; $v = -1; $r = 0
if ([PA]::OpenProcessToken($q, 8, [ref]$t)) { [void][PA]::GetTokenInformation($t, 20, [ref]$v, 4, [ref]$r) }
"pid $($p.Id) elevated=$v"
$h = [PA]::OpenProcess(0x0410, $false, $p.Id)
if ($h -eq [IntPtr]::Zero) { "OpenProcess(VM_READ) denied, err " + [Runtime.InteropServices.Marshal]::GetLastWin32Error(); return }
$g = [ordered]@{ RealLx = 0x735008; RealLy = 0x735004; SCRSizeX = 0x734720; SCRSizeY = 0x734724; RSCRSizeX = 0x734728; RSCRSizeY = 0x73472c; COPYSizeX = 0x734730; Pitch = 0x734b50
  WindLx = 0x7352c8; WindLy = 0x7352cc; ScrWidth = 0x7359e8; ScrHeight = 0x7359f4; WindX = 0x735a00; WindY = 0x735a04; WindX1 = 0x7359f8; WindY1 = 0x7359fc; ScreenPtr = 0x735a08; RealScreenPtr = 0x735a0c
  NModes = 0x735210; ScrollSpeed = 0x66a8f0; FPSTime = 0x28cf7c0; GameInProgress = 0x6aff30 }
($g.Keys | ForEach-Object { "$_=" + [PA]::I32($h, $g[$_]) }) -join '  '
$nm = [PA]::I32($h, 0x735210); $mx = [PA]::Bytes($h, 0x734620, 128); $my = [PA]::Bytes($h, 0x7346a0, 128)
$l = @(); for ($i = 0; $i -lt [Math]::Min([Math]::Max($nm, 0), 32); $i++) { $l += ('' + [BitConverter]::ToInt32($mx, 4 * $i) + 'x' + [BitConverter]::ToInt32($my, 4 * $i)) }
'modes: ' + ($l -join ' ')
if ($Dump) {
  $len = 0x644000 - 0x401000; $buf = New-Object byte[] $len; $chunk = New-Object byte[] 0x10000; $n = 0
  for ($o = 0; $o -lt $len; $o += 0x10000) { $c = [Math]::Min(0x10000, $len - $o); if ([PA]::ReadProcessMemory($h, [IntPtr](0x401000 + $o), $chunk, $c, [ref]$n)) { [Array]::Copy($chunk, 0, $buf, $o, $c) } }
  [IO.File]::WriteAllBytes($Dump, $buf); "dumped .text ($len bytes) -> $Dump"
}
[void][PA]::CloseHandle($h)
