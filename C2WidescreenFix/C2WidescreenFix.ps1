<#
  Cossacks II: Napoleonic Wars (Steam) - Widescreen / Triple-monitor fix  v1.5
  Інсталятор. Запускається через Install.bat / Uninstall.bat.

  Параметри:
    -Resolution WxH     ігрова роздільність у бою; "auto" (за замовч.) = роздільність робочого столу, "none" = не чіпати
    -Hud Center|Edges   панелі гри на центральному моніторі (за замовч., лише для екранів на три монітори) чи по краях
    -HudWidth <px>      ширина центральної зони для панелей в ігрових пікселях (0 = третина екрана)
    -Antialiasing <m>   згладжування: Off (за замовч.) | 2x | 4x | 8x. Увага: дає смуги на спрайтах будівель і тінях
    -Anisotropic <n>    анізотропна фільтрація текстур: 0 (за замовч., як у грі) | 2 | 4 | 8 | 16. Теж дає смуги
    -GamePool <МБ>      найбільший пул пам'яті, який гра може зарезервувати собі на старті: 624 (за замовч.),
                        350...1024; 0 = не втручатися (гра забирає ~940 МБ і падає від нестачі пам'яті)
    -VSync On|Off       вертикальна синхронізація, за замовч. On
    -Menu Native|Scaled меню, відео й екрани завантаження (гра малює їх у 1024x768): Native (за замовч.) - по центру
                        екрана з картиною довкола; Scaled - на всю висоту екрана, боки чорні
    -MenuScale <%>      розмір меню в режимі Native у відсотках: 150 (за замовч.) - у півтора раза більше,
                        100 - піксель у піксель; якщо не вміщається на екрані, береться найбільший можливий
    -MenuSharpen <%>    підвищення різкості збільшеного меню: 0 (вимкнено) ... 100, за замовч. 60
    -MenuOnPicture <m>  On (за замовч.) - елементи меню лежать просто на картині, яка проходить крізь меню;
                        Off - меню зі своїм оригінальним фоном у рамці поверх картини
    -MenuFrame <m>      On (за замовч.) - рамка меню (смуги, медальйон, кутові орнаменти) по краях монітора, меню
                        на всю висоту екрана (-MenuScale тоді не діє); Off - рамка разом із меню посередині
    -MenuFilter <f>     фільтр збільшення для -Menu Scaled: Lanczos (за замовч., найчіткіше) | Bicubic | Bilinear |
                        Off (старий спосіб v1.0: розтягування вікном; режим Native тоді недоступний)
    -Game NW|BFE|Both   яка гра: NW = Napoleonic Wars (за замовч.), BFE = Battle for Europe, Both = обидві
    -GamePath <dir>     папка гри (де лежить engine.exe), якщо не знайдено автоматично
    -Restore            видалити фікс
#>
[CmdletBinding()]
param(
    [string]$GamePath = "",
    [ValidateSet('NW', 'BFE', 'Both')][string]$Game = 'NW',
    [string]$Resolution = "auto",
    [ValidateSet('Center', 'Edges')][string]$Hud = 'Center',
    [int]$HudWidth = 0,
    [ValidateSet('Off', '2x', '4x', '8x')][string]$Antialiasing = 'Off',
    [ValidateSet(0, 2, 4, 8, 16)][int]$Anisotropic = 0,
    [ValidateRange(0, 1024)][int]$GamePool = 624,
    [ValidateSet('On', 'Off')][string]$VSync = 'On',
    [ValidateSet('Native', 'Scaled')][string]$Menu = 'Native',
    [ValidateRange(50, 300)][int]$MenuScale = 150,
    [ValidateRange(0, 100)][int]$MenuSharpen = 60,
    [ValidateSet('On', 'Off')][string]$MenuOnPicture = 'On',
    [ValidateSet('On', 'Off')][string]$MenuFrame = 'On',
    [ValidateSet('Lanczos', 'Bicubic', 'Bilinear', 'Off')][string]$MenuFilter = 'Lanczos',
    [switch]$Restore
)
$ErrorActionPreference = 'Stop'

$Payload   = Join-Path $PSScriptRoot 'payload'
$BakExt    = '.c2fix.bak'
$StateName = 'C2WidescreenFix.state'
$FixIni    = 'C2WidescreenFix.ini'
$ArtDir    = 'C2WidescreenFix.art'
$Games     = [ordered]@{
    NW  = @{ Dir = 'Cossacks II Napoleonic Wars';   Art = 'art';     Title = 'Cossacks II: Napoleonic Wars' }
    BFE = @{ Dir = 'Cossacks II Battle for Europe'; Art = 'art_bfe'; Title = 'Cossacks II: Battle for Europe' }
}
$ArtSrcDir = Join-Path $PSScriptRoot 'art'       # set per game before installing
$Latin1    = [Text.Encoding]::GetEncoding(28591)

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class C2FixNative
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Ansi)]
    static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);

    // mode -2 = resolution stored in the registry (what the desktop normally is), -1 = current
    public static int[] DisplaySize(int mode)
    {
        DEVMODE dm = new DEVMODE();
        dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(null, mode, ref dm)) return new int[] { 0, 0 };
        return new int[] { dm.dmPelsWidth, dm.dmPelsHeight };
    }
}
'@

function Say([string]$m) { Write-Host $m }

function Test-GameRoot([string]$p) {
    $p -and (Test-Path -LiteralPath (Join-Path $p 'engine.exe')) -and (Test-Path -LiteralPath (Join-Path $p 'settings.xml'))
}
function Test-GameRunning([string]$root) {
    try { $fs = [IO.File]::Open((Join-Path $root 'engine.exe'), 'Open', 'ReadWrite', 'None'); $fs.Close(); return $false }
    catch { return $true }
}
function Get-Product([string]$file) {
    if (Test-Path -LiteralPath $file) { return (Get-Item -LiteralPath $file).VersionInfo.ProductName }
    return $null
}
# files this fix puts next to engine.exe, with the ProductName that identifies each as ours
$OurFiles = [ordered]@{
    'dplayx.dll' = @{ Src = 'proxy\dplayx.dll';      Product = 'C2WidescreenFix' }
    'D3D8.dll'   = @{ Src = 'dgVoodoo2\D3D8.dll';    Product = 'dgVoodoo' }
    'DDraw.dll'  = @{ Src = 'dgVoodoo2\DDraw.dll';   Product = 'dgVoodoo' }
}
function Read-State([string]$root) {
    $st = @{}
    $p = Join-Path $root $StateName
    if (Test-Path -LiteralPath $p) {
        foreach ($l in [IO.File]::ReadAllLines($p)) { if ($l -match '^([^=]+)=(.*)$') { $st[$Matches[1]] = $Matches[2] } }
    }
    $st
}
function Write-State([string]$root, $st) {
    [IO.File]::WriteAllLines((Join-Path $root $StateName), [string[]]($st.Keys | Sort-Object | ForEach-Object { "$_=$($st[$_])" }))
}
# dgVoodoo.conf: "Key = value" inside [Section]
function Set-ConfKey([Collections.Generic.List[string]]$lines, [string]$section, [string]$key, [string]$value) {
    $in = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $s = $lines[$i].Trim()
        if ($s.StartsWith('[')) { $in = ($s -eq "[$section]"); continue }
        if ($in -and $s -match ('^' + [regex]::Escape($key) + '\s*=')) { $lines[$i] = $key.PadRight(37) + '= ' + $value; return }
    }
    throw "dgVoodoo.conf: немає параметра [$section] $key"
}
# settings.xml: <Tag>value</Tag>, first occurrence
function Get-XmlValue([string]$text, [string]$tag) {
    $m = [regex]::Match($text, "<$tag>([^<]*)</$tag>")
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}
function Set-XmlValue([string]$text, [string]$tag, [string]$value) {
    $re = New-Object regex "<$tag>[^<]*</$tag>"
    return $re.Replace($text, "<$tag>$value</$tag>", 1)
}

# picture -> 24-bit BMP of exactly w x h.  cover: fills the area and cuts off what does not fit; otherwise stretched
function Save-Scaled([string]$from, [string]$to, [int]$w, [int]$h, [bool]$cover) {
    $img = [Drawing.Image]::FromFile($from)
    try {
        $bmp = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            $g = [Drawing.Graphics]::FromImage($bmp)
            $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $attr = New-Object Drawing.Imaging.ImageAttributes
            $attr.SetWrapMode([Drawing.Drawing2D.WrapMode]::TileFlipXY)      # no dark fringe at the edges
            $sw = $w; $sh = $h
            if ($cover) {
                $k = [Math]::Max($w / $img.Width, $h / $img.Height)
                $sw = [int][Math]::Ceiling($img.Width * $k); $sh = [int][Math]::Ceiling($img.Height * $k)
            }
            $rect = New-Object Drawing.Rectangle ([int](($w - $sw) / 2)), ([int](($h - $sh) / 2)), $sw, $sh
            $g.DrawImage($img, $rect, 0, 0, $img.Width, $img.Height, [Drawing.GraphicsUnit]::Pixel, $attr)
            $g.Dispose()
            $bmp.Save($to, [Drawing.Imaging.ImageFormat]::Bmp)
        } finally { $bmp.Dispose() }
    } finally { $img.Dispose() }
}
# where the 1024x768 picture sits on the desktop (the same arithmetic as calc_view in dplayx.dll)
function Get-MenuBox([int]$dw, [int]$dh, [int]$scale) {
    $w = [int][Math]::Floor($dh * 1024 / 768); $h = $dh
    if ($w -gt $dw) { $w = $dw; $h = [int][Math]::Floor($dw * 768 / 1024) }
    $nw = [int][Math]::Floor(1024 * $scale / 100); $nh = [int][Math]::Floor(768 * $scale / 100)
    if ($scale -gt 0 -and $nw -lt $w -and $nh -le $h) { $w = $nw; $h = $nh }
    $w = $w -band (-bnot 1); $h = $h -band (-bnot 1)
    return @([int][Math]::Floor(($dw - $w) / 2), [int][Math]::Floor(($dh - $h) / 2), $w, $h)
}
# screens whose background is a sprite of Interf3\elements\background: a copy of the screen description in which that
# sprite is replaced by a picture file, so that the composed background can be used there as well
function Write-ScreenWithFile([string]$root, [string]$dst, [string]$xmlName, [int]$sprite, [string]$bgName) {
    $src = Join-Path $root "Dialogs\v\$xmlName"
    if (-not (Test-Path -LiteralPath $src)) { return $false }
    $text = [IO.File]::ReadAllText($src, $Latin1)
    $re = New-Object regex ('(?s)<GPPicture>(\s*)<dx>0</dx>\s*<dy>0</dy>\s*<FileID>INTERF3\\ELEMENTS\\BACKGROUND</FileID>\s*<SpriteID>' + $sprite + '</SpriteID>.*?(<Visible>.*?)</GPPicture>'), 'IgnoreCase'
    $m = $re.Match($text)
    if (-not $m.Success -or $m.Value -notmatch '<Width>1024</Width>\s*<Height>768</Height>') { return $false }
    $new = '<BitPicture>' + $m.Groups[1].Value + '<FileName>Interf3\background\' + $bgName + '.jpg</FileName>' + $m.Groups[1].Value + '<ActualSize>false</ActualSize>' + $m.Groups[1].Value + $m.Groups[2].Value + '</BitPicture>'
    $dlg = Join-Path $dst 'dlg'
    if (-not (Test-Path -LiteralPath $dlg)) { [void](New-Item -ItemType Directory -Path $dlg) }
    [IO.File]::WriteAllText((Join-Path $dlg $xmlName), $text.Substring(0, $m.Index) + $new + $text.Substring($m.Index + $m.Length), $Latin1)
    return $true
}
function Initialize-ArtComposer {
    if ('C2Art' -as [type]) { return }
    Add-Type -ReferencedAssemblies System.Drawing @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class C2Art {
    static Bitmap Draw(Image src, int sx, int sy, int sw, int sh, int w, int h) {
        Bitmap b = new Bitmap(w, h, PixelFormat.Format24bppRgb);
        using (Graphics g = Graphics.FromImage(b)) using (ImageAttributes a = new ImageAttributes()) {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            a.SetWrapMode(WrapMode.TileFlipXY);
            g.DrawImage(src, new Rectangle(0, 0, w, h), sx, sy, sw, sh, GraphicsUnit.Pixel, a);
        }
        return b;
    }
    // the menu frame in the size of the monitor, as a 32-bit top-down BMP with alpha (what dplayx.dll reads)
    public static void FrameBmp(string src, int w, int h, string outBmp) {
        using (Image i = Image.FromFile(src)) using (Bitmap b = new Bitmap(w, h, PixelFormat.Format32bppArgb)) {
            using (Graphics g = Graphics.FromImage(b)) using (ImageAttributes a = new ImageAttributes()) {
                g.Clear(Color.Transparent);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                a.SetWrapMode(WrapMode.TileFlipXY);
                g.DrawImage(i, new Rectangle(0, 0, w, h), 0, 0, i.Width, i.Height, GraphicsUnit.Pixel, a);
            }
            BitmapData d = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            byte[] px = new byte[w * 4];
            using (System.IO.FileStream f = System.IO.File.Create(outBmp)) using (System.IO.BinaryWriter wr = new System.IO.BinaryWriter(f)) {
                wr.Write((byte)'B'); wr.Write((byte)'M'); wr.Write(54 + w * 4 * h); wr.Write(0); wr.Write(54);
                wr.Write(40); wr.Write(w); wr.Write(-h); wr.Write((short)1); wr.Write((short)32); wr.Write(0); wr.Write(w * 4 * h); wr.Write(2835); wr.Write(2835); wr.Write(0); wr.Write(0);
                for (int y = 0; y < h; y++) { Marshal.Copy(new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), px, 0, w * 4); wr.Write(px); }
            }
            b.UnlockBits(d);
        }
    }
    static Bitmap Load(string path, int w, int h) { using (Image i = Image.FromFile(path)) return Draw(i, 0, 0, i.Width, i.Height, w, h); }
    // new menu background = the part of the desktop picture that lies behind the menu, with the interface elements of
    // the game's own background (white in the mask) on top.  Also writes what dplayx.dll needs: the background exactly
    // as the game will decode it (ref) and the mask.
    public static void Compose(string orig, string pano, string matte, int bx, int by, int bw, int bh, string outJpg, string outRef, string outMask) {
        const int W = 1024, H = 768;
        Rectangle r = new Rectangle(0, 0, W, H);
        using (Bitmap o = Load(orig, W, H)) using (Bitmap m = Load(matte, W, H)) {
            Bitmap p;
            using (Image pi = Image.FromFile(pano)) p = Draw(pi, bx, by, bw, bh, W, H);
            using (p) {
                BitmapData od = o.LockBits(r, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb), md = m.LockBits(r, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb),
                           pd = p.LockBits(r, ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
                byte[] ob = new byte[od.Stride], mb = new byte[md.Stride], pb = new byte[pd.Stride];
                for (int y = 0; y < H; y++) {
                    IntPtr pp = new IntPtr(pd.Scan0.ToInt64() + (long)y * pd.Stride);
                    Marshal.Copy(new IntPtr(od.Scan0.ToInt64() + (long)y * od.Stride), ob, 0, od.Stride);
                    Marshal.Copy(new IntPtr(md.Scan0.ToInt64() + (long)y * md.Stride), mb, 0, md.Stride);
                    Marshal.Copy(pp, pb, 0, pd.Stride);
                    for (int x = 0; x < W; x++) {
                        int a = mb[x * 3];
                        for (int c = 0; c < 3; c++) pb[x * 3 + c] = (byte)((ob[x * 3 + c] * a + pb[x * 3 + c] * (255 - a) + 127) / 255);
                    }
                    Marshal.Copy(pb, 0, pp, pd.Stride);
                }
                o.UnlockBits(od); m.UnlockBits(md); p.UnlockBits(pd);
                ImageCodecInfo enc = null;
                foreach (ImageCodecInfo c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") enc = c;
                using (EncoderParameters ep = new EncoderParameters(1)) { ep.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 95L); p.Save(outJpg, enc, ep); }
            }
            m.Save(outMask, ImageFormat.Bmp);
        }
        using (Bitmap j = Load(outJpg, W, H)) j.Save(outRef, ImageFormat.Bmp);
    }
}
'@
}
# pictures around the native-size menu: art\<name>.jpg|png|bmp of the package, <name> = a file of the game's
# Interf3\background (main_menu, options, ...) -> <game>\C2WidescreenFix.art\<name>.bmp + <name>.key.bmp (thumbnail
# of the game screen, by which dplayx.dll recognises it). art\_common.* is shown on every other 1024x768 screen of
# that folder.
# With art\matte\<name>.png (white = interface elements of the game's background) the menu is put straight onto
# the picture: bg\<name>.jpg is a new background for the game - the part of the picture that lies behind the menu,
# with those interface elements on top - which dplayx.dll hands to the game instead of its own file.
# With art\frame\<kind>.png (the menu frame redrawn for a wide screen, with transparency) and art\matte\<name>.panel.png
# (the mask reduced to the panel) the frame goes to the edges of the monitor: frame_<kind>.bmp in the size of the
# monitor, <name>.frame.txt naming the kind, and the game's background keeps only the panel.
# one menu screen: its frame at the monitor edges and its background on the picture $picBmp (the desktop picture the
# screen is shown on: its own or the shared one)
# $screenPath: the game's background when it is not Interf3\background\<name>.jpg; a .bmp is answered with a .bmp.
# art\matte\<name>.key.txt ("x,y,w,h" per line, 1024x768 pixels) limits the thumbnail to those areas - for a screen
# the game covers almost completely with its own drawing, so that only its edges can be recognised.
function Add-MenuScreen([string]$root, [string]$dst, [string]$srcDir, [string]$name, [string]$picBmp, [int]$dw, [int]$dh, [int]$scale, [bool]$frames, [string]$screenPath = '') {
    $frameOf = @{ main_menu = 'main'; single_menu = 'main'; options = 'panel'; profile = 'panel'; profile_create = 'panel'; game_select = 'panel'; single_battles = 'plain'; single_battles_2 = 'plain'; multi_back = 'panel' }
    $screen = if ($screenPath) { $screenPath } else { Join-Path $root "Interf3\background\$name.jpg" }
    $matte = Join-Path $srcDir "matte\$name.png"
    $kind = $frameOf[$name.ToLower()]
    $framePng = if ($kind) { Join-Path $srcDir "frame\$kind.png" } else { '' }
    $panel = Join-Path $srcDir "matte\$name.panel.png"
    if ($MenuOnPicture -ne 'On' -or -not (Test-Path -LiteralPath $matte)) { return }
    Initialize-ArtComposer
    if ($frames -and $kind -and (Test-Path -LiteralPath $framePng) -and (Test-Path -LiteralPath $panel)) {
        $matte = $panel
        $mon = if ($dw * 10 -ge $dh * 36) { [int][Math]::Floor($dw / 3) } else { $dw }      # triple-wide desktop: the middle monitor
        $bmp = Join-Path $dst "frame_$kind.bmp"
        if (-not (Test-Path -LiteralPath $bmp)) { [C2Art]::FrameBmp($framePng, $mon, $dh, $bmp) }
        [IO.File]::WriteAllText((Join-Path $dst "$name.frame.txt"), $kind, [Text.Encoding]::ASCII)
        $script:ArtFramed++
    }
    $bgDir = Join-Path $dst 'bg'
    if (-not (Test-Path -LiteralPath $bgDir)) { [void](New-Item -ItemType Directory -Path $bgDir) }
    $box = Get-MenuBox $dw $dh $scale
    [C2Art]::Compose($screen, $picBmp, $matte, $box[0], $box[1], $box[2], $box[3],
                     (Join-Path $bgDir "$name.jpg"), (Join-Path $dst "$name.ref.bmp"), (Join-Path $dst "$name.mask.bmp"))
    Save-Scaled (Join-Path $dst "$name.ref.bmp") (Join-Path $dst "$name.key.bmp") 64 48 $false
    if ([IO.Path]::GetExtension($screen) -ieq '.bmp') {
        Copy-Item -LiteralPath (Join-Path $dst "$name.ref.bmp") -Destination (Join-Path $bgDir "$name.bmp") -Force
        Remove-Item -LiteralPath (Join-Path $bgDir "$name.jpg") -Force
    }
    $keyTxt = Join-Path $srcDir "matte\$name.key.txt"
    if (Test-Path -LiteralPath $keyTxt) {
        $rects = @(Get-Content -LiteralPath $keyTxt | Where-Object { $_ -match '^\s*\d+\s*,\s*\d+\s*,\s*\d+\s*,\s*\d+' } | ForEach-Object { ,[int[]]($_.Trim().Split(',')[0..3]) })
        $keyBmp = Join-Path $dst "$name.key.bmp"
        $img = [Drawing.Image]::FromFile($keyBmp); $k = New-Object Drawing.Bitmap $img; $img.Dispose()
        for ($y = 0; $y -lt 48; $y++) { for ($x = 0; $x -lt 64; $x++) {
            $cx = $x * 16 + 8; $cy = $y * 16 + 8; $in = $false
            foreach ($r in $rects) { if ($cx -ge $r[0] -and $cx -lt $r[0] + $r[2] -and $cy -ge $r[1] -and $cy -lt $r[1] + $r[3]) { $in = $true; break } }
            if (-not $in) { $k.SetPixel($x, $y, [Drawing.Color]::FromArgb(255, 0, 255)) }
            elseif ($k.GetPixel($x, $y).ToArgb() -eq [Drawing.Color]::FromArgb(255, 0, 255).ToArgb()) { $k.SetPixel($x, $y, [Drawing.Color]::FromArgb(254, 0, 255)) }
        } }
        $k24 = $k.Clone((New-Object Drawing.Rectangle 0, 0, 64, 48), [Drawing.Imaging.PixelFormat]::Format24bppRgb); $k.Dispose()
        $k24.Save($keyBmp, [Drawing.Imaging.ImageFormat]::Bmp); $k24.Dispose()
    }
    $script:ArtOnPicture++
    # screens that take this background from a sprite pack
    if ($name -eq 'options') { [void](Write-ScreenWithFile $root $dst 'm_options.dialogssystem.xml' 8 'options') }
    if ($name -eq 'game_select') { [void](Write-ScreenWithFile $root $dst 'm_multi.dialogssystem.xml' 6 'game_select') }
    if ($name -eq 'single_battles') { [void](Write-ScreenWithFile $root $dst 'm_battles.dialogssystem.xml' 9 'single_battles') }
}
function Install-MenuArt([string]$root, [int]$dw, [int]$dh, [int]$scale, [bool]$frames) {
    $dst = Join-Path $root $ArtDir
    if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
    $srcDir = $script:ArtSrcDir
    if ($dw -le 0 -or -not (Test-Path -LiteralPath $srcDir)) { return 0 }
    Add-Type -AssemblyName System.Drawing
    $n = 0
    $pics = @(Get-ChildItem -LiteralPath $srcDir -File | Where-Object { $_.Extension -match '^\.(jpg|jpeg|png|bmp)$' } | Sort-Object Name)
    $own = @($pics | ForEach-Object { $_.BaseName.ToLower() })
    $common = $pics | Where-Object { $_.BaseName -eq '_common' } | Select-Object -First 1
    if ($common) {
        [void](New-Item -ItemType Directory -Path $dst)
        Save-Scaled $common.FullName (Join-Path $dst '_common.bmp') $dw $dh $true
        foreach ($bg in @(Get-ChildItem -LiteralPath (Join-Path $root 'Interf3\background') -Filter *.jpg -File | Sort-Object Name)) {
            if ($own -contains $bg.BaseName.ToLower() -or $n -ge 32) { continue }
            $img = [Drawing.Image]::FromFile($bg.FullName); $full = ($img.Width -eq 1024 -and $img.Height -eq 768); $img.Dispose()
            if (-not $full) { continue }
            Save-Scaled $bg.FullName (Join-Path $dst "$($bg.BaseName).key.bmp") 64 48 $false
            # Battle for Europe keeps its own, slightly different copies of some backgrounds for the strategic mode
            $alt = Join-Path $root "Interf3\TotalWarGraph\$($bg.Name)"
            Add-MenuScreen $root $dst $srcDir $bg.BaseName (Join-Path $dst '_common.bmp') $dw $dh $scale $frames $(if (Test-Path -LiteralPath $alt) { $alt } else { '' })
            $n++
        }
        # Battle for Europe: the strategic map, a frame on a dark painting
        $turnMap = Join-Path $root 'Interf3\TotalWarGraph\lva_Turn_Map.bmp'
        if ($n -lt 32 -and (Test-Path -LiteralPath $turnMap) -and (Test-Path -LiteralPath (Join-Path $srcDir 'matte\lva_Turn_Map.png')) -and $MenuOnPicture -eq 'On') {
            Add-MenuScreen $root $dst $srcDir 'lva_Turn_Map' (Join-Path $dst '_common.bmp') $dw $dh $scale $frames $turnMap
            $n++
        }
    }
    foreach ($src in $pics) {
        $name = $src.BaseName
        if ($name -eq '_common') { continue }
        $screen = Join-Path $root "Interf3\background\$name.jpg"
        if (-not (Test-Path -LiteralPath $screen)) { Say "[art] $($src.Name) пропущено: у грі немає Interf3\background\$name.jpg"; continue }
        if ($n -ge 32) { Say "[art] $($src.Name) пропущено: підтримується до 32 картин"; continue }
        if (-not (Test-Path -LiteralPath $dst)) { [void](New-Item -ItemType Directory -Path $dst) }
        Save-Scaled $screen (Join-Path $dst "$name.key.bmp") 64 48 $false
        Save-Scaled $src.FullName (Join-Path $dst "$name.bmp") $dw $dh $true
        Add-MenuScreen $root $dst $srcDir $name (Join-Path $dst "$name.bmp") $dw $dh $scale $frames
        $n++
    }
    return $n
}

# --------------------------------------------- install ---------------------------------------------
function Install-Fix([string]$root, [int]$w, [int]$h) {
    Say "Гра: $root"
    # The game keeps player profiles and campaign progress in Save\Battle\bmdat*.sav and does not create that folder
    # itself. Steam does not install empty folders, so in Napoleonic Wars it is missing and nothing is ever saved.
    $saveDir = Join-Path $root 'Save\Battle'
    if (-not (Test-Path -LiteralPath $saveDir)) {
        [void](New-Item -ItemType Directory -Path $saveDir -Force)
        Say "[save] створено папку Save\Battle: без неї гра не зберігає гравців і проходження"
    }
    if (Test-GameRunning $root) { throw "Гра запущена (engine.exe заблоковано) - закрийте її і спробуйте ще раз." }
    $st = Read-State $root

    # 1. libraries
    foreach ($name in $OurFiles.Keys) {
        $dst = Join-Path $root $name
        $prod = Get-Product $dst
        if ((Test-Path -LiteralPath $dst) -and ($prod -notlike ($OurFiles[$name].Product + '*'))) {
            if (-not (Test-Path -LiteralPath "$dst$BakExt")) { Move-Item -LiteralPath $dst -Destination "$dst$BakExt"; Say "[backup] сторонній $name збережено як $name$BakExt" }
        }
        Copy-Item -LiteralPath (Join-Path $Payload $OurFiles[$name].Src) -Destination $dst -Force
    }
    Say "[dll] dplayx.dll (шар виводу, ландшафт, панелі) та dgVoodoo2 2.87.8 (D3D8.dll, DDraw.dll) встановлено"

    # 2. dgVoodoo.conf (always rebuilt from the stock file)
    $conf = [Collections.Generic.List[string]](([IO.File]::ReadAllText((Join-Path $Payload 'dgVoodoo2\dgVoodoo.conf'), $Latin1)) -split "`r?`n")
    Set-ConfKey $conf 'General' 'CaptureMouse' 'false'            # the cursor is confined by dplayx.dll
    Set-ConfKey $conf 'General' 'KeepWindowAspectRatio' 'false'
    if ($MenuFilter -eq 'Off') {
        Set-ConfKey $conf 'General' 'ScalingMode' 'stretched'     # the picture fills the window made by dplayx.dll
    } else {
        # dplayx.dll creates the Direct3D device as a full-screen one; dgVoodoo shows it in a desktop-sized borderless
        # window (no display mode change) and scales the picture itself, keeping the proportions, with this filter
        Set-ConfKey $conf 'General' 'FullScreenMode' 'true'
        Set-ConfKey $conf 'General' 'ScalingMode' 'stretched_ar'
        Set-ConfKey $conf 'GeneralExt' 'FullscreenAttributes' 'fake'
        Set-ConfKey $conf 'GeneralExt' 'FreeMouse' 'true'         # mouse coordinates are translated by dplayx.dll
        Set-ConfKey $conf 'GeneralExt' 'Resampling' @{ Lanczos = 'lanczos-3'; Bicubic = 'bicubic'; Bilinear = 'bilinear' }[$MenuFilter]
    }
    Set-ConfKey $conf 'DirectX' 'VRAM' '2048'                     # the larger terrain cache needs texture memory
    Set-ConfKey $conf 'DirectX' 'dgVoodooWatermark' 'false'
    Set-ConfKey $conf 'DirectX' 'ForceVerticalSync' $(if ($VSync -eq 'On') { 'true' } else { 'false' })
    Set-ConfKey $conf 'DirectX' 'Antialiasing' $(if ($Antialiasing -eq 'Off') { 'appdriven' } else { $Antialiasing })
    Set-ConfKey $conf 'DirectX' 'Filtering' $(if ($Anisotropic -eq 0) { 'appdriven' } else { "$Anisotropic" })
    Set-ConfKey $conf 'DirectX' 'KeepFilterIfPointSampled' $(if ($Anisotropic -eq 0) { 'false' } else { 'true' })   # interface sprites drawn point-sampled stay crisp
    [IO.File]::WriteAllText((Join-Path $root 'dgVoodoo.conf'), ($conf -join "`r`n"), $Latin1)
    Say ("[dgvoodoo] vsync {0}, згладжування {1}, анізотропна фільтрація {2}, фільтр меню {3}" -f $VSync.ToLower(), $Antialiasing.ToLower(), $(if ($Anisotropic) { "${Anisotropic}x" } else { 'як у грі' }), $MenuFilter.ToLower())

    # the frame at the monitor edges needs the menu to fill the height of the screen, and the menu-on-picture files
    $useFrames = ($Menu -eq 'Native' -and $MenuFilter -ne 'Off' -and $MenuFrame -eq 'On' -and $MenuOnPicture -eq 'On' -and
                  (Test-Path -LiteralPath (Join-Path $script:ArtSrcDir 'frame')))
    $boxScale = if ($useFrames) { 0 } else { $MenuScale }

    # 3. settings of dplayx.dll
    [IO.File]::WriteAllLines((Join-Path $root $FixIni), [string[]]@(
        '; C2WidescreenFix - settings of dplayx.dll (rewritten by Install.bat)', '[fix]',
        '; 1 = no display mode changes; menus and videos keep their proportions in the middle of the desktop', 'DisplayLayer=1',
        '; 1 = game panels on the centre monitor when the picture is three monitors wide, 0 = at the screen edges',
        "HudCenter=$(if ($Hud -eq 'Center') { 1 } else { 0 })",
        '; width of the centre area in game pixels, 0 = one third of the screen', "HudWidth=$HudWidth",
        '; terrain cache size in chunks (the game: 128, too few for wide screens; 128 or less = leave the game alone)', 'TerrainCache=512',
        '; 1 = menus are scaled by dgVoodoo with its resampling filter (needs the dgVoodoo.conf written by Install.bat), 0 = by the window',
        "SharpScaling=$(if ($MenuFilter -eq 'Off') { 0 } else { 1 })",
        '; 1 = the 1024x768 screens (menus, videos) are shown unscaled in the middle of the desktop, with a backdrop around (needs SharpScaling=1)',
        "MenuNative=$(if ($Menu -eq 'Native' -and $MenuFilter -ne 'Off') { 1 } else { 0 })",
        '; size of that picture in percent: 100 = pixel for pixel, 0 = as large as fits (used with the frame at the monitor edges)', "MenuScale=$boxScale",
        '; sharpening of an enlarged picture in percent, 0 = off', "MenuSharpen=$MenuSharpen",
        '; 1 = the picture shows through the menu wherever the game draws nothing of its own (needs the files made by Install.bat)',
        "MenuOnPicture=$(if ($MenuOnPicture -eq 'On') { 1 } else { 0 })",
        '; 1 = the menu frame is drawn at the edges of the monitor (needs the files made by Install.bat)',
        "MenuFrame=$(if ($useFrames) { 1 } else { 0 })",
        '; largest address-space reservation (MB) the game''s memory manager may make at start; 0 = do not interfere.',
        '; Without a limit the game takes ~940 MB of its 2 GB and dies of memory shortage (seen on leaving a battle)',
        "GamePoolMB=$GamePool"
    ), [Text.Encoding]::ASCII)
    $desk = [C2FixNative]::DisplaySize(-2); if ($desk[0] -le 0) { $desk = [C2FixNative]::DisplaySize(-1) }
    $nArt = 0
    $script:ArtOnPicture = 0; $script:ArtFramed = 0
    if ($Menu -eq 'Native' -and $MenuFilter -ne 'Off') { $nArt = Install-MenuArt $root $desk[0] $desk[1] $boxScale $useFrames } else { [void](Install-MenuArt $root 0 0 100 $false) }
    Say ("[menu] {0}" -f $(if ($Menu -eq 'Native' -and $MenuFilter -ne 'Off') { "по центру екрана, розмір $(if ($boxScale) { "$boxScale%" } else { 'на всю висоту' }), картин для фону: $nArt, з них меню просто на картині: $script:ArtOnPicture, з рамкою по краях монітора: $script:ArtFramed" } else { 'збільшене на всю висоту екрана' }))
    Say ("[fix] панелі: {0}" -f $(if ($Hud -eq 'Center') { 'центральний монітор' } else { 'краї екрана' }))

    # 4. in-game resolution (settings.xml; the game also keeps a copy in mode.dat)
    if ($w -gt 0) {
        $xml = Join-Path $root 'settings.xml'
        $text = [IO.File]::ReadAllText($xml, $Latin1)
        if (-not $st.ContainsKey('OrigW')) { $st['OrigW'] = Get-XmlValue $text 'ScreenSizeX'; $st['OrigH'] = Get-XmlValue $text 'ScreenSizeY' }
        $text = Set-XmlValue (Set-XmlValue $text 'ScreenSizeX' "$w") 'ScreenSizeY' "$h"
        [IO.File]::WriteAllText($xml, $text, $Latin1)
        $md = Join-Path $root 'mode.dat'
        if (Test-Path -LiteralPath $md) {
            $v = @(([IO.File]::ReadAllText($md)).Trim() -split '\s+' | Where-Object { $_ -ne '' })
            if ($v.Count -ge 2 -and -not ($v | Where-Object { $_ -notmatch '^-?\d+$' })) {
                if (-not $st.ContainsKey('OrigModeW')) { $st['OrigModeW'] = $v[0]; $st['OrigModeH'] = $v[1] }
                $v[0] = "$w"; $v[1] = "$h"
                [IO.File]::WriteAllText($md, ($v -join ' '), [Text.Encoding]::ASCII)
            }
        }
        Say "[mode] ігрова роздільність ${w}x${h}"
    }
    $st['Version'] = '1.5'
    Write-State $root $st
}

# --------------------------------------------- restore ---------------------------------------------
function Restore-Fix([string]$root) {
    Say "Гра: $root"
    # The game keeps player profiles and campaign progress in Save\Battle\bmdat*.sav and does not create that folder
    # itself. Steam does not install empty folders, so in Napoleonic Wars it is missing and nothing is ever saved.
    $saveDir = Join-Path $root 'Save\Battle'
    if (-not (Test-Path -LiteralPath $saveDir)) {
        [void](New-Item -ItemType Directory -Path $saveDir -Force)
        Say "[save] створено папку Save\Battle: без неї гра не зберігає гравців і проходження"
    }
    if (Test-GameRunning $root) { throw "Гра запущена (engine.exe заблоковано) - закрийте її і спробуйте ще раз." }
    $st = Read-State $root
    foreach ($name in $OurFiles.Keys) {
        $dst = Join-Path $root $name
        if ((Get-Product $dst) -like ($OurFiles[$name].Product + '*')) { Remove-Item -LiteralPath $dst -Force }
        if ((Test-Path -LiteralPath "$dst$BakExt") -and -not (Test-Path -LiteralPath $dst)) { Move-Item -LiteralPath "$dst$BakExt" -Destination $dst; Say "[restore] $name повернуто з бекапу" }
    }
    foreach ($name in @('dgVoodoo.conf', $FixIni, 'C2WidescreenFix.log')) {
        $p = Join-Path $root $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    }
    $art = Join-Path $root $ArtDir
    if (Test-Path -LiteralPath $art) { Remove-Item -LiteralPath $art -Recurse -Force }
    Say "[dll] dplayx.dll, dgVoodoo2 та їхні налаштування видалено"
    if ($st.ContainsKey('OrigW')) {
        $xml = Join-Path $root 'settings.xml'
        $text = [IO.File]::ReadAllText($xml, $Latin1)
        [IO.File]::WriteAllText($xml, (Set-XmlValue (Set-XmlValue $text 'ScreenSizeX' $st['OrigW']) 'ScreenSizeY' $st['OrigH']), $Latin1)
        Say "[mode] роздільність у settings.xml повернуто до $($st['OrigW'])x$($st['OrigH'])"
    }
    if ($st.ContainsKey('OrigModeW')) {
        $md = Join-Path $root 'mode.dat'
        if (Test-Path -LiteralPath $md) {
            $v = @(([IO.File]::ReadAllText($md)).Trim() -split '\s+' | Where-Object { $_ -ne '' })
            if ($v.Count -ge 2) { $v[0] = $st['OrigModeW']; $v[1] = $st['OrigModeH']; [IO.File]::WriteAllText($md, ($v -join ' '), [Text.Encoding]::ASCII) }
        }
    }
    $sp = Join-Path $root $StateName
    if (Test-Path -LiteralPath $sp) { Remove-Item -LiteralPath $sp -Force }
}

# ------------------------------------------- locate the games -------------------------------------------
# which of the two games lives in a folder (Battle for Europe has the guard units)
function Get-GameKey([string]$root) { if (Test-Path -LiteralPath (Join-Path $root 'UnitsGuardMD')) { 'BFE' } else { 'NW' } }
function Find-Game([string]$key) {
    $cands = @((Split-Path -Parent $PSScriptRoot))
    try {
        $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath
        if ($steam) {
            $libs = @($steam)
            $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
            if (Test-Path -LiteralPath $vdf) {
                $libs += [regex]::Matches((Get-Content -Raw -LiteralPath $vdf), '"path"\s+"([^"]+)"') |
                         ForEach-Object { $_.Groups[1].Value -replace '\\\\', '\' }
            }
            $cands += $libs | ForEach-Object { Join-Path $_ "steamapps\common\$($Games[$key].Dir)" }
        }
    } catch { }
    foreach ($c in $cands) { if ((Test-GameRoot $c) -and (Get-GameKey $c) -eq $key) { return (Resolve-Path -LiteralPath $c).Path } }
    return $null
}
$targets = @()        # game folders to work on
if ($GamePath) {
    if (-not (Test-GameRoot $GamePath)) { throw "У '$GamePath' не знайдено engine.exe та settings.xml" }
    $targets += (Resolve-Path -LiteralPath $GamePath).Path
} else {
    $keys = if ($Game -eq 'Both') { @('NW', 'BFE') } else { @($Game) }
    # a package unpacked into a game folder serves that game, whatever -Game says by default
    $here = Split-Path -Parent $PSScriptRoot
    if (-not $PSBoundParameters.ContainsKey('Game') -and (Test-GameRoot $here)) { $keys = @(Get-GameKey $here) }
    foreach ($k in $keys) {
        $r = Find-Game $k
        if ($r) { $targets += $r } else { Say "[skip] $($Games[$k].Title): гру не знайдено" }
    }
    if (-not $targets.Count) { throw 'Гру не знайдено. Розпакуйте фікс у папку гри або вкажіть -GamePath "E:\...\Cossacks II Napoleonic Wars"' }
}

if ($Restore) {
    foreach ($root in $targets) { Restore-Fix $root; Say "" }
    Say "Готово. Оригінальні файли гри не змінювались, тож перевірка цілісності в Steam не потрібна."
    return
}

# ---------------------------------------- validate parameters ----------------------------------------
$w = 0; $h = 0
if ($Resolution -and $Resolution -ne 'none') {
    if ($Resolution -eq 'auto') {
        # the registry value: a game that was killed can leave the desktop in 1024x768
        $d = [C2FixNative]::DisplaySize(-2); if ($d[0] -le 0) { $d = [C2FixNative]::DisplaySize(-1) }
        $w = $d[0]; $h = $d[1]
        if ($w -le 0) { throw "Не вдалося визначити роздільність екрана - вкажіть -Resolution 5760x1200" }
    } elseif ($Resolution -match '^\s*(\d+)\s*[xX]\s*(\d+)\s*$') { $w = [int]$Matches[1]; $h = [int]$Matches[2] }
    else { throw "-Resolution має бути у форматі 5760x1200, auto або none" }
    if ($w -lt 1024 -or $h -lt 768) { throw "-Resolution: мінімум 1024x768" }
}
if ($HudWidth -lt 0) { throw "-HudWidth не може бути від'ємним" }
foreach ($f in @('proxy\dplayx.dll', 'dgVoodoo2\D3D8.dll', 'dgVoodoo2\DDraw.dll', 'dgVoodoo2\dgVoodoo.conf')) {
    if (-not (Test-Path -LiteralPath (Join-Path $Payload $f))) { throw "У пакеті бракує файлу payload\$f - розпакуйте архів повністю." }
}

foreach ($root in $targets) {
    $key = Get-GameKey $root
    $script:ArtSrcDir = Join-Path $PSScriptRoot $Games[$key].Art
    Say "== $($Games[$key].Title)"
    Install-Fix $root $w $h
    Say ""
}
Say "[done] Готово. Запускайте гру зі Steam як звичайно."
