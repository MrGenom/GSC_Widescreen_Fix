# Dev helper: builds the menu pictures of one game from the two generated panoramas in dev\art-src:
#   <name>_a.jpg  4:1 - the menu picture (16:10) in the middle, the scene continued to both sides
#   <name>_b.jpg  8:1 - the same, continued further outward (its middle half repeats <name>_a)
# Result in -OutDir: wide.jpg (three monitors, 3*MonW x H; the hi-res _a in the middle, the outer strips from _b,
# blended over -Feather pixels), center.jpg (its middle MonW x H = the new main-menu picture) and left.jpg / right.jpg:
# the bars beside a 4:3 menu. The game anchors a bar picture to the menu-side edge and, while the centre picture is
# shown, displays only the part beside that picture - so the bars reach further out than wide.jpg by (bar - MonW) pixels
# and line up with center.jpg exactly.
#   powershell -File dev\artcompose.ps1 -Name ac -OutDir art\ac
param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$OutDir, [int]$MonW = 1920, [int]$H = 1200, [int]$Feather = 96)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class AcArt {
    static Bitmap Scale(string path, int w, int h) {
        using (Image i = Image.FromFile(path)) { Bitmap b = new Bitmap(w, h, PixelFormat.Format24bppRgb);
            using (Graphics g = Graphics.FromImage(b)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                using (ImageAttributes a = new ImageAttributes()) { a.SetWrapMode(WrapMode.TileFlipXY); g.DrawImage(i, new Rectangle(0, 0, w, h), 0, 0, i.Width, i.Height, GraphicsUnit.Pixel, a); } }
            return b; } }
    public static void Compose(string aPath, string bPath, int monW, int h, int feather, string wideOut, string centerOut, string leftOut, string rightOut) {
        int W0 = monW * 3, bar = (W0 - h * 4 / 3) / 2, ext = Math.Max(0, bar - monW), W = W0 + 2 * ext, aw = h * 4, bw = h * 8, ax = (W - aw) / 2;
        using (Bitmap a = Scale(aPath, aw, h)) using (Bitmap bfull = Scale(bPath, bw, h)) using (Bitmap o = bfull.Clone(new Rectangle((bw - W) / 2, 0, W, h), PixelFormat.Format24bppRgb)) {
            Rectangle ra = new Rectangle(0, 0, aw, h), ro = new Rectangle(0, 0, W, h);
            BitmapData da = a.LockBits(ra, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb), d = o.LockBits(ro, ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
            byte[] sa = new byte[da.Stride], so = new byte[d.Stride];
            for (int y = 0; y < h; y++) {
                IntPtr po = new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride);
                Marshal.Copy(new IntPtr(da.Scan0.ToInt64() + (long)y * da.Stride), sa, 0, da.Stride); Marshal.Copy(po, so, 0, d.Stride);
                for (int x = 0; x < aw; x++) {
                    int edge = Math.Min(x, aw - 1 - x); int k = ax > 0 && edge < feather ? edge * 256 / feather : 256;   // 0 at the outer edge of _a
                    int p = (ax + x) * 3, q = x * 3;
                    for (int c = 0; c < 3; c++) so[p + c] = (byte)((sa[q + c] * k + so[p + c] * (256 - k)) >> 8);
                }
                Marshal.Copy(so, 0, po, d.Stride);
            }
            a.UnlockBits(da); o.UnlockBits(d);
            ImageCodecInfo enc = null; foreach (ImageCodecInfo c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") enc = c;
            using (EncoderParameters ep = new EncoderParameters(1)) { ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 93L);
                using (Bitmap wd = o.Clone(new Rectangle(ext, 0, W0, h), PixelFormat.Format24bppRgb)) wd.Save(wideOut, enc, ep);
                using (Bitmap cen = o.Clone(new Rectangle(ext + monW, 0, monW, h), PixelFormat.Format24bppRgb)) cen.Save(centerOut, enc, ep);
                using (Bitmap l = o.Clone(new Rectangle(0, 0, bar, h), PixelFormat.Format24bppRgb)) l.Save(leftOut, enc, ep);
                using (Bitmap r = o.Clone(new Rectangle(W - bar, 0, bar, h), PixelFormat.Format24bppRgb)) r.Save(rightOut, enc, ep); }
        }
    }
}
'@
$pkg = Split-Path -Parent $PSScriptRoot
$src = Join-Path $pkg 'dev\art-src'
$out = if ([IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $pkg $OutDir }
if (-not (Test-Path -LiteralPath $out)) { [void](New-Item -ItemType Directory -Path $out) }
[AcArt]::Compose((Join-Path $src "${Name}_a.jpg"), (Join-Path $src "${Name}_b.jpg"), $MonW, $H, $Feather, (Join-Path $out 'wide.jpg'), (Join-Path $out 'center.jpg'), (Join-Path $out 'left.jpg'), (Join-Path $out 'right.jpg'))
"{0}: {1}\wide.jpg ({2}x{3}), center.jpg ({4}x{3})" -f $Name, $OutDir, ($MonW * 3), $H, $MonW
