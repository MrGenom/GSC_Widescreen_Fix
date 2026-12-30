# Dev helper: puts a picture into the middle of a flat magenta canvas (for outpainting with an image model).
#   artcanvas.ps1 -In screen.bmp -Out canvas.png -W 8192 -H 1024 -PicW 1365     (PicW = width the picture gets; its height = H)
param([string]$In, [string]$Out, [int]$W, [int]$H, [int]$PicW)
Add-Type -AssemblyName System.Drawing
$img = [Drawing.Image]::FromFile($In)
$bmp = New-Object Drawing.Bitmap $W, $H, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(255, 0, 255))
$g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
$g.DrawImage($img, [int](($W - $PicW) / 2), 0, $PicW, $H); $g.Dispose(); $img.Dispose()
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
