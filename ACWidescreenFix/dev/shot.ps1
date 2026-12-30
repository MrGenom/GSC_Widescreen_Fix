# Dev helper: desktop screenshot -> PNG (optionally cropped / downscaled)
param([Parameter(Mandatory)][string]$Out, [double]$Scale = 1.0, [string]$Crop = "")
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class DpiA { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }
'@
[void][DpiA]::SetProcessDPIAware()
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen
if ($Crop) { $c = $Crop.Split(","); $x = [int]$c[0]; $y = [int]$c[1]; $w = [int]$c[2]; $h = [int]$c[3] } else { $x = $b.X; $y = $b.Y; $w = $b.Width; $h = $b.Height }
$bmp = New-Object System.Drawing.Bitmap $w, $h
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $w, $h))
$g.Dispose()
if ($Scale -ne 1.0) {
    $nw = [int]($w * $Scale); $nh = [int]($h * $Scale)
    $s = New-Object System.Drawing.Bitmap $nw, $nh
    $g2 = [System.Drawing.Graphics]::FromImage($s)
    $g2.InterpolationMode = 'HighQualityBicubic'
    $g2.DrawImage($bmp, 0, 0, $nw, $nh); $g2.Dispose(); $bmp.Dispose(); $bmp = $s
}
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
Write-Host "saved $Out ${w}x${h} scale $Scale"
