# Dev helper: builds the package pictures art\<name>.jpg (5760x1200 = three 1920x1200 monitors) from the generated
# paintings.
#   dev\art-src\api\<name>.jpg   a panorama (4:1, 8192x2048 from the Gemini API): scaled to fill 5760x1200, the excess
#                                height is cut off (-Shift moves the cut: 0 = keep the top, 0.5 = centred, 1 = keep the bottom)
#   dev\art-src\<name>.jpg       a 16:9 painting (Antigravity): used when there is no panorama. It fills the centre
#                                monitor and the side monitors get its mirror image (or <name>_left.jpg / _right.jpg).
#   powershell -File dev\composeart.ps1 [-Only main_menu,options] [-Shift 0.5]
param([string[]]$Only = @(), [int]$PartW = 1920, [int]$PartH = 1200, [double]$Shift = 0.5, [string]$Sub = '')   # -Sub _bfe: Battle for Europe
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$pkg = Split-Path -Parent $PSScriptRoot
$src = Join-Path $pkg 'dev\art-src'
$pano = Join-Path $src "api$Sub"
$dst = Join-Path $pkg "art$Sub"
if (-not (Test-Path -LiteralPath $dst)) { [void](New-Item -ItemType Directory -Path $dst) }

# picture scaled to cover w x h; $shift = which part of the excess is cut from the top / left (0..1)
function Get-Cover([string]$file, [int]$w, [int]$h, [bool]$flip, [double]$shift) {
    $img = [Drawing.Image]::FromFile($file)
    try {
        $part = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g = [Drawing.Graphics]::FromImage($part)
        $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $attr = New-Object Drawing.Imaging.ImageAttributes
        $attr.SetWrapMode([Drawing.Drawing2D.WrapMode]::TileFlipXY)
        $k = [Math]::Max($w / $img.Width, $h / $img.Height)
        $sw = [int][Math]::Ceiling($img.Width * $k); $sh = [int][Math]::Ceiling($img.Height * $k)
        $rect = New-Object Drawing.Rectangle ([int](($w - $sw) / 2)), ([int](($h - $sh) * $shift)), $sw, $sh
        $g.DrawImage($img, $rect, 0, 0, $img.Width, $img.Height, [Drawing.GraphicsUnit]::Pixel, $attr)
        $g.Dispose()
        if ($flip) { $part.RotateFlip([Drawing.RotateFlipType]::RotateNoneFlipX) }
        return $part
    } finally { $img.Dispose() }
}

$enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$ep = New-Object Drawing.Imaging.EncoderParameters 1
$ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), 92L
$names = @()
if (Test-Path -LiteralPath $pano) { $names += @(Get-ChildItem -LiteralPath $pano -Filter *.jpg | Where-Object { $_.BaseName -notmatch '^_prev' } | ForEach-Object { $_.BaseName }) }
if (-not $Sub) { $names += @(Get-ChildItem -LiteralPath $src -Filter *.jpg | Where-Object { $_.BaseName -notmatch '_(left|right)$' } | ForEach-Object { $_.BaseName }) }
foreach ($name in @($names | Sort-Object -Unique)) {
    if ($Only.Count -and $Only -notcontains $name) { continue }
    $wide = Join-Path $pano "$name.jpg"
    if (Test-Path -LiteralPath $wide) {
        $out = Get-Cover $wide ($PartW * 3) $PartH $false $Shift
        $how = 'panorama'
    } else {
        $one = Join-Path $src "$name.jpg"
        $left = Join-Path $src "${name}_left.jpg"; $right = Join-Path $src "${name}_right.jpg"
        $out = New-Object Drawing.Bitmap ($PartW * 3), $PartH, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g = [Drawing.Graphics]::FromImage($out)
        $parts = @(
            $(if (Test-Path -LiteralPath $left) { Get-Cover $left $PartW $PartH $false 0.5 } else { Get-Cover $one $PartW $PartH $true 0.5 }),
            (Get-Cover $one $PartW $PartH $false 0.5),
            $(if (Test-Path -LiteralPath $right) { Get-Cover $right $PartW $PartH $false 0.5 } else { Get-Cover $one $PartW $PartH $true 0.5 }))
        for ($i = 0; $i -lt 3; $i++) { $g.DrawImageUnscaled($parts[$i], $i * $PartW, 0); $parts[$i].Dispose() }
        $g.Dispose()
        $how = 'mirrored 16:9'
    }
    $out.Save((Join-Path $dst "$name.jpg"), $enc, $ep); $out.Dispose()
    "{0}: art\{0}.jpg ({1})" -f $name, $how
}
