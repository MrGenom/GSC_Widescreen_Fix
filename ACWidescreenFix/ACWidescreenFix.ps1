<#
  American Conquest / American Conquest: Fight Back (Steam) - Widescreen / Triple-monitor fix  v1.4
  Інсталятор. Запускається через Install.bat / Uninstall.bat.

  Параметри:
    -Resolution WxH     ігрова роздільність; "auto" (за замовч.) = роздільність робочого столу, "none" = не чіпати.
                        Менша роздільність того самого формату (напр. 3840x800 на столі 5760x1200) розтягується
                        на весь стіл - юніти більші
    -Shader On|Off      власний шейдер якості (різкість + кольори); Off = стандартний catmull-rom
    -Sharpen <0..1>     сила різкості, за замовч. 0.5 (0 = вимкнено)
    -Saturation <x>     насиченість, за замовч. 1.12 (1.0 = оригінал)
    -Contrast <x>       контраст, за замовч. 1.04 (1.0 = оригінал)
    -VSync On|Off       вертикальна синхронізація, за замовч. On
    -Renderer <r>       opengl (за замовч., потрібен для шейдерів) | direct3d9 | gdi | auto
    -ScrollSpeed <n>    швидкість прокрутки карти краями екрана 2..40 (у грі максимум 10; 0 = не змінювати)
    -Hud Center|Edges   панелі гри на центральному моніторі (за замовч., лише для екранів на три монітори) чи по краях
    -HudWidth <px>      ширина центральної зони для панелей в ігрових пікселях (0 = третина екрана)
    -DragScroll On|Off  прокрутка карти перетягуванням із затиснутою середньою кнопкою миші, за замовч. On
    -SideArt Menu|Always|Off  заповнення чорних полів обабіч картинки: лише в меню (за замовч.), завжди, ніколи
    -SideDim <0..100>   яскравість цього заповнення у відсотках, за замовч. 55
    -CenterArt On|Off   власний фон головного меню з SideArt\center.png (.jpg) на центральному моніторі, за замовч. On
    -ScreenArt On|Off   панорами з пакета для екранів меню (головне меню, кампанії, місії, випадкова карта тощо), за замовч. On
    -Game AC|FB|Both    яку гру патчити, якщо фікс лежить не в папці гри (за замовч. Auto)
    -GamePath <dir>     папка гри (де лежить DMCR.EXE), якщо не знайдено автоматично
    -NoAdmin            запускати гру без прав адміністратора (без запиту UAC)
    -Restore            видалити фікс
#>
[CmdletBinding()]
param(
    [string]$GamePath = "",
    [ValidateSet('Auto', 'AC', 'FB', 'Both')][string]$Game = 'Auto',
    [string]$Resolution = "auto",
    [ValidateSet('On', 'Off')][string]$Shader = 'On',
    [double]$Sharpen = 0.5,
    [double]$Saturation = 1.12,
    [double]$Contrast = 1.04,
    [ValidateSet('On', 'Off')][string]$VSync = 'On',
    [ValidateSet('opengl', 'direct3d9', 'gdi', 'auto')][string]$Renderer = 'opengl',
    [int]$ScrollSpeed = 0,
    [ValidateSet('Center', 'Edges')][string]$Hud = 'Center',
    [int]$HudWidth = 0,
    [ValidateSet('On', 'Off')][string]$DragScroll = 'On',
    [ValidateSet('Menu', 'Always', 'Off')][string]$SideArt = 'Menu',
    [int]$SideDim = 55,
    [ValidateSet('On', 'Off')][string]$CenterArt = 'On',
    [ValidateSet('On', 'Off')][string]$ScreenArt = 'On',
    [switch]$NoAdmin,
    [switch]$Restore
)
$ErrorActionPreference = 'Stop'

$Payload    = Join-Path $PSScriptRoot 'payload'
$BakExt     = '.acfix.bak'
$StateName  = 'ACWidescreenFix.state'
$FixIniName = 'ACWidescreenFix.ini'     # settings read by our dplayx.dll
$MaxEngineWidth = 8160   # limit of the patched fog buffer (255 columns of 32 px); stock engine: 4096
# The name must contain "catmull-rom-bilinear": cnc-ddraw then treats it as an upscaler and skips it when the picture
# is shown 1:1. An extra shader pass on surfaces wider than 4096 px makes its OpenGL renderer fall back to software.
$OurShader  = 'acfix-catmull-rom-bilinear.glsl'
$OldShader  = 'acfix-bilinear.glsl'
$StockShader = 'Shaders\interpolation\catmull-rom-bilinear.glsl'
$LayersKey  = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
# "!" is required: Windows' own compatibility database demands elevation for DMCR.EXE when gw_server.dll
# lies next to it, and a plain RUNASINVOKER layer does not override a database entry.
$LayerValue = '~ !RUNASINVOKER'
$GameDirs   = @{ AC = 'American Conquest'; FB = 'American Conquest - Fight Back' }
$Latin1     = [Text.Encoding]::GetEncoding(28591)
$Inv        = [Globalization.CultureInfo]::InvariantCulture

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AcFixNative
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

    // real (not DPI-scaled) resolution of the primary display
    public static int[] DesktopSize()
    {
        DEVMODE dm = new DEVMODE();
        dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(null, -1, ref dm)) return new int[] { 0, 0 };
        return new int[] { dm.dmPelsWidth, dm.dmPelsHeight };
    }
}
'@

function Say([string]$m) { Write-Host $m }

# ----------------------------------- ini helpers (CRLF, Latin-1) -----------------------------------
function Read-Lines([string]$path) {
    , [Collections.Generic.List[string]](([IO.File]::ReadAllText($path, $Latin1)) -split "`r?`n")
}
function Write-Lines([string]$path, $lines) {
    [IO.File]::WriteAllText($path, ($lines -join "`r`n"), $Latin1)
}
# sets key=value inside [section]; the section must exist
function Set-IniKey($lines, [string]$section, [string]$key, [string]$value) {
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i].Trim() -eq "[$section]") { $start = $i; break } }
    if ($start -lt 0) {
        while ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -eq '') { $lines.RemoveAt($lines.Count - 1) }
        $lines.Add(''); $lines.Add("[$section]"); $lines.Add("$key=$value"); $lines.Add('')
        return
    }
    $end = $lines.Count
    for ($i = $start + 1; $i -lt $lines.Count; $i++) { if ($lines[$i].Trim().StartsWith('[')) { $end = $i; break } }
    for ($i = $start + 1; $i -lt $end; $i++) {
        if ($lines[$i].StartsWith("$key=")) { $lines[$i] = "$key=$value"; return }
    }
    $at = $end
    while ($at - 1 -gt $start -and $lines[$at - 1].Trim() -eq '') { $at-- }
    # keep comment lines that describe the next section attached to it
    while ($at - 1 -gt $start -and $lines[$at - 1].TrimStart().StartsWith(';')) { $at-- }
    while ($at - 1 -gt $start -and $lines[$at - 1].Trim() -eq '') { $at-- }
    $lines.Insert($at, "$key=$value")
}

# ------------------------------------------ small helpers ------------------------------------------
function Test-GameRoot([string]$p) {
    $p -and (Test-Path -LiteralPath (Join-Path $p 'DMCR.EXE')) -and (Test-Path -LiteralPath (Join-Path $p 'mdraw.dll'))
}
# files this fix installs: cnc-ddraw itself and our dplayx.dll proxy (earlier builds shipped cnc-ddraw's own proxy)
function Test-IsCncDdraw([string]$dll) {
    (Test-Path -LiteralPath $dll) -and ((Get-Item -LiteralPath $dll).VersionInfo.ProductName -in @('cnc-ddraw', 'ACWidescreenFix'))
}
function Test-GameRunning([string]$root) {
    try { $fs = [IO.File]::Open((Join-Path $root 'DMCR.EXE'), 'Open', 'ReadWrite', 'None'); $fs.Close(); return $false }
    catch { return $true }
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
function Read-ModeDat([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $v = @(([IO.File]::ReadAllText($path)).Trim() -split '\s+' | Where-Object { $_ -ne '' })
    if ($v.Count -ne 10 -or ($v | Where-Object { $_ -notmatch '^-?\d+$' })) { return $null }
    , $v
}
function Write-ModeDat([string]$path, $v) { [IO.File]::WriteAllText($path, ($v -join ' '), [Text.Encoding]::ASCII) }

function Set-NoAdminLayer([string]$root, [bool]$on) {
    $exe = Join-Path $root 'DMCR.EXE'
    $cur = $null
    if (Test-Path $LayersKey) {
        $props = Get-ItemProperty -Path $LayersKey -ErrorAction SilentlyContinue
        $cur = $props.$exe
        # early builds of the fix put an (ineffective) entry on the launch helper
        $old = Join-Path $root 'dmln.exe'
        if ($props.$old -eq '~ RUNASINVOKER') { Remove-ItemProperty -Path $LayersKey -Name $old -ErrorAction SilentlyContinue }
    }
    if ($on) {
        if (-not (Test-Path $LayersKey)) { New-Item -Path $LayersKey -Force | Out-Null }
        New-ItemProperty -Path $LayersKey -Name $exe -Value $LayerValue -PropertyType String -Force | Out-Null
        Say "[uac] Гра запускатиметься без прав адміністратора (без запиту UAC)"
    } elseif ($cur -eq $LayerValue) {
        Remove-ItemProperty -Path $LayersKey -Name $exe -ErrorAction SilentlyContinue
        Say "[uac] Запуск без прав адміністратора вимкнено (як в оригіналі)"
    }
}

# ------------------------------------------- side pictures -------------------------------------------
# The user puts wide.png (one panorama for the whole desktop) or left.png / right.png (also .jpg) into
# <game>\SideArt. They are converted here into left.bmp / right.bmp of exactly the size of the black bars
# beside the 1024x768 menu; our dplayx.dll only shows the bitmaps. Returns $true if bitmaps were written.
function Convert-SideArt([string]$root) {
    $dir = Join-Path $root 'SideArt'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $d = [AcFixNative]::DesktopSize(); $dw = $d[0]; $dh = $d[1]
    $bar = [int][math]::Floor(($dw - [math]::Floor($dh * 4 / 3)) / 2)
    [IO.File]::WriteAllLines((Join-Path $dir 'README.txt'), [string[]]@(
        'Your own pictures for the game menus:', '',
        "  center.png new background of the MAIN MENU, shown at full height on the centre of the desktop (best: a",
        "             4:3 or wider remake of the original menu picture, ${dh} px high; menu items are drawn over it)",
        "  wide.png   one panorama for the whole desktop (${dw}x${dh}); the game menu covers its middle part",
        "  left.png   picture left of the menu  (${bar}x${dh})", "  right.png  picture right of the menu (${bar}x${dh})", '',
        '.jpg works too. Other sizes are scaled to fill the area, keeping proportions. left/right win over wide.',
        'After adding or changing pictures run Install.bat again: it writes left.bmp / right.bmp, which the game',
        'actually shows. Without pictures the fix shows a blurred continuation of the current menu picture.'), [Text.Encoding]::ASCII)
    $pick = { param($n) foreach ($e in 'png', 'jpg', 'jpeg') { $p = Join-Path $dir "$n.$e"; if (Test-Path -LiteralPath $p) { return $p } } }
    $wide = & $pick 'wide'; $left = & $pick 'left'; $right = & $pick 'right'; $center = & $pick 'center'
    if (-not ($wide -or $left -or $right -or $center)) { return $false }
    Add-Type -AssemblyName System.Drawing
    $made = $false
    if ($center) {
        # scaled to the desktop height, proportions kept; must be at least as wide as the 4:3 menu
        $img = [Drawing.Image]::FromFile($center)
        try {
            $cw = [int]([math]::Round($img.Width * $dh / $img.Height / 2) * 2)
            $menuW = [int][math]::Floor($dh * 4 / 3)
            if ($cw -lt $menuW) { Say "[art] center: картинка вужча за меню (потрібно 4:3 або ширше) - пропущено" }
            else {
                if ($cw -gt [math]::Min($dw, 4096)) { $cw = [math]::Min($dw, 4096) -band -2 }
                $bmp = New-Object Drawing.Bitmap $cw, $dh, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
                $g = [Drawing.Graphics]::FromImage($bmp)
                $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
                $sw = $cw * $img.Height / $dh
                $srcRect = New-Object Drawing.RectangleF ([single](($img.Width - $sw) / 2)), 0, ([single]$sw), $img.Height
                $g.DrawImage($img, (New-Object Drawing.RectangleF 0, 0, $cw, $dh), $srcRect, [Drawing.GraphicsUnit]::Pixel)
                $g.Dispose()
                $bmp.Save((Join-Path $dir 'center.bmp'), [Drawing.Imaging.ImageFormat]::Bmp); $bmp.Dispose()
                $made = $true
                Say ("[art] center.bmp ({0}x{1}) з {2} - фон головного меню" -f $cw, $dh, (Split-Path -Leaf $center))
            }
        } finally { $img.Dispose() }
    }
    if (-not ($wide -or $left -or $right)) { return $made }
    if ($bar -lt 48) { Say "[art] на цьому екрані меню займає майже всю ширину - бокові картинки не потрібні"; return $made }
    foreach ($side in 'left', 'right') {
        $own = if ($side -eq 'left') { $left } else { $right }
        $src = if ($own) { $own } else { $wide }
        if (-not $src) { continue }
        $img = [Drawing.Image]::FromFile($src)
        try {
            if ($own) {
                # fill the bar; keep the edge that touches the menu
                $k = [math]::Max($bar / $img.Width, $dh / $img.Height)
                $sw = $bar / $k; $sh = $dh / $k
                $sx = if ($side -eq 'left') { $img.Width - $sw } else { 0 }
                $sy = ($img.Height - $sh) / 2
            } else {
                # panorama scaled to cover the desktop, then the part that lies under this bar
                $k = [math]::Max($dw / $img.Width, $dh / $img.Height)
                $sw = $bar / $k; $sh = $dh / $k
                $ox = ($img.Width - $dw / $k) / 2
                $sx = if ($side -eq 'left') { $ox } else { $ox + ($dw - $bar) / $k }
                $sy = ($img.Height - $sh) / 2
            }
            $bmp = New-Object Drawing.Bitmap $bar, $dh, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
            $g = [Drawing.Graphics]::FromImage($bmp)
            $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
            $dst = New-Object Drawing.RectangleF 0, 0, $bar, $dh
            $srcRect = New-Object Drawing.RectangleF ([single]$sx), ([single]$sy), ([single]$sw), ([single]$sh)
            $g.DrawImage($img, $dst, $srcRect, [Drawing.GraphicsUnit]::Pixel)
            $g.Dispose()
            $bmp.Save((Join-Path $dir "$side.bmp"), [Drawing.Imaging.ImageFormat]::Bmp); $bmp.Dispose()
            $made = $true
            Say ("[art] {0}.bmp ({1}x{2}) з {3}" -f $side, $bar, $dh, (Split-Path -Leaf $src))
        } finally { $img.Dispose() }
    }
    return $made
}

# --------------------------------------------- install ---------------------------------------------
# Pictures for the individual menu screens: art\<ac|fb>\ and art\common\ of the package hold, per screen,
# <ID>_center.jpg, <ID>_left.jpg, <ID>_right.jpg (the panorama cut for a 16:10 centre and the two bars beside it) and,
# for some screens, <ID>_rects.txt (areas that always show the game's own frame, e.g. map previews). dplayx.dll reads
# the pictures as BMP from <game>\SideArt. No picture of the game itself is shipped: the fix takes the background it
# compares frames with from the running game.
# A user picture SideArt\center.* keeps the main menu for itself. Returns the number of screens installed.
function Install-ScreenArt([string]$root, [bool]$on) {
    $dir = Join-Path $root 'SideArt'
    # "_ref.bmp" is what early builds of 1.4 installed
    if (Test-Path -LiteralPath $dir) { Get-ChildItem -LiteralPath $dir -File | Where-Object { $_.Name -match '^[0-9A-Fa-f]{8}_((center|left|right|ref)\.bmp|rects\.txt)$' } | Remove-Item -Force }
    if (-not $on) { return 0 }
    $key = if (Test-Path -LiteralPath (Join-Path $root 'ScenarioEditor.exe')) { 'fb' } else { 'ac' }
    $mainId = @{ ac = 'C9485FFD'; fb = '05DF8217' }[$key]
    $src = @(foreach ($d in @($key, 'common')) { $p = Join-Path $PSScriptRoot "art\$d"; if (Test-Path -LiteralPath $p) { Get-ChildItem -LiteralPath $p -File | Where-Object { $_.Name -match '^[0-9A-Fa-f]{8}_(center|left|right)\.(jpg|png)$' } } })
    $rects = @(foreach ($d in @($key, 'common')) { $p = Join-Path $PSScriptRoot "art\$d"; if (Test-Path -LiteralPath $p) { Get-ChildItem -LiteralPath $p -File | Where-Object { $_.Name -match '^[0-9A-Fa-f]{8}_rects\.txt$' } } })
    if (-not $src.Count) { return 0 }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $userCenter = @('png', 'jpg', 'jpeg' | ForEach-Object { Join-Path $dir "center.$_" } | Where-Object { Test-Path -LiteralPath $_ }).Count -gt 0
    $userSides = @('wide', 'left', 'right' | ForEach-Object { $n = $_; 'png', 'jpg', 'jpeg' | ForEach-Object { Join-Path $dir "$n.$_" } } | Where-Object { Test-Path -LiteralPath $_ }).Count -gt 0
    Add-Type -AssemblyName System.Drawing
    $ids = @{}
    foreach ($f in $src) {
        $id = $f.BaseName.Substring(0, 8).ToUpper()
        if ($userCenter -and $id -eq $mainId) { continue }
        $img = [Drawing.Image]::FromFile($f.FullName)
        try {
            $bmp = New-Object Drawing.Bitmap $img.Width, $img.Height, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
            $g = [Drawing.Graphics]::FromImage($bmp); $g.DrawImage($img, 0, 0, $img.Width, $img.Height); $g.Dispose()
            $out = Join-Path $dir ($id + $f.BaseName.Substring(8).ToLower() + '.bmp')
            $bmp.Save($out, [Drawing.Imaging.ImageFormat]::Bmp); $bmp.Dispose()
            # the bars of the main menu also serve the screens that have no pictures of their own
            if (-not $userSides -and $id -eq $mainId -and $f.BaseName -match '_(left|right)$') { Copy-Item -LiteralPath $out -Destination (Join-Path $dir ($Matches[1] + '.bmp')) -Force; $script:DefaultBars = $true }
        } finally { $img.Dispose() }
        $ids[$id] = 1
    }
    foreach ($f in $rects) { $id = $f.BaseName.Substring(0, 8).ToUpper(); if ($ids.ContainsKey($id)) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $dir ($id + '_rects.txt')) -Force } }
    return $ids.Count
}

function Install-Fix([string]$root, [int]$w, [int]$h) {
    Say ""
    Say "Гра: $root"
    if (Test-GameRunning $root) { throw "Гра запущена (DMCR.EXE заблоковано) - закрийте її і спробуйте ще раз." }
    $st = Read-State $root

    # 1. cnc-ddraw + proxy (the game's own mdraw.dll is left untouched; dplayx.dll proxy redirects it)
    $files = [ordered]@{
        'ddraw.dll'            = Join-Path $Payload 'cnc-ddraw\ddraw.dll'
        'dplayx.dll'           = Join-Path $Payload 'proxy\dplayx.dll'
        'cnc-ddraw config.exe' = Join-Path $Payload 'cnc-ddraw\cnc-ddraw config.exe'
    }
    foreach ($name in $files.Keys) {
        $dst = Join-Path $root $name
        if ($name -like '*.dll' -and (Test-Path -LiteralPath $dst) -and -not (Test-IsCncDdraw $dst)) {
            if (-not (Test-Path -LiteralPath "$dst$BakExt")) {
                Move-Item -LiteralPath $dst -Destination "$dst$BakExt"
                Say "[backup] сторонній $name збережено як $name$BakExt"
            }
        }
        Copy-Item -LiteralPath $files[$name] -Destination $dst -Force
    }
    Say "[ddraw] cnc-ddraw 7.1.0.0 + проксі dplayx.dll цього фіксу встановлено; оригінальні файли гри не змінюються"

    # 1b. settings of our dplayx.dll
    $sideVal = @{ Off = 0; Menu = 1; Always = 2 }[$SideArt]
    $fixIni = @(
        '; ACWidescreenFix - settings of dplayx.dll (rewritten by Install.bat)', '[fix]',
        '; 1 = game panels on the centre monitor when the picture is three monitors wide, 0 = at the screen edges',
        "HudCenter=$(if ($Hud -eq 'Center') { 1 } else { 0 })",
        '; width of the centre area in game pixels, 0 = one third of the screen', "HudWidth=$HudWidth",
        '; 1 = hold the middle mouse button and drag to scroll the map', "DragScroll=$(if ($DragScroll -eq 'On') { 1 } else { 0 })",
        '; art in the black bars beside the picture: 0 = off, 1 = menus only, 2 = always', "SideArt=$sideVal",
        '; brightness of the live side art, percent', "SideDim=$SideDim",
        '; 1 = SideArt\center.bmp replaces the main menu background', "CenterArt=$(if ($CenterArt -eq 'On') { 1 } else { 0 })")
    [IO.File]::WriteAllLines((Join-Path $root $FixIniName), [string[]]$fixIni, [Text.Encoding]::ASCII)
    if (Convert-SideArt $root) { $st['ArtBmp'] = '1' }
    $script:DefaultBars = $false
    $nScreens = Install-ScreenArt $root ($ScreenArt -eq 'On' -and $CenterArt -eq 'On')
    if ($script:DefaultBars) { $st['ArtBmp'] = '1' }
    if ($nScreens) { $st['ScreenArt'] = '1'; Say "[art] панорами для екранів меню: $nScreens" }
    Say ("[fix] панелі: {0}; перетягування карти середньою кнопкою: {1}; бокові поля: {2}" -f $(if ($Hud -eq 'Center') { 'центральний монітор' } else { 'краї екрана' }), $DragScroll.ToLower(), $SideArt.ToLower())

    # 2. shaders
    $shDir = Join-Path $root 'Shaders'
    Copy-Item -Path (Join-Path $Payload 'cnc-ddraw\Shaders') -Destination $root -Recurse -Force
    $src = [IO.File]::ReadAllText((Join-Path $Payload $OurShader))
    $vals = @{ ACFIX_SHARPEN = $Sharpen; ACFIX_SATURATION = $Saturation; ACFIX_CONTRAST = $Contrast }
    foreach ($k in $vals.Keys) {
        $src = [regex]::Replace($src, "(?m)^#define $k\s+\S+", ("#define $k " + $vals[$k].ToString('0.00##', $Inv)))
    }
    [IO.File]::WriteAllText((Join-Path $shDir $OurShader), $src, (New-Object Text.UTF8Encoding $false))
    $oldSh = Join-Path $shDir $OldShader
    if (Test-Path -LiteralPath $oldSh) { Remove-Item -LiteralPath $oldSh -Force }
    $shaderPath = if ($Shader -eq 'On') { "Shaders\$OurShader" } else { $StockShader }
    if ($Shader -eq 'On' -and $Renderer -notin @('opengl', 'auto')) { Say "[shader] УВАГА: шейдери працюють лише з -Renderer opengl" }

    # 3. ddraw.ini (existing file is kept, only our keys are set)
    $ini = Join-Path $root 'ddraw.ini'
    if (-not (Test-Path -LiteralPath $ini)) { Copy-Item -LiteralPath (Join-Path $Payload 'cnc-ddraw\ddraw.ini') -Destination $ini }
    $lines = Read-Lines $ini
    $set = [ordered]@{
        fullscreen   = 'true'      # fullscreen + windowed = borderless, scaled to the desktop
        windowed     = 'true'
        maintas      = 'true'      # 1024x768 menus keep 4:3 and stay on the centre monitor
        vsync        = $(if ($VSync -eq 'On') { 'true' } else { 'false' })
        maxfps       = '-1'
        renderer     = $Renderer
        shader       = $shaderPath
        savesettings = '0'
    }
    foreach ($k in $set.Keys) { Set-IniKey $lines 'ddraw' $k $set[$k] }
    Set-IniKey $lines 'DMCR' 'resolutions' '2'
    if ($w -gt 0) { Set-IniKey $lines 'DMCR' 'inject_resolution' "${w}x${h}" }
    Write-Lines $ini $lines
    Say ("[ini] ddraw.ini: borderless, збереження пропорцій меню, vsync {0}, рендер {1}, шейдер {2}" -f $VSync.ToLower(), $Renderer, $shaderPath)
    if ($Shader -eq 'On') {
        Say ("[shader] різкість {0}, насиченість {1}, контраст {2}" -f $Sharpen.ToString($Inv), $Saturation.ToString($Inv), $Contrast.ToString($Inv))
    }

    # 4. mode.dat: "<W> <H> ..." - in-game resolution (menus are always 1024x768)
    $md = Join-Path $root 'mode.dat'
    $v = Read-ModeDat $md
    if ($v) {
        if (-not (Test-Path -LiteralPath "$md$BakExt")) { Copy-Item -LiteralPath $md -Destination "$md$BakExt"; Say "[backup] mode.dat$BakExt" }
        if ($w -gt 0) { $v[0] = "$w"; $v[1] = "$h"; Say "[mode] ігрова роздільність ${w}x${h}" }
        if ($ScrollSpeed -gt 0) { $v[7] = "$ScrollSpeed"; Say "[mode] швидкість прокрутки $ScrollSpeed" }
        Write-ModeDat $md $v
    } elseif ($w -gt 0 -or $ScrollSpeed -gt 0) {
        Say "[mode] mode.dat відсутній або має невідомий формат - виберіть роздільність у грі: F12 > Options"
    }

    # 5. optional: no elevation
    if ($NoAdmin) { Set-NoAdminLayer $root $true; $st['NoAdmin'] = '1' }
    elseif ($st['NoAdmin'] -eq '1') { Set-NoAdminLayer $root $false; $st.Remove('NoAdmin') }

    $st['Version'] = '1.4'
    Write-State $root $st
}

# --------------------------------------------- restore ---------------------------------------------
function Restore-Fix([string]$root) {
    Say ""
    Say "Гра: $root"
    if (Test-GameRunning $root) { throw "Гра запущена (DMCR.EXE заблоковано) - закрийте її і спробуйте ще раз." }
    $st = Read-State $root

    foreach ($name in @('ddraw.dll', 'dplayx.dll')) {
        $dst = Join-Path $root $name
        if (Test-IsCncDdraw $dst) { Remove-Item -LiteralPath $dst -Force }
        if (Test-Path -LiteralPath "$dst$BakExt") {
            if (-not (Test-Path -LiteralPath $dst)) { Move-Item -LiteralPath "$dst$BakExt" -Destination $dst; Say "[restore] $name повернуто з бекапу" }
        }
    }
    foreach ($name in @('cnc-ddraw config.exe', 'ddraw.ini', 'ddraw.log', 'ACWidescreenFix.log', $FixIniName)) {
        $p = Join-Path $root $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    }
    $shDir = Join-Path $root 'Shaders'
    if ((Test-Path -LiteralPath (Join-Path $shDir $OurShader)) -or (Test-Path -LiteralPath (Join-Path $shDir $OldShader))) { Remove-Item -LiteralPath $shDir -Recurse -Force }
    # SideArt: our note and generated bitmaps go, the folder stays if the user has put pictures into it
    $artDir = Join-Path $root 'SideArt'
    if (Test-Path -LiteralPath $artDir) {
        $gone = @('README.txt')
        if ($st['ArtBmp'] -eq '1') { $gone += 'left.bmp', 'right.bmp', 'center.bmp' }
        Get-ChildItem -LiteralPath $artDir -File | Where-Object { $_.Name -match '^[0-9A-Fa-f]{8}_((center|left|right|ref)\.bmp|rects\.txt)$' } | Remove-Item -Force
        foreach ($n in $gone) { $f = Join-Path $artDir $n; if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } }
        if (-not (Get-ChildItem -LiteralPath $artDir -Force)) { Remove-Item -LiteralPath $artDir -Force }
        else { Say "[art] папку SideArt з вашими картинками залишено" }
    }
    Say "[ddraw] cnc-ddraw, ddraw.ini та шейдери видалено"

    $md = Join-Path $root 'mode.dat'
    if (Test-Path -LiteralPath "$md$BakExt") {
        $old = Read-ModeDat "$md$BakExt"; $cur = Read-ModeDat $md
        if ($old -and $cur) {
            # only resolution and scroll speed go back, sound/speed settings made in the game are kept
            $cur[0] = $old[0]; $cur[1] = $old[1]; $cur[7] = $old[7]
            Write-ModeDat $md $cur
        } else { Copy-Item -LiteralPath "$md$BakExt" -Destination $md -Force }
        Remove-Item -LiteralPath "$md$BakExt" -Force
        Say "[mode] роздільність у mode.dat повернуто до початкової"
    }
    if ($st['NoAdmin'] -eq '1') { Set-NoAdminLayer $root $false }
    $sp = Join-Path $root $StateName
    if (Test-Path -LiteralPath $sp) { Remove-Item -LiteralPath $sp -Force }
}

# ------------------------------------------- locate games -------------------------------------------
function Find-SteamGame([string]$dirName) {
    $cands = @()
    $parent = Split-Path -Parent $PSScriptRoot
    if ($parent) { $cands += Join-Path (Split-Path -Parent $parent) $dirName }
    try {
        $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath
        if ($steam) {
            $libs = @($steam)
            $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
            if (Test-Path -LiteralPath $vdf) {
                $libs += [regex]::Matches((Get-Content -Raw -LiteralPath $vdf), '"path"\s+"([^"]+)"') |
                         ForEach-Object { $_.Groups[1].Value -replace '\\\\', '\' }
            }
            $cands += $libs | ForEach-Object { Join-Path $_ "steamapps\common\$dirName" }
        }
    } catch { }
    foreach ($c in $cands) { if (Test-GameRoot $c) { return (Resolve-Path -LiteralPath $c).Path } }
    return $null
}

$roots = @()
if ($GamePath) {
    if (-not (Test-GameRoot $GamePath)) { throw "У '$GamePath' не знайдено DMCR.EXE та mdraw.dll" }
    $roots += (Resolve-Path -LiteralPath $GamePath).Path
} else {
    $parent = Split-Path -Parent $PSScriptRoot
    if ($Game -eq 'Auto') {
        if (Test-GameRoot $parent) { $roots += (Resolve-Path -LiteralPath $parent).Path }
        else { $r = Find-SteamGame $GameDirs.AC; if ($r) { $roots += $r } }
    } else {
        $want = if ($Game -eq 'Both') { @('AC', 'FB') } else { @($Game) }
        foreach ($g in $want) {
            $r = Find-SteamGame $GameDirs[$g]
            if ($r) { $roots += $r } else { Say "УВАГА: '$($GameDirs[$g])' не знайдено в бібліотеках Steam - пропущено" }
        }
    }
    if ($roots.Count -eq 0) { throw 'Гру не знайдено. Розпакуйте фікс у папку гри або вкажіть -GamePath "D:\...\American Conquest"' }
}

if ($Restore) {
    foreach ($r in $roots) { Restore-Fix $r }
    Say ""
    Say "Готово. Оригінальні файли гри не змінювались, тож перевірка цілісності в Steam не потрібна."
    return
}

# ---------------------------------------- validate parameters ----------------------------------------
$w = 0; $h = 0
if ($Resolution -and $Resolution -ne 'none') {
    if ($Resolution -eq 'auto') {
        $d = [AcFixNative]::DesktopSize(); $w = $d[0]; $h = $d[1]
        if ($w -le 0) { throw "Не вдалося визначити роздільність екрана - вкажіть -Resolution 3840x800" }
        if ($w -gt $MaxEngineWidth) {
            # Desktops wider than the fog buffer limit get the same aspect ratio at a lower internal
            # resolution; cnc-ddraw + shader scale it to the whole desktop.
            $dw = $w; $dh = $h
            $h = [int]([math]::Round($dh * $MaxEngineWidth / $dw / 2) * 2); $w = $MaxEngineWidth
            if ($h -lt 768) { $h = 768 }
            Say ("[auto] Стіл {0}x{1} ширший за межу рушія ({2} px): внутрішня роздільність {3}x{4}, масштаб x{5} на весь стіл" -f `
                 $dw, $dh, $MaxEngineWidth, $w, $h, ($dw / $w).ToString('0.##', $Inv))
        }
    } elseif ($Resolution -match '^\s*(\d+)\s*[xX]\s*(\d+)\s*$') { $w = [int]$Matches[1]; $h = [int]$Matches[2] }
    else { throw "-Resolution має бути у форматі 3840x800, auto або none" }
    if ($w -lt 1024 -or $h -lt 768) { throw "-Resolution: мінімум 1024x768 (менше рушій гри не підтримує)" }
    if ($w -gt $MaxEngineWidth -or $h -gt 4080) { Say "УВАГА: понад ${MaxEngineWidth}x4080 туман війни малюватиметься з артефактами." }
}
if ($Sharpen -lt 0 -or $Sharpen -gt 1) { throw "-Sharpen має бути від 0 до 1" }
if ($Saturation -lt 0 -or $Saturation -gt 2) { throw "-Saturation має бути від 0 до 2" }
if ($Contrast -lt 0.5 -or $Contrast -gt 1.5) { throw "-Contrast має бути від 0.5 до 1.5" }
if ($ScrollSpeed -lt 0 -or $ScrollSpeed -eq 1 -or $ScrollSpeed -gt 40) { throw "-ScrollSpeed має бути від 2 до 40 (0 = не змінювати)" }
if ($SideDim -lt 0 -or $SideDim -gt 100) { throw "-SideDim має бути від 0 до 100" }
if ($HudWidth -lt 0) { throw "-HudWidth не може бути від'ємним" }
foreach ($f in @('cnc-ddraw\ddraw.dll', 'cnc-ddraw\ddraw.ini', 'proxy\dplayx.dll', $OurShader)) {
    if (-not (Test-Path -LiteralPath (Join-Path $Payload $f))) { throw "У пакеті бракує файлу payload\$f - розпакуйте архів повністю." }
}

foreach ($r in $roots) { Install-Fix $r $w $h }
Say ""
Say "[done] Готово. Запускайте гру зі Steam як звичайно."
