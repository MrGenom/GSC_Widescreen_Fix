# Dev helper: for each listed site (lines "addr operandOffset ..."), temporarily redirect its absolute operand to a scratch
# variable holding -Value and save a screenshot. Test instance only.
param([string]$Sites, [string]$Only = "", [int]$Value = 3840, [string]$OutDir, [double]$Scale = 0.3334, [string]$Crop = "")
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PB {
 [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint acc, bool inh, int pid);
 [DllImport("kernel32.dll")] public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int read);
 [DllImport("kernel32.dll")] public static extern bool WriteProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int written);
 [DllImport("kernel32.dll")] public static extern IntPtr VirtualAllocEx(IntPtr h, IntPtr addr, int size, uint type, uint prot);
 [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@
[void][PB]::SetProcessDPIAware()
$p = Get-Process engine -ErrorAction Stop | Select-Object -First 1
$h = [PB]::OpenProcess(0x0438, $false, $p.Id)
$var = [PB]::VirtualAllocEx($h, [IntPtr]::Zero, 4096, 0x3000, 4); $n = 0
[void][PB]::WriteProcessMemory($h, $var, [BitConverter]::GetBytes($Value), 4, [ref]$n)
$want = @($Only.Split(',') | Where-Object { $_ })
function Shot([string]$path) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  if ($Crop) { $c = $Crop.Split(','); $x = [int]$c[0]; $y = [int]$c[1]; $w = [int]$c[2]; $hh = [int]$c[3] } else { $x = 0; $y = 0; $w = $b.Width; $hh = $b.Height }
  $bmp = New-Object System.Drawing.Bitmap $w, $hh; $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $w, $hh)); $g.Dispose()
  $nw = [int]($w * $Scale); $nh = [int]($hh * $Scale); $s = New-Object System.Drawing.Bitmap $nw, $nh; $g2 = [System.Drawing.Graphics]::FromImage($s); $g2.InterpolationMode = 'HighQualityBicubic'; $g2.DrawImage($bmp, 0, 0, $nw, $nh); $g2.Dispose(); $bmp.Dispose()
  $s.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $s.Dispose()
}
foreach ($l in (Get-Content $Sites | Where-Object { $_ })) {
  $f = $l.Split(' ', 3); if ($want.Count -and ($want -notcontains $f[0])) { continue }
  $addr = [Convert]::ToInt32($f[0], 16) + [int]$f[1]
  $old = New-Object byte[] 4; [void][PB]::ReadProcessMemory($h, [IntPtr]$addr, $old, 4, [ref]$n)
  [void][PB]::WriteProcessMemory($h, [IntPtr]$addr, [BitConverter]::GetBytes([int]$var), 4, [ref]$n)
  Start-Sleep -Milliseconds 700
  Shot (Join-Path $OutDir ("site_" + $f[0] + ".png"))
  [void][PB]::WriteProcessMemory($h, [IntPtr]$addr, $old, 4, [ref]$n)
  Start-Sleep -Milliseconds 300
  "probed $($f[0]) $($f[2])"
}
