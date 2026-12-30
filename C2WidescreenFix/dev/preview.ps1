# Dev helper: small JPEG preview of a large picture.  preview.ps1 -In big.jpg -Out small.jpg [-W 1920]
param([string]$In, [string]$Out, [int]$W = 1920)
Add-Type -AssemblyName System.Drawing
$img = [Drawing.Image]::FromFile((Resolve-Path $In))
$h = [int]($img.Height * $W / $img.Width)
$bmp = New-Object Drawing.Bitmap $W, $h; $g = [Drawing.Graphics]::FromImage($bmp); $g.InterpolationMode = 'HighQualityBicubic'
$g.DrawImage($img, 0, 0, $W, $h); $g.Dispose(); $img.Dispose()
$bmp.Save((Join-Path (Get-Location) $Out), [Drawing.Imaging.ImageFormat]::Jpeg); $bmp.Dispose()
