# Dev helper: for every listed code site, temporarily redirect its absolute operand to a scratch variable holding
# -Value, capture the screen and report what changed compared with the baseline. Test instance only.
param([string]$Sites, [int]$Value = 3840, [string]$Out, [int]$From = 0, [int]$Count = 100000, [int]$SettleMs = 220)
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class SW {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint acc, bool inh, int pid);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int read);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool WriteProcessMemory(IntPtr h, IntPtr addr, byte[] buf, int n, out int written);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr VirtualAllocEx(IntPtr h, IntPtr addr, int size, uint type, uint prot);
 [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
 public static int W, H;
 public static int[] Grab() {
   Bitmap b = new Bitmap(W, H, PixelFormat.Format32bppRgb);
   using (Graphics g = Graphics.FromImage(b)) g.CopyFromScreen(0, 0, 0, 0, new Size(W, H));
   BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
   int[] px = new int[W * H]; Marshal.Copy(d.Scan0, px, 0, px.Length); b.UnlockBits(d); b.Dispose(); return px;
 }
 // pixels that differ between a and b and are not masked; returns count,x0,y0,x1,y1
 public static int[] Diff(int[] a, int[] b, bool[] mask) {
   int n = 0, x0 = W, y0 = H, x1 = -1, y1 = -1;
   for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { int i = y * W + x; if (mask[i]) continue;
     int p = a[i], q = b[i]; if (p == q) continue;
     int dr = Math.Abs(((p >> 16) & 255) - ((q >> 16) & 255)), dg = Math.Abs(((p >> 8) & 255) - ((q >> 8) & 255)), db = Math.Abs((p & 255) - (q & 255));
     if (dr + dg + db < 40) continue; n++; if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
   return new int[] { n, x0, y0, x1, y1 };
 }
 public static void AddMask(int[] a, int[] b, bool[] mask, int grow) {
   for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { int i = y * W + x; if (a[i] == b[i]) continue;
     for (int yy = Math.Max(0, y - grow); yy <= Math.Min(H - 1, y + grow); yy++) for (int xx = Math.Max(0, x - grow); xx <= Math.Min(W - 1, x + grow); xx++) mask[yy * W + xx] = true; }
 }
}
'@
[void][SW]::SetProcessDPIAware()
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen; [SW]::W = $b.Width; [SW]::H = $b.Height
$p = Get-Process engine -ErrorAction Stop | Select-Object -First 1
$h = [SW]::OpenProcess(0x0438, $false, $p.Id)
$var = [SW]::VirtualAllocEx($h, [IntPtr]::Zero, 4096, 0x3000, 4); $n = 0
[void][SW]::WriteProcessMemory($h, $var, [BitConverter]::GetBytes($Value), 4, [ref]$n)
$base = [SW]::Grab(); $mask = New-Object bool[] ($base.Length)
1..4 | ForEach-Object { Start-Sleep -Milliseconds 350; [SW]::AddMask($base, [SW]::Grab(), $mask, 6) }
$list = @(Get-Content $Sites | Where-Object { $_ }) | Select-Object -Skip $From -First $Count
$res = New-Object Collections.Generic.List[string]
foreach ($l in $list) {
  $f = $l.Split(' ', 3); $addr = [Convert]::ToInt32($f[0], 16) + [int]$f[1]
  $old = New-Object byte[] 4; [void][SW]::ReadProcessMemory($h, [IntPtr]$addr, $old, 4, [ref]$n)
  [void][SW]::WriteProcessMemory($h, [IntPtr]$addr, [BitConverter]::GetBytes([int]$var), 4, [ref]$n)
  Start-Sleep -Milliseconds $SettleMs
  $img = [SW]::Grab()
  [void][SW]::WriteProcessMemory($h, [IntPtr]$addr, $old, 4, [ref]$n)
  $d = [SW]::Diff($base, $img, $mask)
  $line = "{0} n={1} bbox={2},{3}-{4},{5} | {6}" -f $f[0], $d[0], $d[1], $d[2], $d[3], $d[4], $f[2]
  $res.Add($line); if ($d[0] -gt 0) { Write-Host $line }
  if ((Get-Process -Id $p.Id -ErrorAction SilentlyContinue) -eq $null) { Write-Host "GAME EXITED at site $($f[0])"; break }
  Start-Sleep -Milliseconds 120
}
[IO.File]::WriteAllLines($Out, $res)
"done: $($res.Count) sites, scratch var at 0x{0:X}" -f [int]$var
