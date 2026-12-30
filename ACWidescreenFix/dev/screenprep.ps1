# Dev helper: a dumped menu background (SideArt\dump\<ID>.bmp) -> PNG, with the areas the game fills at run time
# (map previews) painted flat, so that neither the image model nor the comparison in the game takes them for artwork.
#   screenprep.ps1 -In dump.bmp -Out src.png [-Blank "x,y,w,h;x,y,w,h"]
param([string]$In, [string]$Out, [string]$Blank = "")
Add-Type -AssemblyName System.Drawing
$img = [Drawing.Image]::FromFile($In)
$bmp = New-Object Drawing.Bitmap $img.Width, $img.Height, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [Drawing.Graphics]::FromImage($bmp); $g.DrawImage($img, 0, 0, $img.Width, $img.Height); $img.Dispose()
$brush = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(150, 112, 62))       # the panels' brown
foreach ($r in $Blank.Split(';')) { if ($r) { $v = $r.Split(','); $g.FillRectangle($brush, [int]$v[0], [int]$v[1], [int]$v[2], [int]$v[3]) } }
$g.Dispose(); $bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
