# Dev helper, two jobs:
# 1. art\frame\<kind>.png - the widescreen menu frames with transparency, from dev\art-src\frame\<kind>_frame.png
#    (frames redrawn for 16:9 by an image model on a pure magenta background; prompts next to them).
# 2. art\matte\<name>.panel.png - the interface mask reduced to the panel in the middle of the screen (the piece of
#    art\matte\<name>.png that contains the seed point), for use together with a frame.
#   powershell -File dev\makeframe.ps1
param([string]$Sub = '')      # -Sub _bfe: Battle for Europe (art_bfe, dev\art-src\frame_bfe)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class C2Frame {
    // magenta background -> alpha; the magenta that shines through soft edges is taken out of the colour
    public static void Key(string src, string dst) {
        using (Bitmap s = new Bitmap(src)) using (Bitmap b = new Bitmap(s.Width, s.Height, PixelFormat.Format32bppArgb)) {
            using (Graphics g = Graphics.FromImage(b)) g.DrawImage(s, new Rectangle(0, 0, s.Width, s.Height), 0, 0, s.Width, s.Height, GraphicsUnit.Pixel);
            Rectangle r = new Rectangle(0, 0, b.Width, b.Height);
            BitmapData d = b.LockBits(r, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
            byte[] px = new byte[d.Stride * b.Height]; Marshal.Copy(d.Scan0, px, 0, px.Length);
            for (int i = 0; i < px.Length; i += 4) {
                int bl = px[i], gr = px[i + 1], rd = px[i + 2];
                int m = Math.Min(rd, bl) - gr;
                int a = 255 - (m - 50) * 255 / 110; if (a < 0) a = 0; if (a > 255) a = 255;
                if (a > 0 && a < 255) {            // P = a*C + (1-a)*magenta  ->  C
                    rd = Math.Max(0, Math.Min(255, (rd * 255 - (255 - a) * 255) / a));
                    bl = Math.Max(0, Math.Min(255, (bl * 255 - (255 - a) * 255) / a));
                    gr = Math.Max(0, Math.Min(255, gr * 255 / a));
                }
                if (a == 0) { rd = gr = bl = 0; }
                px[i] = (byte)bl; px[i + 1] = (byte)gr; px[i + 2] = (byte)rd; px[i + 3] = (byte)a;
            }
            Marshal.Copy(px, 0, d.Scan0, px.Length); b.UnlockBits(d);
            b.Save(dst, ImageFormat.Png);
        }
    }
    // keeps the connected pieces of the mask around the seed points (x, y, x, y, ...) between the columns x0 and x1; returns the number of pixels kept
    public static int Panel(string src, string dst, int[] seeds, int x0, int x1) {
        using (Bitmap s = new Bitmap(src)) {
            int W = s.Width, H = s.Height; Rectangle r = new Rectangle(0, 0, W, H);
            using (Bitmap b = s.Clone(r, PixelFormat.Format24bppRgb)) {
                BitmapData d = b.LockBits(r, ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
                byte[] px = new byte[d.Stride * H]; Marshal.Copy(d.Scan0, px, 0, px.Length);
                for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if (x < x0 || x >= x1) { int o = y * d.Stride + x * 3; px[o] = px[o + 1] = px[o + 2] = 0; }
                bool[] keep = new bool[W * H]; int n = 0;
                Stack<int> st = new Stack<int>();
                for (int i = 0; i + 1 < seeds.Length; i += 2) { int sx = seeds[i], sy = seeds[i + 1]; if (px[sy * d.Stride + sx * 3] > 100 && !keep[sy * W + sx]) { st.Push(sy * W + sx); keep[sy * W + sx] = true; } }
                while (st.Count > 0) {
                    int p = st.Pop(), x = p % W, y = p / W; n++;
                    for (int k = 0; k < 4; k++) {
                        int xx = x + (k == 0 ? 1 : k == 1 ? -1 : 0), yy = y + (k == 2 ? 1 : k == 3 ? -1 : 0);
                        if (xx < 0 || yy < 0 || xx >= W || yy >= H || keep[yy * W + xx] || px[yy * d.Stride + xx * 3] <= 100) continue;
                        keep[yy * W + xx] = true; st.Push(yy * W + xx);
                    }
                }
                for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
                    bool near = false;                                   // soft edge pixels next to the piece belong to it
                    for (int dy = -2; dy <= 2 && !near; dy++) for (int dx = -2; dx <= 2 && !near; dx++) {
                        int xx = x + dx, yy = y + dy; if (xx >= 0 && yy >= 0 && xx < W && yy < H && keep[yy * W + xx]) near = true; }
                    if (!near) { int o = y * d.Stride + x * 3; px[o] = px[o + 1] = px[o + 2] = 0; }
                }
                Marshal.Copy(px, 0, d.Scan0, px.Length); b.UnlockBits(d);
                b.Save(dst, ImageFormat.Png);
                return n;
            }
        }
    }
}
'@
$pkg = Split-Path -Parent $PSScriptRoot
$fdst = Join-Path $pkg "art$Sub\frame"
if (-not (Test-Path -LiteralPath $fdst)) { [void](New-Item -ItemType Directory -Path $fdst) }
foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $pkg "dev\art-src\frame$Sub") -Filter *_frame.png)) {
    $kind = $f.BaseName -replace '_frame$', ''
    [C2Frame]::Key($f.FullName, (Join-Path $fdst "$kind.png"))
    "frame {0}: art$Sub\frame\{0}.png" -f $kind
}
# the columns the panel lies between, then a point inside every panel of the screen (the bottom line of the two
# main screens joins the panel to the corner ornaments)
$seed = @{ main_menu = @(150, 874, 512, 560); single_menu = @(150, 874, 512, 650); options = @(0, 1024, 650, 400); profile = @(0, 1024, 650, 400)
           profile_create = @(0, 1024, 650, 400); game_select = @(0, 1024, 650, 400); single_battles = @(0, 1024, 250, 450, 760, 450); multi_back = @(0, 1024, 650, 400) }
foreach ($name in $seed.Keys) {
    $m = Join-Path $pkg "art$Sub\matte\$name.png"
    if (-not (Test-Path -LiteralPath $m)) { continue }
    $n = [C2Frame]::Panel($m, (Join-Path $pkg "art$Sub\matte\$name.panel.png"), [int[]]@($seed[$name] | Select-Object -Skip 2), $seed[$name][0], $seed[$name][1])
    "panel mask {0}: {1} pixels" -f $name, $n
}
