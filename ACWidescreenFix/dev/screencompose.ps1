# Dev helper: the pictures of one menu screen from the two generated images:
#   -Restored  the 4:3 screen restored at high resolution;  -Wide  the 8:1 panorama with that screen in its middle sixth
# Writes <OutBase>_center.jpg (MonW x H: the screen with a strip of the panorama on each side), <OutBase>_left.jpg and
# <OutBase>_right.jpg (the bars beside it; the game anchors them to the centre picture). The restored screen is laid over
# the middle of the panorama, blended over -Feather pixels at its left and right edges.
param([string]$Restored, [string]$Wide, [string]$OutBase, [int]$MonW = 1920, [int]$H = 1200, [int]$Feather = 48)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class AcScreen {
    static Bitmap Scale(string path, int w, int h) {
        using (Image i = Image.FromFile(path)) { Bitmap b = new Bitmap(w, h, PixelFormat.Format24bppRgb);
            using (Graphics g = Graphics.FromImage(b)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                using (ImageAttributes a = new ImageAttributes()) { a.SetWrapMode(WrapMode.TileFlipXY); g.DrawImage(i, new Rectangle(0, 0, w, h), 0, 0, i.Width, i.Height, GraphicsUnit.Pixel, a); } }
            return b; } }
    public static void Compose(string rPath, string wPath, int monW, int h, int feather, string outBase) {
        int W = h * 8, vw = h * 4 / 3, vx = (W - vw) / 2, desk = monW * 3, bar = (desk - vw) / 2;
        using (Bitmap o = Scale(wPath, W, h)) using (Bitmap r = Scale(rPath, vw, h)) {
            BitmapData dr = r.LockBits(new Rectangle(0, 0, vw, h), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb), d = o.LockBits(new Rectangle(0, 0, W, h), ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
            byte[] sr = new byte[dr.Stride], so = new byte[d.Stride];
            for (int y = 0; y < h; y++) {
                IntPtr po = new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride);
                Marshal.Copy(new IntPtr(dr.Scan0.ToInt64() + (long)y * dr.Stride), sr, 0, dr.Stride); Marshal.Copy(po, so, 0, d.Stride);
                for (int x = 0; x < vw; x++) {
                    int edge = Math.Min(x, vw - 1 - x); int k = edge < feather ? edge * 256 / feather : 256;
                    int p = (vx + x) * 3, q = x * 3;
                    for (int c = 0; c < 3; c++) so[p + c] = (byte)((sr[q + c] * k + so[p + c] * (256 - k)) >> 8);
                }
                Marshal.Copy(so, 0, po, d.Stride);
            }
            r.UnlockBits(dr); o.UnlockBits(d);
            ImageCodecInfo enc = null; foreach (ImageCodecInfo c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") enc = c;
            int cx = (W - monW) / 2;
            using (EncoderParameters ep = new EncoderParameters(1)) { ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 92L);
                using (Bitmap b = o.Clone(new Rectangle(cx, 0, monW, h), PixelFormat.Format24bppRgb)) b.Save(outBase + "_center.jpg", enc, ep);
                using (Bitmap b = o.Clone(new Rectangle(cx - bar, 0, bar, h), PixelFormat.Format24bppRgb)) b.Save(outBase + "_left.jpg", enc, ep);
                using (Bitmap b = o.Clone(new Rectangle(cx + monW, 0, bar, h), PixelFormat.Format24bppRgb)) b.Save(outBase + "_right.jpg", enc, ep); }
        }
    }
}
'@
[AcScreen]::Compose($Restored, $Wide, $MonW, $H, $Feather, $OutBase)
"composed $OutBase"
