# Dev helper: mask (matte) for a menu background that is a frame on a dark painting, e.g. the strategic map of
# Battle for Europe (Interf3\TotalWarGraph\lva_Turn_Map.bmp).
#   -In     the game's background, 1024x768
#   -Out    art folder\matte\<name>.png: white = interface elements (kept), black = painting (replaced by the picture)
#   -Dark   pixels up to this brightness can be painting
#   -Paint  seeds on the painting, "x,y;x,y;..."     -Keep  seeds on the interface elements
# Painting = dark pixels reachable from the -Paint seeds; then everything that is not reachable from the -Keep seeds
# through the rest (bright spots of the painting, e.g. a fire) is painting too. The mask is grown by one pixel.
#   -ForceKeep / -ForcePaint  rectangles "x,y,w,h;..." decided by hand (dark parts of the frame; bright parts of
#   the painting that touch the frame)
param([Parameter(Mandatory)][string]$In, [Parameter(Mandatory)][string]$Out, [int]$Dark = 90,
      [string]$Paint = '8,384;1016,384;300,45;700,45;300,735;700,735', [string]$Keep = '512,384;512,10;512,762', [string]$ForceKeep = '', [string]$ForcePaint = '', [string]$Preview = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class DarkMatte {
    const int W = 1024, H = 768;
    static void Fill(bool[] can, bool[] got, int[] seeds) {
        Stack<int> st = new Stack<int>();
        for (int s = 0; s + 1 < seeds.Length; s += 2) st.Push(seeds[s + 1] * W + seeds[s]);
        while (st.Count > 0) {
            int i = st.Pop(); if (got[i] || !can[i]) continue;
            got[i] = true; int x = i % W, y = i / W;
            if (x > 0) st.Push(i - 1); if (x < W - 1) st.Push(i + 1); if (y > 0) st.Push(i - W); if (y < H - 1) st.Push(i + W);
        }
    }
    public static string Make(string file, string outMask, int dark, int[] paint, int[] keep, int[] fkeep, int[] fpaint, string preview) {
        byte[] px = new byte[W * H * 3];
        using (Bitmap src = new Bitmap(file)) {
            if (src.Width != W || src.Height != H) throw new Exception("1024x768 expected");
            using (Bitmap b = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
                using (Graphics g = Graphics.FromImage(b)) g.DrawImage(src, new Rectangle(0, 0, W, H), 0, 0, W, H, GraphicsUnit.Pixel);
                BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
                for (int y = 0; y < H; y++) Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), px, y * W * 3, W * 3);
                b.UnlockBits(d);
            }
        }
        bool[] isDark = new bool[W * H], painting = new bool[W * H], rest = new bool[W * H], kept = new bool[W * H];
        for (int i = 0; i < W * H; i++) isDark[i] = Math.Max(px[i * 3], Math.Max(px[i * 3 + 1], px[i * 3 + 2])) <= dark;
        for (int r = 0; r + 3 < fkeep.Length; r += 4) for (int y = fkeep[r + 1]; y < fkeep[r + 1] + fkeep[r + 3]; y++) for (int x = fkeep[r]; x < fkeep[r] + fkeep[r + 2]; x++) isDark[y * W + x] = false;
        Fill(isDark, painting, paint);
        for (int r = 0; r + 3 < fpaint.Length; r += 4) for (int y = fpaint[r + 1]; y < fpaint[r + 1] + fpaint[r + 3]; y++) for (int x = fpaint[r]; x < fpaint[r] + fpaint[r + 2]; x++) painting[y * W + x] = true;
        for (int i = 0; i < W * H; i++) rest[i] = !painting[i];
        Fill(rest, kept, keep);
        int n = 0;
        byte[] mk = new byte[W * H];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            bool k = false;
            for (int dy = -1; dy <= 1 && !k; dy++) for (int dx = -1; dx <= 1; dx++) { int xx = x + dx, yy = y + dy; if (xx < 0 || yy < 0 || xx >= W || yy >= H) continue; if (kept[yy * W + xx]) { k = true; break; } }
            mk[y * W + x] = (byte)(k ? 255 : 0); if (!k) n++;
        }
        using (Bitmap b = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
            BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
            byte[] row = new byte[W * 3];
            for (int y = 0; y < H; y++) { for (int x = 0; x < W; x++) row[x * 3] = row[x * 3 + 1] = row[x * 3 + 2] = mk[y * W + x]; Marshal.Copy(row, 0, new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), W * 3); }
            b.UnlockBits(d); b.Save(outMask, ImageFormat.Png);
        }
        if (preview != "") using (Bitmap b = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
            BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
            byte[] row = new byte[W * 3];
            for (int y = 0; y < H; y++) {
                for (int x = 0; x < W; x++) { int i = y * W + x; if (mk[i] == 0) { row[x * 3] = 0; row[x * 3 + 1] = 170; row[x * 3 + 2] = 0; } else for (int c = 0; c < 3; c++) row[x * 3 + c] = (byte)Math.Min(255, px[i * 3 + c] * 3); }
                Marshal.Copy(row, 0, new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), W * 3);
            }
            b.UnlockBits(d); b.Save(preview, ImageFormat.Png);
        }
        return n.ToString();
    }
}
'@
function Seeds([string]$s) { if (-not $s) { return ,[int[]]@() }; ,[int[]]@($s.Split(';') | ForEach-Object { $_.Split(',') } | ForEach-Object { [int]$_ }) }
$n = [DarkMatte]::Make((Resolve-Path -LiteralPath $In).Path, $Out, $Dark, (Seeds $Paint), (Seeds $Keep), (Seeds $ForceKeep), (Seeds $ForcePaint), $Preview)
"painting: $n pixels of 786432 -> $Out"
