# Dev helper: read / write 32-bit values in the running game (experiments on the test instance only).
#   poke.ps1 0xBD82A0            -> read
#   poke.ps1 0xBD82A0=3688 ...   -> write (decimal or 0x..), several pairs allowed
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Ops)
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PK {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint acc, bool inh, int pid);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int read);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool WriteProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int written);
}
'@
$p = Get-Process engine -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $p) { 'DMCR not running'; return }
$h = [PK]::OpenProcess(0x0438, $false, $p.Id)
if ($h -eq [IntPtr]::Zero) { 'OpenProcess failed'; return }
function Num([string]$s) { if ($s -match '^0x') { [Convert]::ToInt64($s, 16) } else { [int64]$s } }
foreach ($op in $Ops) {
  $parts = $op.Split('='); $a = Num $parts[0]; $b = New-Object byte[] 4; $n = 0
  [void][PK]::ReadProcessMemory($h, [IntPtr]$a, $b, 4, [ref]$n); $old = [BitConverter]::ToInt32($b, 0)
  if ($parts.Count -gt 1) {
    $v = [int](Num $parts[1]); $ok = [PK]::WriteProcessMemory($h, [IntPtr]$a, [BitConverter]::GetBytes($v), 4, [ref]$n)
    "{0:X} : {1} -> {2} ({3})" -f $a, $old, $v, $ok
  } else { "{0:X} : {1} (0x{1:X})" -f $a, $old }
}
[void][PK]::CloseHandle($h)
