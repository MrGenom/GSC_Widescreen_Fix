# Dev helper: builds the interface masks art\matte\<name>.png (1024x768, white = interface element of the game's menu
# background that must stay, black = painting that is replaced by the panorama) from dev\art-src\matte\<name>_magenta.png -
# copies of the backgrounds in which an image model has painted the artwork pure magenta (prompt.txt next to them).
#   powershell -File dev\makematte.ps1 [-Only main_menu] [-Black loading_01c,loading_02c]
# -Black: screens that are a painting from edge to edge get an all-black mask.
param([string[]]$Only = @(), [string[]]$Black = @('loading_01c', 'loading_02c'), [int]$Erode = 1, [string]$Sub = '')   # -Sub _bfe: Battle for Europe (art_bfe, dev\art-src\matte_bfe)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class C2Matte {
    // magenta picture (any size) -> 1024x768 grey mask: 255 where the picture is NOT magenta
    public static void Build(string magentaPath, string outPath, int erode) {
        const int W = 1024, H = 768;
        byte[] a = new byte[W * H];
        using (Image src = Image.FromFile(magentaPath))
        using (Bitmap b = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
            using (Graphics g = Graphics.FromImage(b)) { g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality; g.DrawImage(src, new Rectangle(0, 0, W, H), 0, 0, src.Width, src.Height, GraphicsUnit.Pixel); }
            BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
            byte[] row = new byte[d.Stride];
            for (int y = 0; y < H; y++) {
                Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), row, 0, d.Stride);
                for (int x = 0; x < W; x++) {
                    int bl = row[x * 3], gr = row[x * 3 + 1], rd = row[x * 3 + 2];
                    int m = Math.Min(rd, bl) - gr;                     // how magenta: about 255 for pure magenta, about 0 for greys
                    int ui = 255 - (m - 60) * 255 / 110;               // 60 and below = interface, 170 and above = painting
                    a[y * W + x] = (byte)Math.Max(0, Math.Min(255, ui));
                }
            }
            b.UnlockBits(d);
        }
        for (int i = 0; i < erode; i++) a = Filter(a, W, H, true);    // pull the mask in a little: no fringe of the old painting
        a = Filter(a, W, H, false);                                    // and soften its edge
        Save(a, W, H, outPath);
    }
    public static void Flat(string outPath, byte v) { byte[] a = new byte[1024 * 768]; for (int i = 0; i < a.Length; i++) a[i] = v; Save(a, 1024, 768, outPath); }
    static byte[] Filter(byte[] a, int W, int H, bool min) {
        byte[] o = new byte[a.Length];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            int best = 255, sum = 0, n = 0;
            for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                int xx = Math.Max(0, Math.Min(W - 1, x + dx)), yy = Math.Max(0, Math.Min(H - 1, y + dy)); int v = a[yy * W + xx];
                if (v < best) best = v; sum += v; n++;
            }
            o[y * W + x] = (byte)(min ? best : sum / n);
        }
        return o;
    }
    static void Save(byte[] a, int W, int H, string outPath) {
        using (Bitmap b = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
            BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
            byte[] row = new byte[d.Stride];
            for (int y = 0; y < H; y++) { for (int x = 0; x < W; x++) { byte v = a[y * W + x]; row[x * 3] = v; row[x * 3 + 1] = v; row[x * 3 + 2] = v; } Marshal.Copy(row, 0, new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), d.Stride); }
            b.UnlockBits(d);
            b.Save(outPath, ImageFormat.Png);
        }
    }
}
'@
$pkg = Split-Path -Parent $PSScriptRoot
$src = Join-Path $pkg "dev\art-src\matte$Sub"
$dst = Join-Path $pkg "art$Sub\matte"
if (-not (Test-Path -LiteralPath $dst)) { [void](New-Item -ItemType Directory -Path $dst) }
foreach ($f in @(Get-ChildItem -LiteralPath $src -Filter *_magenta.png | Sort-Object Name)) {
    $name = $f.BaseName -replace '_magenta$', ''
    if ($Only.Count -and $Only -notcontains $name) { continue }
    [C2Matte]::Build($f.FullName, (Join-Path $dst "$name.png"), $Erode)
    "{0}: art\matte\{0}.png" -f $name
}
foreach ($name in $Black) {
    if ($Only.Count -and $Only -notcontains $name) { continue }
    [C2Matte]::Flat((Join-Path $dst "$name.png"), 0)
    "{0}: art\matte\{0}.png (all painting)" -f $name
}
