/*
    ACWidescreenFix - dplayx.dll proxy for American Conquest / American Conquest: Fight Back (Steam)

    1. Forwards the DirectPlay exports to the real dplayx.dll in the system directory.
    2. Redirects the game's mdraw.dll!DirectDrawCreate import to cnc-ddraw (ddraw.dll in the game folder).
       Parts 1-2 follow the cnc-ddraw "Cossacks and American Conquest" proxy (MIT, github.com/FunkyFr3sh).
    3. In-memory fixes, applied on the first DirectDrawCreate call (i.e. after the Steam wrapper has
       unpacked the game code; nothing is changed on disk). Every code location is found by a byte
       signature, so the same dll serves both games; a fix whose signatures are missing is skipped.

       a) Fog of war on screens wider than 4096 px.
          The engine keeps a screen-space fog buffer  WORD FogScr[128 * 128]  indexed as (y << 7) + x,
          x running up to ScreenWidth / 32. At 5760 px that is 180 columns, so every row spills into
          the next one. The two routines that touch the buffer are re-pointed to a larger buffer and
          their row stride becomes 256 cells. New limits: 8160 x 4080 px.

       b) HUD on the centre monitor (triple-wide screens).
          Right-anchored panels (minimap, resource bar, menu buttons) take the screen width from the
          RealLx variable every frame; left-anchored ones (unit panel, hint line) use coordinates that
          the interface setup routine computes after each resolution change. The reads/stores below are
          replaced by calls into this dll which return the right / left edge of the centre area instead.

       c) Map scrolling by dragging with the middle mouse button.

    4. Side art: while the game picture is narrower than the desktop (the 1024x768 menus on a
       triple-wide desktop) two click-through windows cover the black bars with either a live, blurred
       and dimmed mirror continuation of the picture, or the user pictures (SideArt left.bmp / right.bmp, prepared by the installer).

    5. Centre picture: SideArt\\center.bmp (made by the installer from the user picture) replaces the background of
       the main menu at full desktop resolution; menu items and cursor drawn by the game are laid over it.

    Settings: ACWidescreenFix.ini next to the game exe, section [fix] (written by the installer).
    Build: build.cmd <zig folder>  (Zig 0.14.x as the C compiler, no C runtime).
*/
#include <windows.h>

/* ================================================================== no-CRT helpers */
void* memset(void* d, int c, size_t n) { unsigned char* p = (unsigned char*)d; while (n--) *p++ = (unsigned char)c; return d; }
void* memcpy(void* d, const void* s, size_t n) { unsigned char* p = (unsigned char*)d; const unsigned char* q = (const unsigned char*)s; while (n--) *p++ = *q++; return d; }

static int str_ieq(const char* a, const char* b)
{
    for (;; a++, b++) {
        char x = *a, y = *b;
        if (x >= 'A' && x <= 'Z') x += 32;
        if (y >= 'A' && y <= 'Z') y += 32;
        if (x != y) return 0;
        if (!x) return 1;
    }
}

/* path of a file that lives next to the game exe */
static int game_path(char* out, const char* name)
{
    DWORD n = GetModuleFileNameA(NULL, out, MAX_PATH);
    if (!n || n >= MAX_PATH) return 0;
    while (n && out[n - 1] != '\\') n--;
    if (n + lstrlenA(name) >= MAX_PATH) return 0;
    lstrcpyA(out + n, name);
    return 1;
}

/* ================================================================== log (ACWidescreenFix.log next to the exe) */
static char g_log[2048];
static int g_log_len;

static void log_line(const char* msg)
{
    int n = lstrlenA(msg);
    if (g_log_len + n + 2 >= (int)sizeof(g_log)) return;
    memcpy(g_log + g_log_len, msg, n); g_log_len += n;
    g_log[g_log_len++] = '\r'; g_log[g_log_len++] = '\n';
    char path[MAX_PATH];
    if (!game_path(path, "ACWidescreenFix.log")) return;
    HANDLE f = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    DWORD w;
    WriteFile(f, g_log, g_log_len, &w, NULL);
    CloseHandle(f);
}

/* ================================================================== settings */
static int cfg_hud_center = 1;   /* 1 = panels on the centre monitor when the screen is three monitors wide */
static int cfg_hud_width = 0;    /* width of the centre area in game pixels, 0 = one third of the screen */
static int cfg_drag = 1;         /* middle-button drag scrolling */
static int cfg_side = 1;         /* side art: 0 off, 1 menus only, 2 whenever the picture is narrower than the desktop */
static int cfg_side_dim = 55;    /* brightness of the live side art, percent */
static int cfg_dump = 0;         /* DumpScreens=1: menu backgrounds are written to SideArt\\dump (for making per-screen pictures) */
static int cfg_center = 1;       /* 1 = show SideArt\\center.bmp as the main menu background */
static char cfg_menu_hash[64];   /* extra menu-background ids (hex, space separated) the centre picture replaces */
#define MENU_HASH_AC 0xC9485FFD           /* main menu background of American Conquest 1.46 */
#define MENU_HASH_FB 0x05DF8217           /* ... of Fight Back */

static void load_config(void)
{
    char ini[MAX_PATH];
    if (!game_path(ini, "ACWidescreenFix.ini")) return;
    cfg_hud_center = GetPrivateProfileIntA("fix", "HudCenter", cfg_hud_center, ini);
    cfg_hud_width  = GetPrivateProfileIntA("fix", "HudWidth", cfg_hud_width, ini);
    cfg_drag       = GetPrivateProfileIntA("fix", "DragScroll", cfg_drag, ini);
    cfg_side       = GetPrivateProfileIntA("fix", "SideArt", cfg_side, ini);
    cfg_side_dim   = GetPrivateProfileIntA("fix", "SideDim", cfg_side_dim, ini);
    cfg_dump       = GetPrivateProfileIntA("fix", "DumpScreens", cfg_dump, ini);
    cfg_center     = GetPrivateProfileIntA("fix", "CenterArt", cfg_center, ini);
    GetPrivateProfileStringA("fix", "MenuHash", "", cfg_menu_hash, sizeof(cfg_menu_hash), ini);
    if (cfg_side_dim < 0) cfg_side_dim = 0;
    if (cfg_side_dim > 100) cfg_side_dim = 100;
}

/* ================================================================== DirectPlay forwarding */
FARPROC g_exports[10];
static volatile LONG g_exports_state;   /* 0 = not loaded, 1 = loading, 2 = ready */
DWORD gdwDPlaySPRefCount = 0;           /* data export of the real dll, dummy here */

void exports_init_once(void)
{
    static const char* const names[10] = {
        "DirectPlayCreate", "DirectPlayEnumerateA", "DirectPlayEnumerateW", "DirectPlayLobbyCreateA",
        "DirectPlayLobbyCreateW", "DllCanUnloadNow", "DllGetClassObject", "DllRegisterServer",
        "DirectPlayEnumerate", "DllUnregisterServer"
    };
    for (;;) {
        LONG s = InterlockedCompareExchange(&g_exports_state, 1, 0);
        if (s == 2) return;
        if (s == 0) break;
        Sleep(0);
    }
    WCHAR path[MAX_PATH + 16];
    UINT n = GetSystemDirectoryW(path, MAX_PATH);
    if (n && n < MAX_PATH) {
        lstrcpyW(path + n, L"\\dplayx.dll");
        HMODULE dll = LoadLibraryW(path);
        if (dll) for (int i = 0; i < 10; i++) g_exports[i] = GetProcAddress(dll, names[i]);
    }
    InterlockedExchange(&g_exports_state, 2);
}

#define THUNK(n) \
    __attribute__((naked)) void export_##n(void) { \
        __asm__("call _exports_init_once\n" "jmp *(_g_exports + 4*" #n ")"); }
THUNK(0) THUNK(1) THUNK(2) THUNK(3) THUNK(4) THUNK(5) THUNK(6) THUNK(7) THUNK(8) THUNK(9)

/* ================================================================== game variables */
/* exported by the game exe under their C++ names */
static int*   g_RealLx;      /* screen width in game pixels */
static int*   g_RealLy;
static BYTE** g_ScreenPtr;   /* 8-bit frame the game draws into */
static int*   g_SCRSizeX;    /* its row stride */
typedef void (__cdecl *GETPALCOLOR)(BYTE, BYTE*, BYTE*, BYTE*);
static GETPALCOLOR g_GetPalColor;

/* found in code by signature */
static int* g_smapx;      /* screen x of the map view */
static int* g_propertyx;  /* x of the second unit-panel box, relative to the left edge */
static int* g_zone1x;     /* x of the first unit-panel box */
static int  g_zone1_def;  /* its built-in default */
static int* g_alertx;     /* x of the alert icons (top left) */
static int  g_alert_def;
static int* g_minilx;     /* minimap width */
static int* g_mapx; static int* g_mapy;       /* view position, map cells */
static int* g_smaplx; static int* g_smaply;   /* view size, map cells */
static int* g_msx; static int* g_msy;         /* map size */
static int* g_mouse_x; static int* g_mouse_y;
static int  g_drag_ok;

/* ================================================================== signature scanning / patching */
#define W 0x100   /* wildcard */
#define LEN(a) ((int)(sizeof(a) / sizeof((a)[0])))

static BYTE* g_text_from; static BYTE* g_text_to;

static BYTE* find_unique_in(BYTE* from, BYTE* to, const unsigned short* sig, int len)
{
    BYTE* hit = NULL;
    for (BYTE* p = from; p + len <= to; p++) {
        if (*p != (BYTE)sig[0]) continue;
        int i = 1;
        for (; i < len; i++) if (sig[i] != W && p[i] != (BYTE)sig[i]) break;
        if (i == len) { if (hit) return NULL; hit = p; }
    }
    return hit;
}
static BYTE* find_unique(const unsigned short* sig, int len) { return find_unique_in(g_text_from, g_text_to, sig, len); }
static BYTE* find_first(const unsigned short* sig, int len)
{
    for (BYTE* p = g_text_from; p + len <= g_text_to; p++) {
        if (*p != (BYTE)sig[0]) continue;
        int i = 1;
        for (; i < len; i++) if (sig[i] != W && p[i] != (BYTE)sig[i]) break;
        if (i == len) return p;
    }
    return NULL;
}

static DWORD rd32(const BYTE* p) { return *(const DWORD*)p; }

static int write_code(BYTE* at, const BYTE* bytes, int n)
{
    DWORD old;
    if (!VirtualProtect(at, n, PAGE_EXECUTE_READWRITE, &old)) return 0;
    memcpy(at, bytes, n);
    VirtualProtect(at, n, old, &old);
    FlushInstructionCache(GetCurrentProcess(), at, n);
    return 1;
}
/* replaces `total` bytes at `at` with  call target  followed by nops */
static int put_call(BYTE* at, void* target, int total)
{
    BYTE b[16];
    b[0] = 0xE8;
    *(DWORD*)(b + 1) = (DWORD)((BYTE*)target - (at + 5));
    for (int i = 5; i < total; i++) b[i] = 0x90;
    return write_code(at, b, total);
}

/* ================================================================== a) fog buffer */
#define FOG_STRIDE_SHIFT 8
#define FOG_COLS (1 << FOG_STRIDE_SHIFT)
#define FOG_ROWS 258

static const unsigned short SIG_FOG_SET[] = {
    0x8B,0x55,0x0C, 0xC1,0xE2,0x07, 0x8B,0x45,0x08, 0x03,0xC2, 0x66,0x8B,0x4D,0x10,
    0x66,0x89,0x0C,0x45, W,W,W,W, 0x5D, 0xC3 };
enum { SET_SHIFT = 5, SET_ADDR = 19 };
static const unsigned short SIG_FOG_DRAW[] = {
    0x8B,0x45,0xFC, 0xC1,0xE0,0x07, 0x8B,0x4D,0xF8, 0x03,0xC8, 0x89,0x4D,0xF4, 0x8B,0x55,0xF4,
    0x66,0x8B,0x04,0x55, W,W,W,W, 0x50, 0xE8,W,W,W,W, 0x83,0xC4,0x04, 0x50, 0x8B,0x4D,0xF4,
    0x66,0x8B,0x14,0x4D, W,W,W,W, 0x52, 0xE8,W,W,W,W, 0x83,0xC4,0x04, 0x50, 0x8B,0x45,0xF4,
    0x66,0x8B,0x0C,0x45, W,W,W,W, 0x51, 0xE8,W,W,W,W, 0x83,0xC4,0x04, 0x50, 0x8B,0x55,0xF4,
    0x66,0x8B,0x04,0x55, W,W,W,W, 0x50 };
enum { DRAW_SHIFT = 5, DRAW_A11 = 21, DRAW_A10 = 42, DRAW_A01 = 63, DRAW_A00 = 84 };

/* ---- zoomed-out view (army placement in Fight Back's Battlefield mode): the map is drawn from a cache of 32x32
   tiles, cols x rows of them (121 x 61 for a battlefield, i.e. 3872 px). The caller prepares the visible ones with
       PrepareTiles(x, y, lx, ly)                       - cdecl, pixels of the zoomed-out map
   On a 5760 px wide screen the view is wider than the whole map, the game centres the map and x becomes negative.
   PrepareTiles does not expect that: its column index goes below zero and lands in the previous row of the tile
   table, which it marks "to be rendered" and never renders; the next draw then copies a tile that does not exist and
   the game crashes (Battlefield > Quick start). Here the area is clipped to the map before the call. It is also
   handed over in slices of 1536 px, the widths the strip renderer was made for. */
static const unsigned short SIG_LMODE_PREP[] = {
    0x8B,0x4D,0xDC, 0x51, 0x8B,0x55,0xE4, 0x52, 0x8B,0x45,0xEC, 0x50, 0x8B,0x4D,0xF8, 0x51, 0xE8,W,W,W,W, 0x83,0xC4,0x10,
    0xA1,W,W,W,W, 0xC1,0xE0,0x03, 0x99 };
static void (__cdecl *g_prep_tiles)(int, int, int, int);
static void __cdecl c_prep_tiles(int x, int y, int lx, int ly)
{
    if (x < 0) { lx += x; x = 0; }
    if (y < 0) { ly += y; y = 0; }
    if (lx <= 0 || ly <= 0) return;
    for (int off = 0; off < lx; off += 1536) g_prep_tiles(x + off, y, lx - off < 1536 ? lx - off : 1536, ly);
#ifdef LMODE_DEBUG
    {   /* Fight Back 1.46 addresses - analysis only */
        static int lines;
        int mapx = *(int*)0xC0F5A8, mapy = *(int*)0xC0F5AC, slx = *(int*)0x112B528, sly = *(int*)0x112B52C, cols = *(int*)0x2A03970, rows = *(int*)0x2A0396C;
        DWORD* arr = *(DWORD**)0x2A07990;
        int c0 = mapx * 8 / 32 - 1, c1 = (mapx + slx) * 8 / 32 + 1, r0 = mapy * 4 / 32 - 1, r1 = (mapy + sly) * 4 / 32 + 1, ones = 0, fc = -1, fr = -1, small = 0;
        if (c0 < 0) c0 = 0;
        if (r0 < 0) r0 = 0;
        if (c1 >= cols) c1 = cols - 1;
        if (r1 >= rows) r1 = rows - 1;
        for (int r = r0; r <= r1; r++) for (int c = c0; c <= c1; c++) { DWORD v = arr[r * cols + c]; if (v == 1) { if (!ones) { fc = c; fr = r; } ones++; } else if (v && v < 0x10000) small++; }
        if (lines < 12) { lines++; char b[240]; wsprintfA(b, "lmode: prep x=%d y=%d lx=%d ly=%d | mapx=%d mapy=%d smaplx=%d smaply=%d cols=%d rows=%d | draw c%d..%d r%d..%d | unrendered %d (first c%d r%d) odd %d", x, y, lx, ly, mapx, mapy, slx, sly, cols, rows, c0, c1, r0, r1, ones, fc, fr, small); log_line(b); }
    }
#endif
}
static const char* apply_tilecache_patch(void)
{
    BYTE* at = find_unique(SIG_LMODE_PREP, sizeof(SIG_LMODE_PREP) / sizeof(SIG_LMODE_PREP[0]));
    if (!at) return "zoomed-out view patch: code signature not found - not applied";
    BYTE* call = at + 16;
    g_prep_tiles = (void (__cdecl *)(int, int, int, int))(call + 5 + *(int*)(call + 1));
    if (!put_call(call, c_prep_tiles, 5)) return "zoomed-out view patch: could not write - not applied";
    return "zoomed-out view patch: applied (tiles prepared in slices of 1536 px)";
}

static const char* apply_fog_patch(void)
{
    BYTE* set = find_unique(SIG_FOG_SET, LEN(SIG_FOG_SET));
    BYTE* draw = find_unique(SIG_FOG_DRAW, LEN(SIG_FOG_DRAW));
    if (!set || !draw) return "fog patch: code signature not found (other game version?) - not applied";

    DWORD a = rd32(set + SET_ADDR);
    if (rd32(draw + DRAW_A00) != a || rd32(draw + DRAW_A01) != a + 2 ||
        rd32(draw + DRAW_A10) != a + 0x100 || rd32(draw + DRAW_A11) != a + 0x102)
        return "fog patch: unexpected buffer layout - not applied";

    BYTE* buf = (BYTE*)VirtualAlloc(NULL, FOG_COLS * FOG_ROWS * 2, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!buf) return "fog patch: out of memory - not applied";
    DWORD b = (DWORD)buf, row = FOG_COLS * 2, v;
    BYTE sh = FOG_STRIDE_SHIFT;

    write_code(set + SET_SHIFT, &sh, 1);
    write_code(set + SET_ADDR, (BYTE*)&b, 4);
    write_code(draw + DRAW_SHIFT, &sh, 1);
    v = b;           write_code(draw + DRAW_A00, (BYTE*)&v, 4);
    v = b + 2;       write_code(draw + DRAW_A01, (BYTE*)&v, 4);
    v = b + row;     write_code(draw + DRAW_A10, (BYTE*)&v, 4);
    v = b + row + 2; write_code(draw + DRAW_A11, (BYTE*)&v, 4);
    return "fog patch: applied (fog buffer 256 columns, screens up to 8160 px wide)";
}

/* ================================================================== b) HUD on the centre monitor */
/* left / right edge of the area the panels are attached to, in game pixels */
static void ui_rect(int* left, int* right)
{
    int w = *g_RealLx, h = *g_RealLy;
    *left = 0; *right = w;
    if (!cfg_hud_center || w <= 0 || h <= 0) return;
    int cw = cfg_hud_width;
    if (cw <= 0) {
        if (w * 10 < h * 36) return;        /* automatic only on triple-wide pictures (aspect 3.6+) */
        cw = w / 3;
    }
    if (cw < 1000) cw = 1000;               /* resource bar + buttons + unit panel need this much */
    if (cw >= w) return;
    *left = ((w - cw) / 2) & ~1;
    *right = *left + cw;
}
static int ui_left(void) { int l, r; ui_rect(&l, &r); return l; }

static void frame_tick(void);

/* called from the patched code through the naked thunks below (result in eax) */
__attribute__((used)) int c_ui_right(void) { int l, r; ui_rect(&l, &r); return r; }
__attribute__((used)) int c_mini_site(void) { frame_tick(); return c_ui_right(); }      /* once per frame, in battle */
__attribute__((used)) int c_strip_width(void) { return *g_RealLx + 0x2CC; }             /* top strip spans the whole screen */
__attribute__((used)) int c_hint_x(void) { return *g_smapx + ui_left(); }
__attribute__((used)) int c_property_x(void) { return *g_propertyx + ui_left(); }
__attribute__((used)) void c_zone1_store(int v) { *g_zone1x = v + ui_left(); }
__attribute__((used)) void c_zone1_default(void) { *g_zone1x = g_zone1_def + ui_left(); }
__attribute__((used)) void c_alert_default(void) { *g_alertx = g_alert_def + ui_left(); }
/* x of the info block above the minimap (player list, game time): the minimap's left edge, but the
   block is wider than a small minimap, so it is kept inside the panel area */
#define INFO_BLOCK_W 270
__attribute__((used)) int c_info_x(void)
{
    int l, r; ui_rect(&l, &r);
    int x = r - *g_minilx - 0x11;
    if (x > r - INFO_BLOCK_W) x = r - INFO_BLOCK_W;
    if (x < l) x = l;
    return x;
}

/* replacement for  mov eax,[var]  : keeps ecx, edx and the flags */
#define THUNK_EAX(name, cfunc) \
    __attribute__((naked)) void name(void) { \
        __asm__("pushfl\n pushl %ecx\n pushl %edx\n call _" #cfunc "\n popl %edx\n popl %ecx\n popfl\n ret"); }
THUNK_EAX(t_ui_right, c_ui_right)
THUNK_EAX(t_mini_site, c_mini_site)
THUNK_EAX(t_strip_width, c_strip_width)
THUNK_EAX(t_hint_x, c_hint_x)
THUNK_EAX(t_property_x, c_property_x)
THUNK_EAX(t_info_eax, c_info_x)
/* replacements for  mov ecx,[var]  /  mov edx,[var]  */
__attribute__((naked)) void t_info_ecx(void) {
    __asm__("pushfl\n pushl %eax\n pushl %edx\n call _c_info_x\n movl %eax,%ecx\n popl %edx\n popl %eax\n popfl\n ret"); }
__attribute__((naked)) void t_info_edx(void) {
    __asm__("pushfl\n pushl %eax\n pushl %ecx\n call _c_info_x\n movl %eax,%edx\n popl %ecx\n popl %eax\n popfl\n ret"); }
/* replacement for  mov [zone1x],eax  : keeps everything */
__attribute__((naked)) void t_zone1_store(void) {
    __asm__("pushfl\n pushl %eax\n pushl %ecx\n pushl %edx\n pushl %eax\n call _c_zone1_store\n addl $4,%esp\n"
            "popl %edx\n popl %ecx\n popl %eax\n popfl\n ret"); }
/* replacement for  mov dword ptr [zone1x],imm  */
__attribute__((naked)) void t_zone1_default(void) {
    __asm__("pushfl\n pushl %eax\n pushl %ecx\n pushl %edx\n call _c_zone1_default\n"
            "popl %edx\n popl %ecx\n popl %eax\n popfl\n ret"); }
__attribute__((naked)) void t_alert_default(void) {
    __asm__("pushfl\n pushl %eax\n pushl %ecx\n pushl %edx\n call _c_alert_default\n"
            "popl %edx\n popl %ecx\n popl %eax\n popfl\n ret"); }

/* minimap: minix = RealLx - MiniLx - 0x11 ; miniy = RealLy - MiniLy - 0x10 */
static const unsigned short SIG_MINI[] = {
    0xA1,W,W,W,W, 0x2B,0x05,W,W,W,W, 0x83,0xE8,0x11, 0xA3,W,W,W,W,
    0xA1,W,W,W,W, 0x2B,0x05,W,W,W,W, 0x83,0xE8,0x10, 0xA3,W,W,W,W };
/* resource bar: tile = 0x100; width = 0x2CC; x = RealLx - width */
static const unsigned short SIG_TOP[] = {
    0xC7,0x45,0xF4,0x00,0x01,0x00,0x00, 0xC7,0x45,0xF0,0xCC,0x02,0x00,0x00, 0xA1,W,W,W,W, 0x2B,0x45,0xF0, 0x89,0x45,0xEC };
enum { TOP_SITE = 14 };
/* ... its background strip: tiles = (RealLx - width) / tile + 1 */
static const unsigned short SIG_TOP2[] = {
    0xA1,W,W,W,W, 0x2B,0x45,0xF0, 0x99, 0xF7,0x7D,0xF4, 0x83,0xC0,0x01, 0x89,0x45,0xD8 };
/* menu buttons left of the resource bar (mouse handling) */
static const unsigned short SIG_MBTN[] = {
    0xC7,0x45,0xFC,0xCC,0x02,0x00,0x00, 0xA1,W,W,W,W, 0x2B,0x45,0xFC, 0x89,0x45,0xF8 };
enum { MBTN_SITE = 7 };
/* resource hint zones, created by the interface setup routine: x = RealLx - 0x2B3, step 0x6E */
static const unsigned short SIG_RESZ[] = {
    0xA1,W,W,W,W, 0x2D,0xB3,0x02,0x00,0x00, 0x89,0x45,0xD4, 0xC7,0x45,0xD0,0x6E,0x00,0x00,0x00 };
/* setup: hint_x = smapx + 4 ; hint_y = ... - 0x28 */
static const unsigned short SIG_HINTX[] = {
    0xA1,W,W,W,W, 0x83,0xC0,0x04, 0xA3,W,W,W,W, 0x8B,0x45,0xD8, 0x83,0xE8,0x28, 0xA3,W,W,W,W };
/* setup: PrpX = PropertyX ; PrpY = y + PropertyY ; ... */
static const unsigned short SIG_PRPX[] = {
    0xA1,W,W,W,W, 0xA3,W,W,W,W, 0x8B,0x45,0xD8, 0x03,0x05,W,W,W,W, 0xA3,W,W,W,W, 0xA1,W,W,W,W, 0xD1,0xF8, 0xA3,W,W,W,W };
/* setup, built-in defaults: Zone1X = 6 ; Zone1Y = 6 ; Zone1LX = 0xAC ; Zone1LY = 0x64 */
static const unsigned short SIG_Z1DEF[] = {
    0xC7,0x05,W,W,W,W,0x06,0x00,0x00,0x00, 0xC7,0x05,W,W,W,W,0x06,0x00,0x00,0x00,
    0xC7,0x05,W,W,W,W,0xAC,0x00,0x00,0x00, 0xC7,0x05,W,W,W,W,0x64,0x00,0x00,0x00 };

/* setup: alert icons at x = 6, y = 0x1F */
static const unsigned short SIG_ALERT[] = {
    0xC7,0x05,W,W,W,W,0x06,0x00,0x00,0x00, 0xC7,0x05,W,W,W,W,0x1F,0x00,0x00,0x00 };

/* The info block above the minimap is drawn by the field renderer with  x = minix + n  in many places, all
   between the alert-icon draw and the centred message draw. Every read of minix in that stretch is replaced. */
static int patch_info_block(DWORD alertx, DWORD minix, DWORD reallx)
{
    unsigned short a_sig[9] = { 0xA1, (BYTE)alertx, (BYTE)(alertx >> 8), (BYTE)(alertx >> 16), (BYTE)(alertx >> 24), 0x83,0xC0,0x2A, 0x50 };
    BYTE* from = find_first(a_sig, 9);
    if (!from) return 0;
    BYTE* to = NULL;
    for (BYTE* p = from; p < from + 0x2000 && p + 7 <= g_text_to; p++)
        if (p[0] == 0xA1 && rd32(p + 1) == reallx && p[5] == 0x2B && p[6] == 0x85) { to = p; break; }
    if (!to) return 0;
    int n = 0;
    for (BYTE* p = from; p + 6 <= to; p++) {
        if (p[0] == 0x8B && (p[1] == 0x0D || p[1] == 0x15) && rd32(p + 2) == minix) { put_call(p, p[1] == 0x0D ? (void*)t_info_ecx : (void*)t_info_edx, 6); n++; p += 5; }
        else if (p[0] == 0xA1 && rd32(p + 1) == minix && p[-1] != 0x8B) { put_call(p, t_info_eax, 5); n++; p += 4; }
    }
    return n;
}

static const char* apply_hud_patch(void)
{
    BYTE* mini = find_unique(SIG_MINI, LEN(SIG_MINI));
    BYTE* top = find_unique(SIG_TOP, LEN(SIG_TOP));
    BYTE* top2 = top ? find_unique_in(top, top + 0x100, SIG_TOP2, LEN(SIG_TOP2)) : NULL;
    BYTE* mbtn = find_unique(SIG_MBTN, LEN(SIG_MBTN));
    BYTE* resz = find_unique(SIG_RESZ, LEN(SIG_RESZ));
    BYTE* hintx = find_unique(SIG_HINTX, LEN(SIG_HINTX));
    BYTE* prpx = find_unique(SIG_PRPX, LEN(SIG_PRPX));
    BYTE* z1def = find_unique(SIG_Z1DEF, LEN(SIG_Z1DEF));
    BYTE* alert = find_unique(SIG_ALERT, LEN(SIG_ALERT));
    if (!mini || !top || !top2 || !mbtn || !resz || !hintx || !prpx || !z1def)
        return "hud patch: code signature not found (other game version?) - panels stay at the screen edges";

    DWORD lx = (DWORD)g_RealLx;
    if (rd32(mini + 1) != lx || rd32(mini + 20) != (DWORD)g_RealLy || rd32(top + TOP_SITE + 1) != lx ||
        rd32(top2 + 1) != lx || rd32(mbtn + MBTN_SITE + 1) != lx || rd32(resz + 1) != lx)
        return "hud patch: unexpected screen-size variable - panels stay at the screen edges";

    /* setup stores Zone1X from the interface config:  add esp,4 / mov [Zone1X],eax  */
    DWORD z1 = rd32(z1def + 2);
    unsigned short sig_store[8] = { 0x83,0xC4,0x04, 0xA3, (BYTE)z1, (BYTE)(z1 >> 8), (BYTE)(z1 >> 16), (BYTE)(z1 >> 24) };
    BYTE* z1cfg = find_unique_in(z1def, z1def + 0x200, sig_store, 8);
    if (!z1cfg) return "hud patch: unit panel setup not recognised - panels stay at the screen edges";

    g_smapx = (int*)rd32(hintx + 1);
    g_propertyx = (int*)rd32(prpx + 1);
    g_zone1x = (int*)z1;
    g_zone1_def = (int)rd32(z1def + 6);

    put_call(mini, t_mini_site, 5);
    put_call(top + TOP_SITE, t_ui_right, 5);
    put_call(top2, t_strip_width, 5);
    put_call(mbtn + MBTN_SITE, t_ui_right, 5);
    put_call(resz, t_ui_right, 5);
    put_call(hintx, t_hint_x, 5);
    put_call(prpx, t_property_x, 5);
    put_call(z1cfg + 3, t_zone1_store, 5);
    put_call(z1def, t_zone1_default, 10);

    /* optional extras: missing signatures only leave these two where they were */
    g_minilx = (int*)rd32(mini + 7);
    if (alert) {
        g_alertx = (int*)rd32(alert + 2); g_alert_def = (int)rd32(alert + 6);
        int n = patch_info_block((DWORD)g_alertx, rd32(mini + 15), lx);
        put_call(alert, t_alert_default, 10);
        char b[96]; wsprintfA(b, "hud patch: alert icons moved, info block above the minimap kept inside (%d reads)", n);
        log_line(b);
    } else log_line("hud patch: alert icon setup not recognised - alert icons and minimap text stay as they were");
    return cfg_hud_center ? "hud patch: applied (panels on the centre third of triple-wide screens)"
                          : "hud patch: installed but switched off (HudCenter=0)";
}

/* ================================================================== c) middle-button drag scrolling */
/* setup: keeps the view inside the map - names all six variables we need */
static const unsigned short SIG_CLAMP[] = {
    0xA1,W,W,W,W, 0x03,0x05,W,W,W,W, 0x8B,0x0D,W,W,W,W, 0x83,0xC1,0x01, 0x3B,0xC1, 0x7E,0x13,
    0xA1,W,W,W,W, 0x2B,0x05,W,W,W,W, 0x83,0xC0,0x01, 0xA3,W,W,W,W,
    0xA1,W,W,W,W, 0x03,0x05,W,W,W,W, 0x8B,0x0D,W,W,W,W, 0x83,0xC1,0x01, 0x3B,0xC1, 0x7E,0x13 };
/* edge scrolling: x = mouse_x ; y = mouse_y ; if (!flag) return */
static const unsigned short SIG_MOUSE[] = {
    0xA1,W,W,W,W, 0x89,0x45,0xFC, 0xA1,W,W,W,W, 0x89,0x45,0xF8, 0x33,0xC0, 0xA0,W,W,W,W, 0x85,0xC0, 0x0F,0x84 };

static const char* find_drag_vars(void)
{
    BYTE* clamp = find_first(SIG_CLAMP, LEN(SIG_CLAMP));      /* several identical copies exist */
    BYTE* mouse = find_unique(SIG_MOUSE, LEN(SIG_MOUSE));
    if (!clamp || !mouse) return "drag scroll: code signature not found - not available";
    g_mapx = (int*)rd32(clamp + 1);    g_smaplx = (int*)rd32(clamp + 7);   g_msx = (int*)rd32(clamp + 13);
    g_mapy = (int*)rd32(clamp + 44);   g_smaply = (int*)rd32(clamp + 50);  g_msy = (int*)rd32(clamp + 56);
    g_mouse_x = (int*)rd32(mouse + 1); g_mouse_y = (int*)rd32(mouse + 9);
    if (rd32(clamp + 25) != (DWORD)g_msx || rd32(clamp + 39) != (DWORD)g_mapx) return "drag scroll: unexpected code - not available";
    g_drag_ok = 1;
    return cfg_drag ? "drag scroll: available (hold the middle mouse button)" : "drag scroll: switched off (DragScroll=0)";
}

static void frame_tick(void)
{
    static int dragging, last_x, last_y, acc_x, acc_y;
    if (!g_drag_ok || !cfg_drag) return;
    if (!(GetAsyncKeyState(VK_MBUTTON) & 0x8000)) { dragging = 0; return; }
    int mx = *g_mouse_x, my = *g_mouse_y;
    if (!dragging) { dragging = 1; last_x = mx; last_y = my; acc_x = acc_y = 0; return; }
    /* the map follows the cursor: one cell is 32 px wide and 16 px high on screen */
    acc_x += last_x - mx; acc_y += last_y - my;
    last_x = mx; last_y = my;
    int cx = acc_x / 32, cy = acc_y / 16;
    if (!cx && !cy) return;
    acc_x -= cx * 32; acc_y -= cy * 16;
    int x = *g_mapx + cx, y = *g_mapy + cy;
    int max_x = *g_msx - *g_smaplx + 1, max_y = *g_msy - *g_smaply + 1;
    if (x > max_x) x = max_x;
    if (y > max_y) y = max_y;
    if (x < 1) x = 1;
    if (y < 1) y = 1;
    *g_mapx = x; *g_mapy = y;
}

/* ================================================================== side art */
#define SMALL_W 64            /* down-sampled copy of the game picture */
#define SMALL_H 48
#define ART_DIV 4             /* the art is rendered at 1/4 of the window size and stretched */
#define ART_MAX_W 640
#define ART_MAX_H 400

typedef struct {
    HWND hwnd;
    HBITMAP custom; int cw, ch;        /* user image, if any */
    HBITMAP painted;                   /* the image the window shows now */
    HBITMAP dib; DWORD* px; int w, h;  /* live art, w x h pixels */
    int x, y, ww, wh, shown;
} SIDE;
static SIDE g_side[2];                 /* 0 = left, 1 = right */
static HWND g_game_wnd;
static DWORD g_small[SMALL_W * SMALL_H];
static DWORD g_small_sum = 0xFFFFFFFF;

static BOOL CALLBACK find_game_wnd(HWND h, LPARAM lp)
{
    DWORD pid = 0;
    GetWindowThreadProcessId(h, &pid);
    if (pid != GetCurrentProcessId() || !IsWindowVisible(h) || GetWindow(h, GW_OWNER)) return TRUE;
    if (h == g_side[0].hwnd || h == g_side[1].hwnd) return TRUE;
    WINDOWINFO wi; wi.cbSize = sizeof(wi);
    if (!GetWindowInfo(h, &wi) || wi.rcClient.right - wi.rcClient.left < 320 || wi.rcClient.bottom - wi.rcClient.top < 200) return TRUE;
    *(HWND*)lp = h;
    return FALSE;
}

/* The installer converts the user pictures (png / jpg) from SideArt into left.bmp / right.bmp of the right
   size, so plain LoadImage is enough here (GDI+ inside the game process does not get along with the hooks
   cnc-ddraw installs). */
static HBITMAP load_image(const char* name, int* w, int* h)
{
    char path[MAX_PATH];
    if (!game_path(path, name) || GetFileAttributesA(path) == INVALID_FILE_ATTRIBUTES) return NULL;
    HBITMAP bmp = (HBITMAP)LoadImageA(NULL, path, IMAGE_BITMAP, 0, 0, LR_LOADFROMFILE | LR_CREATEDIBSECTION);
    if (!bmp) return NULL;
    BITMAP bm;
    if (!GetObjectA(bmp, sizeof(bm), &bm) || bm.bmWidth <= 0 || bm.bmHeight <= 0) { DeleteObject(bmp); return NULL; }
    *w = bm.bmWidth; *h = bm.bmHeight;
    return bmp;
}

static void load_custom_art(void)
{
    g_side[0].custom = load_image("SideArt\\left.bmp", &g_side[0].cw, &g_side[0].ch);
    g_side[1].custom = load_image("SideArt\\right.bmp", &g_side[1].cw, &g_side[1].ch);
}

static void side_paint(SIDE* s, HDC dc)
{
    RECT rc = { 0, 0, s->ww, s->wh };
    if (rc.right <= 0 || rc.bottom <= 0) return;
    HDC mem = CreateCompatibleDC(dc);
    SetStretchBltMode(dc, HALFTONE); SetBrushOrgEx(dc, 0, 0, NULL);
    if (s->custom) {
        /* fill the window keeping the aspect ratio; the image is anchored to the edge that touches the game picture */
        int sw = s->cw, sh = s->ch, sx = 0, sy = 0;
        if (s->cw * rc.bottom > s->ch * rc.right) { sw = s->ch * rc.right / rc.bottom; if (s == &g_side[0]) sx = s->cw - sw; }
        else { sh = s->cw * rc.bottom / rc.right; sy = (s->ch - sh) / 2; }
        HGDIOBJ old = SelectObject(mem, s->custom);
        if (StretchBlt(dc, 0, 0, rc.right, rc.bottom, mem, sx, sy, sw, sh, SRCCOPY)) s->painted = s->custom;
        SelectObject(mem, old);
    } else if (s->dib) {
        HGDIOBJ old = SelectObject(mem, s->dib);
        StretchBlt(dc, 0, 0, rc.right, rc.bottom, mem, 0, 0, s->w, s->h, SRCCOPY);
        SelectObject(mem, old);
    } else {
        FillRect(dc, &rc, (HBRUSH)GetStockObject(BLACK_BRUSH));
    }
    DeleteDC(mem);
}

static HWND g_ctr_hwnd;
static void ctr_paint(HDC dc, const RECT* r);

static LRESULT CALLBACK side_proc(HWND h, UINT m, WPARAM wp, LPARAM lp)
{
    switch (m) {
    case WM_ERASEBKGND: return 1;
    case WM_NCHITTEST: return HTTRANSPARENT;
    case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
    case WM_PAINT: {
        PAINTSTRUCT ps; HDC dc = BeginPaint(h, &ps);
        if (h == g_ctr_hwnd) ctr_paint(dc, &ps.rcPaint);
        else side_paint(h == g_side[0].hwnd ? &g_side[0] : &g_side[1], dc);
        EndPaint(h, &ps);
        return 0; }
    }
    return DefWindowProcA(h, m, wp, lp);
}

static void blur_small(void)
{
    /* soften: three 3x3 box passes */
    static DWORD tmp[SMALL_W * SMALL_H];
    for (int pass = 0; pass < 3; pass++) {
        for (int y = 0; y < SMALL_H; y++) for (int x = 0; x < SMALL_W; x++) {
            int r = 0, g = 0, b = 0, n = 0;
            for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                int xx = x + dx, yy = y + dy;
                if (xx < 0 || yy < 0 || xx >= SMALL_W || yy >= SMALL_H) continue;
                DWORD c = g_small[yy * SMALL_W + xx]; r += (c >> 16) & 255; g += (c >> 8) & 255; b += c & 255; n++;
            }
            tmp[y * SMALL_W + x] = ((r / n) << 16) | ((g / n) << 8) | (b / n);
        }
        memcpy(g_small, tmp, sizeof(tmp));
    }
}

/* 8-bit game frame -> g_small (box average), returns 0 if the frame cannot be read right now */
static int grab_small(int lx, int ly)
{
    BYTE* scr = *g_ScreenPtr; int stride = *g_SCRSizeX;
    if (!scr || stride < lx || lx < SMALL_W || ly < SMALL_H) return 0;
    MEMORY_BASIC_INFORMATION mi;
    BYTE* last = scr + (ly - 1) * stride + lx - 1;
    for (BYTE* p = scr; p <= last; p = (BYTE*)mi.BaseAddress + mi.RegionSize) {
        if (!VirtualQuery(p, &mi, sizeof(mi)) || mi.State != MEM_COMMIT ||
            (mi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) || !(mi.Protect & 0xEE)) return 0;
    }
    DWORD pal[256];
    for (int i = 0; i < 256; i++) { BYTE r = 0, g = 0, b = 0; g_GetPalColor((BYTE)i, &r, &g, &b); pal[i] = (r << 16) | (g << 8) | b; }
    int bw = lx / SMALL_W, bh = ly / SMALL_H, step_x = bw > 4 ? bw / 4 : 1, step_y = bh > 4 ? bh / 4 : 1;
    DWORD sum = 0;
    for (int y = 0; y < SMALL_H; y++) for (int x = 0; x < SMALL_W; x++) {
        int r = 0, g = 0, b = 0, n = 0;
        for (int yy = 0; yy < bh; yy += step_y) {
            const BYTE* row = scr + (y * bh + yy) * stride + x * bw;
            for (int xx = 0; xx < bw; xx += step_x) { DWORD c = pal[row[xx]]; r += (c >> 16) & 255; g += (c >> 8) & 255; b += c & 255; n++; }
        }
        DWORD c = ((r / n) << 16) | ((g / n) << 8) | (b / n);
        g_small[y * SMALL_W + x] = c; sum = sum * 31 + c;
    }
    blur_small();
    if (sum == g_small_sum) return 2;       /* unchanged since the last look */
    g_small_sum = sum;
    return 1;
}

/* live art for one side: mirror continuation of the picture edge, dimmed, darker towards the outside */
static void render_side(SIDE* s, int is_right, int view_w, int view_h)
{
    int w = s->ww / ART_DIV, h = s->wh / ART_DIV;
    if (w > ART_MAX_W) w = ART_MAX_W;
    if (h > ART_MAX_H) h = ART_MAX_H;
    if (w < 8 || h < 8) return;
    if (!s->dib || s->w != w || s->h != h) {
        if (s->dib) DeleteObject(s->dib);
        BITMAPINFO bi; memset(&bi, 0, sizeof(bi));
        bi.bmiHeader.biSize = sizeof(bi.bmiHeader); bi.bmiHeader.biWidth = w; bi.bmiHeader.biHeight = -h;
        bi.bmiHeader.biPlanes = 1; bi.bmiHeader.biBitCount = 32; bi.bmiHeader.biCompression = BI_RGB;
        s->dib = CreateDIBSection(NULL, &bi, DIB_RGB_COLORS, (void**)&s->px, NULL, 0);
        s->w = w; s->h = h;
        if (!s->dib) return;
    }
    /* g_small columns per art pixel, 16.16 fixed point: (window px per art px) / (window px per g_small column) */
    int k = ((s->ww * SMALL_W * 256) / view_w) * 256 / w;
    for (int y = 0; y < h; y++) {
        int fy = (y * 2 + 1) * (SMALL_H << 8) / (h * 2) - 128;            /* 24.8 fixed point in g_small */
        if (fy < 0) fy = 0;
        int y0 = fy >> 8, wy = fy & 255, y1 = y0 + 1 < SMALL_H ? y0 + 1 : y0;
        for (int x = 0; x < w; x++) {
            int d = is_right ? x : w - 1 - x;                             /* distance from the picture, art pixels */
            /* same distance inside the picture (mirror), in g_small columns */
            int fx = (((d * 2 + 1) * k) >> 9) - 128;
            if (fx < 0) fx = 0;
            int x0 = fx >> 8, wx = fx & 255;
            x0 %= 2 * SMALL_W;                                            /* bars wider than the picture: mirror back */
            if (x0 >= SMALL_W) { x0 = 2 * SMALL_W - 1 - x0; wx = 255 - wx; x0 = x0 > 0 ? x0 - 1 : 0; }
            if (x0 >= SMALL_W - 1) { x0 = SMALL_W - 1; wx = 0; }
            int xa = is_right ? SMALL_W - 1 - x0 : x0, xb = is_right ? (xa > 0 ? xa - 1 : 0) : (xa + 1 < SMALL_W ? xa + 1 : xa);
            DWORD c00 = g_small[y0 * SMALL_W + xa], c01 = g_small[y0 * SMALL_W + xb];
            DWORD c10 = g_small[y1 * SMALL_W + xa], c11 = g_small[y1 * SMALL_W + xb];
            int fade = cfg_side_dim * (100 - 45 * d / w);                 /* percent * 100 */
            DWORD out = 0;
            for (int sh = 0; sh <= 16; sh += 8) {
                int a = (int)((c00 >> sh) & 255) * (256 - wx) + (int)((c01 >> sh) & 255) * wx;
                int b = (int)((c10 >> sh) & 255) * (256 - wx) + (int)((c11 >> sh) & 255) * wx;
                int v = (a * (256 - wy) + b * wy) >> 16;
                out |= (DWORD)(v * fade / 10000) << sh;
            }
            s->px[y * w + x] = out;
        }
    }
    (void)view_h;
}

/* ------------------------------------------------------------------ centre picture for the main menu
   The main menu is a 1024x768 picture with the menu items drawn on top. When the user supplies a high-resolution
   version of that picture (SideArt\center.bmp, made by the installer from center.png / .jpg), a third window shows it
   over the middle of the desktop and everything the game drew on top of its own background (menu items, cursor,
   version text) is laid over it at the same screen positions, so the mouse keeps working unchanged.
   - SQPicture::Draw is hooked to learn which full-screen picture is the current background (and to copy it);
   - FlipPages is hooked to copy each finished frame;
   - "drawn on top" = pixels where the frame differs from the background. */
#define MENU_W 1024
#define MENU_H 768
#define THIN_W 8                  /* strips up to this wide/high and long enough are not menu text */
#define MASK_TOLERANCE 36         /* summed RGB difference up to which two colours count as the same */
static BYTE g_ref[MENU_W * MENU_H];      /* background the game drew (palette indices) */
static BYTE g_front[MENU_W * MENU_H];    /* finished frame, copied when the game presents it */
static BYTE g_refc[MENU_W * MENU_H];     /* overlay thread's copies */
static BYTE g_cur[MENU_W * MENU_H];
static volatile LONG g_ref_seq, g_front_seq, g_buf_lock;
static DWORD g_ref_hash;
static const BYTE* g_ref_src;
static DWORD g_menu_hash[6];             /* backgrounds the centre picture replaces */
static int g_menu_hashes;

static void buf_lock(void) { while (InterlockedExchange(&g_buf_lock, 1)) Sleep(0); }
static void buf_unlock(void) { InterlockedExchange(&g_buf_lock, 0); }

/* game thread: SQPicture::Draw(x, y) is about to run. A full-screen picture at (0,0) starts a new background. */
static volatile LONG g_need_snap;
__attribute__((used)) void __cdecl c_pic_draw(void** pic, int x, int y)
{
    if (x || y || !pic || !*pic || *g_RealLx != MENU_W || *g_RealLy != MENU_H) return;
    const BYTE* p = (const BYTE*)*pic;
    if (*(const short*)p != MENU_W || *(const short*)(p + 2) != MENU_H) return;
    p += 4;
    g_need_snap = 1;
    DWORD h = 2166136261u;
    for (int i = 0; i < MENU_W * MENU_H; i += 61) h = (h ^ p[i]) * 16777619u;
    if (p == g_ref_src && h == g_ref_hash) return;
    buf_lock(); memcpy(g_ref, p, MENU_W * MENU_H); g_ref_src = p; g_ref_hash = h; buf_unlock();
    InterlockedIncrement(&g_ref_seq);
}
/* game thread: ShowString() is about to draw text. The menu is painted as: background picture, panel pieces
   (sprites), then the text items - so the frame as it is just before the first text after a background draw is
   the complete "nothing drawn on top yet" reference, whatever the panel was painted with. */
__attribute__((used)) void __cdecl c_text_draw(void)
{
    if (!g_need_snap || *g_RealLx != MENU_W || *g_RealLy != MENU_H) return;
    g_need_snap = 0;
    const BYTE* scr = *g_ScreenPtr; int stride = *g_SCRSizeX;
    if (!scr || stride < MENU_W) return;
    int changed = 0;
    for (int y = 0; y < MENU_H && !changed; y += 3) {
        const BYTE* s = scr + y * stride; const BYTE* d = g_ref + y * MENU_W;
        for (int x = 0; x < MENU_W; x++) if (s[x] != d[x]) { changed = 1; break; }
    }
    if (!changed) return;
    buf_lock();
    for (int y = 0; y < MENU_H; y++) memcpy(g_ref + y * MENU_W, scr + y * stride, MENU_W);
    buf_unlock();
    InterlockedIncrement(&g_ref_seq);
}
/* game thread: FlipPages() is about to present the frame */
__attribute__((used)) void __cdecl c_flip(void)
{
    if (*g_RealLx != MENU_W || *g_RealLy != MENU_H) return;
    const BYTE* scr = *g_ScreenPtr; int stride = *g_SCRSizeX;
    if (!scr || stride < MENU_W) return;
    buf_lock();
    for (int y = 0; y < MENU_H; y++) memcpy(g_front + y * MENU_W, scr + y * stride, MENU_W);
    buf_unlock();
    InterlockedIncrement(&g_front_seq);
}

/* entry hook for an exported game routine with the usual prologue  push ebp / mov ebp,esp / sub esp,imm8.
   kind 0: cdecl, no arguments passed on;  kind 1: thiscall(x, y) -> cfunc(this, x, y) */
static int hook_entry(const char* export_name, void* cfunc, int kind)
{
    BYTE* fn = (BYTE*)GetProcAddress(GetModuleHandleA(NULL), export_name);
    if (!fn || fn[0] != 0x55 || fn[1] != 0x8B || fn[2] != 0xEC || fn[4] != 0xEC || (fn[3] != 0x83 && fn[3] != 0x81)) return 0;
    int plen = fn[3] == 0x83 ? 6 : 9;                             /* sub esp,imm8 / sub esp,imm32 */
    BYTE* s = (BYTE*)VirtualAlloc(NULL, 64, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!s) return 0;
    BYTE* p = s;
    *p++ = 0x60;                                                  /* pushad */
    if (kind == 1) {
        *p++ = 0xFF; *p++ = 0x74; *p++ = 0x24; *p++ = 0x28;       /* push [esp+40] = y */
        *p++ = 0xFF; *p++ = 0x74; *p++ = 0x24; *p++ = 0x28;       /* push [esp+40] = x */
        *p++ = 0x51;                                              /* push ecx = this */
    }
    *p++ = 0xE8; *(DWORD*)p = (DWORD)((BYTE*)cfunc - (p + 4)); p += 4;
    if (kind == 1) { *p++ = 0x83; *p++ = 0xC4; *p++ = 0x0C; }     /* add esp,12 */
    *p++ = 0x61;                                                  /* popad */
    memcpy(p, fn, plen); p += plen;                               /* the displaced prologue */
    *p++ = 0xE9; *(DWORD*)p = (DWORD)((fn + plen) - (p + 4));
    BYTE j[9]; j[0] = 0xE9; *(DWORD*)(j + 1) = (DWORD)(s - (fn + 5));
    for (int i = 5; i < plen; i++) j[i] = 0x90;
    return write_code(fn, j, plen);
}

static struct {
    HWND hwnd;
    HBITMAP src; int sw, sh;             /* the user's picture */
    HBITMAP bg; DWORD* bgpx;             /* ... scaled to the window, top-down 32 bpp */
    HBITMAP comp; DWORD* px;             /* what the window shows */
    int w, h, x, y, shown;
    int vx, vw;                          /* the game view inside the window */
    int gx[4100];                        /* window column -> game x, 24.8 fixed point */
    RECT last;                           /* area composed last time */
    LONG seen_front, seen_ref;
    int fade; DWORD pal_max;
    int ok;                              /* hooks installed and picture loaded */
} g_ctr;

static HBITMAP make_dib(int w, int h, DWORD** px)
{
    BITMAPINFO bi; memset(&bi, 0, sizeof(bi));
    bi.bmiHeader.biSize = sizeof(bi.bmiHeader); bi.bmiHeader.biWidth = w; bi.bmiHeader.biHeight = -h;
    bi.bmiHeader.biPlanes = 1; bi.bmiHeader.biBitCount = 32; bi.bmiHeader.biCompression = BI_RGB;
    return CreateDIBSection(NULL, &bi, DIB_RGB_COLORS, (void**)px, NULL, 0);
}

static int ctr_resize(int w, int h, int vx, int vw)
{
    if (g_ctr.bg && g_ctr.w == w && g_ctr.h == h && g_ctr.vx == vx && g_ctr.vw == vw) return 1;
    if (w > 4096 || w < 16 || h < 16) return 0;
    if (g_ctr.bg) DeleteObject(g_ctr.bg);
    if (g_ctr.comp) DeleteObject(g_ctr.comp);
    g_ctr.bg = make_dib(w, h, &g_ctr.bgpx);
    g_ctr.comp = make_dib(w, h, &g_ctr.px);
    if (!g_ctr.bg || !g_ctr.comp) return 0;
    HDC sdc = CreateCompatibleDC(NULL), ddc = CreateCompatibleDC(NULL);
    HGDIOBJ so = SelectObject(sdc, g_ctr.src), dobj = SelectObject(ddc, g_ctr.bg);
    SetStretchBltMode(ddc, HALFTONE); SetBrushOrgEx(ddc, 0, 0, NULL);
    StretchBlt(ddc, 0, 0, w, h, sdc, 0, 0, g_ctr.sw, g_ctr.sh, SRCCOPY);
    GdiFlush();
    SelectObject(sdc, so); SelectObject(ddc, dobj); DeleteDC(sdc); DeleteDC(ddc);
    g_ctr.w = w; g_ctr.h = h; g_ctr.vx = vx; g_ctr.vw = vw;
    for (int x = 0; x < w; x++) {
        int lx = x - vx;
        g_ctr.gx[x] = (lx < 0 || lx >= vw) ? -1 : (((2 * lx + 1) * MENU_W * 128) / vw - 128 < 0 ? 0 : ((2 * lx + 1) * MENU_W * 128) / vw - 128);
    }
    g_ctr.seen_front = g_ctr.seen_ref = -1;
    SetRectEmpty(&g_ctr.last);
    return 1;
}

/* g_same[frame index][background index] = 1 when the two palette entries look alike. The game repaints parts of
   the menu from other pictures whose pixels use different palette entries of (nearly) the same colour;
   those must not count as "drawn on top". */
static BYTE g_same[256 * 256];
#define DIFFERS(c, r) (!g_same[((c) << 8) | (r)])

static void build_same(const DWORD* pal)
{
    for (int a = 0; a < 256; a++) for (int b = 0; b < 256; b++) {
        int dr = (int)((pal[a] >> 16) & 255) - (int)((pal[b] >> 16) & 255), dg = (int)((pal[a] >> 8) & 255) - (int)((pal[b] >> 8) & 255), db = (int)(pal[a] & 255) - (int)(pal[b] & 255);
        if (dr < 0) dr = -dr;
        if (dg < 0) dg = -dg;
        if (db < 0) db = -db;
        g_same[(a << 8) | b] = (BYTE)(dr + dg + db <= MASK_TOLERANCE);
    }
}

static BYTE g_mask[MENU_W * MENU_H];     /* 1 = drawn on top of the background */
/* A screen with its own picture: the reference (background + panels, as the game painted them before its first
   text) is frozen shortly after the screen appears, so that whatever the game changes later - selections, pressed
   buttons - is laid over the picture. Things the game paints before its first text and that depend on the state
   of the game (map previews, the selected row of a list) would end up inside that reference; the areas listed in
   SideArt\<ID>_rects.txt ("x,y,w,h" per line, menu pixels) therefore always show the game's own frame. */
static RECT g_live[8]; static int g_lives;
static int g_frozen; static DWORD g_ref_tick;

/* mask = where the frame differs from the background, minus long hairlines (panel pieces the game paints after
   the first text leave 1-2 px wide straight edges; text never has such long straight runs). Returns the bounding box. */
static int build_mask(int* bx0, int* by0, int* bx1, int* by1)
{
    for (int i = 0; i < MENU_W * MENU_H; i++) g_mask[i] = (BYTE)DIFFERS(g_cur[i], g_refc[i]);
    /* vertical strips: rows where everything masked inside an 8 px wide window is isolated from both sides */
    for (int x = 1; x + THIN_W < MENU_W; x++) {
        int run = 0;
        for (int y = 0; y <= MENU_H; y++) {
            int thin = 0;
            if (y < MENU_H) {
                const BYTE* m = g_mask + y * MENU_W + x;
                if (!m[-1] && !m[THIN_W]) for (int k = 0; k < THIN_W; k++) if (m[k]) { thin = 1; break; }
            }
            if (thin) { run++; continue; }
            if (run >= 60) for (int k = y - run; k < y; k++) memset(g_mask + k * MENU_W + x, 0, THIN_W);
            run = 0;
        }
    }
    /* horizontal strips, the same turned by 90 degrees */
    for (int y = 1; y + THIN_W < MENU_H; y++) {
        int run = 0;
        for (int x = 0; x <= MENU_W; x++) {
            int thin = 0;
            if (x < MENU_W) {
                const BYTE* m = g_mask + y * MENU_W + x;
                if (!m[-MENU_W] && !m[THIN_W * MENU_W]) for (int k = 0; k < THIN_W; k++) if (m[k * MENU_W]) { thin = 1; break; }
            }
            if (thin) { run++; continue; }
            if (run >= 90) for (int k = x - run; k < x; k++) for (int j = 0; j < THIN_W; j++) g_mask[(y + j) * MENU_W + k] = 0;
            run = 0;
        }
    }
    for (int i = 0; i < g_lives; i++)
        for (int y = g_live[i].top; y < g_live[i].bottom; y++) memset(g_mask + y * MENU_W + g_live[i].left, 1, g_live[i].right - g_live[i].left);
    int x0 = MENU_W, y0 = MENU_H, x1 = -1, y1 = -1;
    for (int y = 0; y < MENU_H; y++) {
        const BYTE* m = g_mask + y * MENU_W;
        int a = 0; while (a < MENU_W && !m[a]) a++;
        if (a == MENU_W) continue;
        int b = MENU_W - 1; while (!m[b]) b--;
        if (a < x0) x0 = a;
        if (b > x1) x1 = b;
        if (y < y0) y0 = y;
        y1 = y;
    }
    *bx0 = x0; *by0 = y0; *bx1 = x1; *by1 = y1;
    return x1 >= 0;
}

static void ctr_compose(const RECT* r, const DWORD* pal)
{
    int fade = g_ctr.fade, w = g_ctr.w, h = g_ctr.h;
    for (int y = r->top; y < r->bottom; y++) {
        DWORD* out = g_ctr.px + y * w; const DWORD* bg = g_ctr.bgpx + y * w;
        int gy = ((2 * y + 1) * MENU_H * 128) / h - 128;
        if (gy < 0) gy = 0;
        int y0 = gy >> 8, wy = gy & 255, y1 = y0 + 1 < MENU_H ? y0 + 1 : y0;
        const BYTE* c0 = g_cur + y0 * MENU_W; const BYTE* c1 = g_cur + y1 * MENU_W;
        const BYTE* k0 = g_mask + y0 * MENU_W; const BYTE* k1 = g_mask + y1 * MENU_W;
        for (int x = r->left; x < r->right; x++) {
            DWORD b = bg[x];
            if (fade < 256) b = ((((b >> 16) & 255) * fade >> 8) << 16) | ((((b >> 8) & 255) * fade >> 8) << 8) | ((b & 255) * fade >> 8);
            int gx = g_ctr.gx[x];
            if (gx < 0) { out[x] = b; continue; }
            int x0 = gx >> 8, wx = gx & 255, x1 = x0 + 1 < MENU_W ? x0 + 1 : x0;
            int m00 = k0[x0], m01 = k0[x1], m10 = k1[x0], m11 = k1[x1];
            if (!(m00 | m01 | m10 | m11)) { out[x] = b; continue; }
            int w00 = (256 - wx) * (256 - wy) >> 8, w01 = wx * (256 - wy) >> 8, w10 = (256 - wx) * wy >> 8;
            int w11 = 256 - w00 - w01 - w10;
            int a = 0, cr = 0, cg = 0, cb = 0;
            if (m00) { DWORD c = pal[c0[x0]]; a += w00; cr += ((c >> 16) & 255) * w00; cg += ((c >> 8) & 255) * w00; cb += (c & 255) * w00; }
            if (m01) { DWORD c = pal[c0[x1]]; a += w01; cr += ((c >> 16) & 255) * w01; cg += ((c >> 8) & 255) * w01; cb += (c & 255) * w01; }
            if (m10) { DWORD c = pal[c1[x0]]; a += w10; cr += ((c >> 16) & 255) * w10; cg += ((c >> 8) & 255) * w10; cb += (c & 255) * w10; }
            if (m11) { DWORD c = pal[c1[x1]]; a += w11; cr += ((c >> 16) & 255) * w11; cg += ((c >> 8) & 255) * w11; cb += (c & 255) * w11; }
            int ia = 256 - a;
            out[x] = (((((b >> 16) & 255) * ia + cr) >> 8) << 16) | (((((b >> 8) & 255) * ia + cg) >> 8) << 8) | (((b & 255) * ia + cb) >> 8);
        }
    }
}

/* returns 1 while the centre window should be shown */
static HBITMAP g_def_center;
static DWORD g_set_hash; static int g_set_valid;        /* the screen whose pictures are loaded */
static int ctr_update(int win_x, int win_y, int win_w, int win_h, int bar, int view_w, int* out_cw)
{
    if (!g_ctr.ok || *g_RealLx != MENU_W || *g_RealLy != MENU_H) return 0;
    int known = 0;
    for (int i = 0; i < g_menu_hashes; i++) if (g_menu_hash[i] == g_ref_hash) known = 1;
    if (g_ctr.src && g_ctr.src != g_def_center) known = 1;         /* this screen has its own picture */
    else if (g_set_valid && g_set_hash != g_ref_hash) known = 0;   /* the next screen is not presented yet */
    if (!known || !g_ref_src || !g_ctr.src) return 0;
    int cw = g_ctr.sw * win_h / g_ctr.sh;                 /* picture at window height, aspect kept */
    if (cw > win_w) cw = win_w;
    cw &= ~1;
    if (cw < view_w) return 0;                            /* the picture must cover the game view */
    int ox = (win_w - cw) / 2;
    if (!ctr_resize(cw, win_h, bar - ox, view_w)) return 0;
    *out_cw = cw;

    LONG fs = g_front_seq, rs = g_ref_seq;
    int full = 0, own = g_ctr.src != g_def_center;
    if (rs != g_ctr.seen_ref) {
        g_ctr.pal_max = 0;
        /* a screen with its own picture keeps its frozen reference, also while the background of the next screen
           is already drawn but that screen is not presented yet */
        if (own && (g_frozen || g_set_hash != g_ref_hash)) g_ctr.seen_ref = rs;
        else { full = 1; g_ref_tick = GetTickCount(); }
    }
    if (own && !g_frozen && !full && g_set_hash == g_ref_hash && GetTickCount() - g_ref_tick >= 400) g_frozen = 1;
    if (fs != g_ctr.seen_front || full) {
        buf_lock();
        if (full) memcpy(g_refc, g_ref, sizeof(g_refc));
        memcpy(g_cur, g_front, sizeof(g_cur));
        buf_unlock();
        g_ctr.seen_front = fs; g_ctr.seen_ref = rs;

        DWORD pal[256], sum = 0;
        for (int i = 0; i < 256; i++) { BYTE r = 0, g = 0, b = 0; g_GetPalColor((BYTE)i, &r, &g, &b); pal[i] = (r << 16) | (g << 8) | b; sum += r + g + b; }
        static DWORD pal_id; DWORD id = 2166136261u;
        for (int i = 0; i < 256; i++) id = (id ^ pal[i]) * 16777619u;
        if (id != pal_id) { pal_id = id; build_same(pal); full = 1; }
        if (sum > g_ctr.pal_max) g_ctr.pal_max = sum;
        int fade = g_ctr.pal_max ? (int)(sum / (g_ctr.pal_max / 256 + 1)) : 256;   /* palette fades dim the picture too */
        if (fade > 244) fade = 256;
        if (fade != g_ctr.fade) { g_ctr.fade = fade; full = 1; }

        int x0, y0, x1, y1;
        build_mask(&x0, &y0, &x1, &y1);
        RECT now; SetRectEmpty(&now);
        if (x1 >= 0) {
            now.left = g_ctr.vx + x0 * view_w / MENU_W - 3; now.right = g_ctr.vx + (x1 + 1) * view_w / MENU_W + 3;
            now.top = y0 * win_h / MENU_H - 3; now.bottom = (y1 + 1) * win_h / MENU_H + 3;
        }
        RECT all = { 0, 0, g_ctr.w, g_ctr.h }, todo;
        if (full) todo = all;
        else { UnionRect(&todo, &now, &g_ctr.last); IntersectRect(&todo, &todo, &all); }
        IntersectRect(&now, &now, &all);
        g_ctr.last = now;
        if (!IsRectEmpty(&todo)) { ctr_compose(&todo, pal); if (g_ctr.shown) InvalidateRect(g_ctr.hwnd, &todo, FALSE); }
    }
    int x = win_x + ox;
    if (!g_ctr.shown || g_ctr.x != x || g_ctr.y != win_y) {
        HDWP dw = BeginDeferWindowPos(1);
        if (dw) dw = DeferWindowPos(dw, g_ctr.hwnd, HWND_TOP, x, win_y, cw, win_h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
        if (dw) EndDeferWindowPos(dw);
        g_ctr.x = x; g_ctr.y = win_y; g_ctr.shown = 1;
        InvalidateRect(g_ctr.hwnd, NULL, FALSE);
    }
    UpdateWindow(g_ctr.hwnd);
    return 1;
}

static void ctr_hide(void)
{
    if (!g_ctr.shown) return;
    HDWP dw = BeginDeferWindowPos(1);
    if (dw) dw = DeferWindowPos(dw, g_ctr.hwnd, NULL, 0, 0, 0, 0, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_HIDEWINDOW);
    if (dw) EndDeferWindowPos(dw);
    g_ctr.shown = 0;
}

/* g_small from the centre picture, so the side art continues it instead of the game frame */
static void small_from_center(void)
{
    int bw = g_ctr.w / SMALL_W, bh = g_ctr.h / SMALL_H;
    if (bw < 1 || bh < 1) return;
    for (int y = 0; y < SMALL_H; y++) for (int x = 0; x < SMALL_W; x++) {
        int r = 0, g = 0, b = 0, n = 0;
        for (int yy = 0; yy < bh; yy += 4) {
            const DWORD* row = g_ctr.bgpx + (y * bh + yy) * g_ctr.w + x * bw;
            for (int xx = 0; xx < bw; xx += 4) { DWORD c = row[xx]; r += (c >> 16) & 255; g += (c >> 8) & 255; b += c & 255; n++; }
        }
        g_small[y * SMALL_W + x] = ((r / n) << 16) | ((g / n) << 8) | (b / n);
    }
    blur_small();
}

static void side_hide(void)
{
    for (int i = 0; i < 2; i++) if (g_side[i].shown) {
        HDWP dw = BeginDeferWindowPos(1);
        if (dw) dw = DeferWindowPos(dw, g_side[i].hwnd, NULL, 0, 0, 0, 0, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_HIDEWINDOW);
        if (dw) EndDeferWindowPos(dw);
        g_side[i].shown = 0;
    }
}

static void ctr_paint(HDC dc, const RECT* r)
{
    if (!g_ctr.comp) return;
    HDC mem = CreateCompatibleDC(dc);
    HGDIOBJ old = SelectObject(mem, g_ctr.comp);
    BitBlt(dc, r->left, r->top, r->right - r->left, r->bottom - r->top, mem, r->left, r->top, SRCCOPY);
    SelectObject(mem, old);
    DeleteDC(mem);
}

/* main-menu backgrounds of the two games (id = hash of the picture's palette indices), plus MenuHash from the ini */
static void ctr_init_hashes(void)
{
    static const DWORD builtin[] = { MENU_HASH_AC, MENU_HASH_FB };
    for (int i = 0; i < (int)(sizeof(builtin) / sizeof(builtin[0])); i++) if (builtin[i]) g_menu_hash[g_menu_hashes++] = builtin[i];
    DWORD v = 0; int digits = 0;
    for (const char* p = cfg_menu_hash; ; p++) {
        char c = *p; int d = -1;
        if (c >= '0' && c <= '9') d = c - '0';
        else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
        else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
        if (d >= 0) { v = (v << 4) | (DWORD)d; digits++; }
        else { if (digits && g_menu_hashes < 6) g_menu_hash[g_menu_hashes++] = v; v = 0; digits = 0; }
        if (!c) break;
    }
}

/* ---- pictures per menu screen.  Every menu screen has its own background picture, known here by its id (the hash
   the log shows). SideArt\<ID>_center.bmp / <ID>_left.bmp / <ID>_right.bmp, when present, are shown for that screen;
   screens without them get center.bmp (main menu only) and left.bmp / right.bmp as before. */
static int g_def_cw, g_def_ch;
static HBITMAP g_def_side[2]; static int g_def_sw[2], g_def_sh[2];
static HBITMAP g_set_center, g_set_side[2];

static void rects_load(DWORD hash)
{
    char rel[64], path[MAX_PATH], buf[512]; DWORD got = 0;
    g_lives = 0;
    wsprintfA(rel, "SideArt\\%08X_rects.txt", (unsigned)hash);
    if (!game_path(path, rel)) return;
    HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    if (!ReadFile(f, buf, sizeof(buf) - 1, &got, NULL)) got = 0;
    CloseHandle(f);
    buf[got] = 0;
    int v[4], n = 0, cur = -1;
    for (DWORD i = 0; i <= got; i++) {
        char c = buf[i];
        if (c >= '0' && c <= '9') { cur = (cur < 0 ? 0 : cur) * 10 + (c - '0'); if (cur > 4096) cur = 4096; continue; }
        if (cur < 0) continue;
        v[n++] = cur; cur = -1;
        if (n < 4) continue;
        n = 0;
        RECT r = { v[0], v[1], v[0] + v[2], v[1] + v[3] };
        if (r.right > MENU_W) r.right = MENU_W;
        if (r.bottom > MENU_H) r.bottom = MENU_H;
        if (r.left < r.right && r.top < r.bottom && g_lives < 8) g_live[g_lives++] = r;
    }
}

static void art_select(DWORD hash)
{
    if (g_set_valid && hash == g_set_hash) return;
    g_set_valid = 1; g_set_hash = hash;
    char name[64]; int w = 0, h = 0;
    HBITMAP old_c = g_set_center, old_s[2] = { g_set_side[0], g_set_side[1] };
    wsprintfA(name, "SideArt\\%08X_center.bmp", (unsigned)hash);
    g_set_center = load_image(name, &w, &h);
    if (g_set_center) { g_ctr.src = g_set_center; g_ctr.sw = w; g_ctr.sh = h; }
    else { g_ctr.src = g_def_center; g_ctr.sw = g_def_cw; g_ctr.sh = g_def_ch; }
    g_ctr.w = 0;                                                /* the scaled copy is rebuilt */
    g_frozen = 0;
    if (g_set_center) rects_load(hash); else g_lives = 0;
    for (int i = 0; i < 2; i++) {
        wsprintfA(name, "SideArt\\%08X_%s.bmp", (unsigned)hash, i ? "right" : "left");
        g_set_side[i] = g_set_center ? load_image(name, &w, &h) : NULL;
        if (g_set_side[i]) { g_side[i].custom = g_set_side[i]; g_side[i].cw = w; g_side[i].ch = h; }
        else { g_side[i].custom = g_def_side[i]; g_side[i].cw = g_def_sw[i]; g_side[i].ch = g_def_sh[i]; }
        g_side[i].painted = NULL;
        if (g_side[i].hwnd) InvalidateRect(g_side[i].hwnd, NULL, FALSE);
        if (old_s[i]) DeleteObject(old_s[i]);
    }
    if (old_c) DeleteObject(old_c);
    { static int lines; if (lines < 40) { lines++; char b[96]; wsprintfA(b, "pictures: screen %08X centre %d left %d right %d live areas %d", (unsigned)hash, g_set_center != NULL, g_set_side[0] != NULL, g_set_side[1] != NULL, g_lives); log_line(b); } }
}

/* DumpScreens=1: every menu background, as it is right before the game writes its texts on it, goes to
   SideArt\dump\<ID>.bmp - the source material for per-screen pictures */
static void dump_screen(void)
{
    static LONG seen = -1, done = -1; static DWORD since;
    LONG seq = g_ref_seq;
    if (seq != seen) { seen = seq; since = GetTickCount(); return; }
    if (seq == done || GetTickCount() - since < 1200 || !g_ref_src) return;
    done = seq;
    char rel[64], path[MAX_PATH];
    if (!game_path(path, "SideArt\\dump")) return;
    CreateDirectoryA(path, NULL);
    wsprintfA(rel, "SideArt\\dump\\%08X.bmp", (unsigned)g_ref_hash);
    if (!game_path(path, rel)) return;
    static BYTE row[MENU_W * 3];
    DWORD pal[256];
    for (int i = 0; i < 256; i++) { BYTE r = 0, g = 0, b = 0; g_GetPalColor((BYTE)i, &r, &g, &b); pal[i] = (r << 16) | (g << 8) | b; }
    HANDLE f = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    BITMAPFILEHEADER fh; BITMAPINFOHEADER ih; DWORD wr;
    memset(&fh, 0, sizeof(fh)); memset(&ih, 0, sizeof(ih));
    fh.bfType = 0x4D42; fh.bfOffBits = sizeof(fh) + sizeof(ih); fh.bfSize = fh.bfOffBits + MENU_W * MENU_H * 3;
    ih.biSize = sizeof(ih); ih.biWidth = MENU_W; ih.biHeight = -MENU_H; ih.biPlanes = 1; ih.biBitCount = 24;
    WriteFile(f, &fh, sizeof(fh), &wr, NULL); WriteFile(f, &ih, sizeof(ih), &wr, NULL);
    buf_lock();
    for (int y = 0; y < MENU_H; y++) {
        const BYTE* s = g_ref + y * MENU_W;
        for (int x = 0; x < MENU_W; x++) { DWORD c = pal[s[x]]; row[x * 3] = (BYTE)c; row[x * 3 + 1] = (BYTE)(c >> 8); row[x * 3 + 2] = (BYTE)(c >> 16); }
        WriteFile(f, row, sizeof(row), &wr, NULL);
    }
    buf_unlock();
    CloseHandle(f);
}

static void side_update(void)
{
    if (!g_game_wnd || !IsWindow(g_game_wnd)) {
        g_game_wnd = NULL;
        EnumWindows(find_game_wnd, (LPARAM)&g_game_wnd);
        if (!g_game_wnd) { side_hide(); ctr_hide(); return; }
        for (int i = 0; i < 2; i++) SetWindowLongPtrA(g_side[i].hwnd, GWLP_HWNDPARENT, (LONG_PTR)g_game_wnd);
        SetWindowLongPtrA(g_ctr.hwnd, GWLP_HWNDPARENT, (LONG_PTR)g_game_wnd);
    }
    int lx = *g_RealLx, ly = *g_RealLy;
    /* cnc-ddraw hooks GetClientRect / ClientToScreen / SetWindowPos and reports the game resolution instead of
       the real window size, so the real geometry is taken from GetWindowInfo and windows are moved with DeferWindowPos */
    WINDOWINFO wi; wi.cbSize = sizeof(wi);
    if (!IsWindowVisible(g_game_wnd) || IsIconic(g_game_wnd) || !GetWindowInfo(g_game_wnd, &wi) ||
        lx < 320 || ly < 200) { side_hide(); ctr_hide(); return; }
    RECT rc = { 0, 0, wi.rcClient.right - wi.rcClient.left, wi.rcClient.bottom - wi.rcClient.top };
    POINT org = { wi.rcClient.left, wi.rcClient.top };
    int menu = (lx == MENU_W && ly == MENU_H);
    /* cnc-ddraw keeps the aspect ratio and centres the picture in its window */
    int win_w = rc.right, win_h = rc.bottom & ~1;      /* cnc-ddraw makes its borderless window 1 px taller than the screen */
    int view_w = win_h * lx / ly;
    if (view_w > win_w) view_w = win_w;
    int bar = (win_w - view_w) / 2;

    /* the id of every new menu background goes to the log: it is what MenuHash in the ini expects */
    if (g_ctr.ok) {
        static LONG seen = -1; static int lines;
        if (g_ref_seq != seen && lines < 60) { seen = g_ref_seq; lines++; char b[80]; wsprintfA(b, "centre picture: menu background id %08X", (unsigned)g_ref_hash); log_line(b); }
    }
    if (g_ctr.ok && menu) {
        /* The game draws the background of the next screen and may then be busy for seconds before it presents the
           first frame of that screen. The pictures change only together with that frame, not before it. */
        static DWORD pend_hash; static LONG pend_front; static int pending;
        DWORD h = g_ref_hash;
        if (!g_set_valid) art_select(h);
        else if (h != g_set_hash) {
            if (!pending || pend_hash != h) { pending = 1; pend_hash = h; pend_front = g_front_seq; }
            else if (g_front_seq != pend_front) { pending = 0; art_select(h); }
        } else pending = 0;
        if (cfg_dump) dump_screen();
    }
    int cw = 0, center = 0;
    if (menu && bar >= 48) center = ctr_update(org.x, org.y, win_w, win_h, bar, view_w, &cw);
    if (!center) ctr_hide();

    if (!cfg_side || (cfg_side == 1 && !menu)) { side_hide(); return; }
    if (center) { view_w = cw; bar = (win_w - cw) / 2; }             /* the side art then continues the centre picture */
    if (bar < 48) { side_hide(); return; }

    static int mode = -1;
    int state = 2;
    if (!g_side[0].custom || !g_side[1].custom) {
        if (center) { if (mode != 1) { small_from_center(); state = 1; } }
        else { state = grab_small(lx, ly); if (mode != 0 && state == 2) state = 1; }
    }
    if (state) mode = center;
    for (int i = 0; i < 2; i++) {
        SIDE* s = &g_side[i];
        int x = org.x + (i ? bar + view_w : 0), w = i ? win_w - bar - view_w : bar;
        int moved = !s->shown || s->x != x || s->y != org.y || s->ww != w || s->wh != win_h;
        s->x = x; s->y = org.y; s->ww = w; s->wh = win_h;
        if (!s->custom) {
            if (state == 0 && !s->dib) continue;                   /* nothing to show yet */
            if (state == 1 || moved || !s->dib) { render_side(s, i, view_w, win_h); InvalidateRect(s->hwnd, NULL, FALSE); }
        }
        if (moved) {
            HDWP dw = BeginDeferWindowPos(1);
            if (dw) dw = DeferWindowPos(dw, s->hwnd, HWND_TOP, x, org.y, w, win_h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
            if (dw) EndDeferWindowPos(dw);
            InvalidateRect(s->hwnd, NULL, FALSE);
            s->shown = 1;
        }
        /* These windows are WS_EX_TRANSPARENT, and such a window gets its WM_PAINT only after everything under it is
           painted - which may be never while the game window keeps an update region. So the paint is forced here,
           and repeated until the window really shows the current picture. */
        if (s->custom && s->painted != s->custom) {
            static DWORD last[2]; DWORD now = GetTickCount();
            if (now - last[i] >= 100) { last[i] = now; InvalidateRect(s->hwnd, NULL, FALSE); }
        }
        UpdateWindow(s->hwnd);
    }
}

static DWORD WINAPI side_thread(LPVOID unused)
{
    (void)unused;
    WNDCLASSA wc; memset(&wc, 0, sizeof(wc));
    wc.lpfnWndProc = side_proc; wc.hInstance = GetModuleHandleA(NULL); wc.lpszClassName = "ACWidescreenFixSide";
    if (!RegisterClassA(&wc)) return 0;
    HWND made[3];
    for (int i = 0; i < 3; i++) {
        made[i] = CreateWindowExA(WS_EX_NOACTIVATE | WS_EX_TRANSPARENT | WS_EX_LAYERED | WS_EX_TOOLWINDOW,
                                  wc.lpszClassName, "", WS_POPUP, 0, 0, 16, 16, NULL, NULL, wc.hInstance, NULL);
        if (!made[i]) return 0;
        SetLayeredWindowAttributes(made[i], 0, 255, LWA_ALPHA);
    }
    g_side[0].hwnd = made[0]; g_side[1].hwnd = made[1]; g_ctr.hwnd = g_ctr_hwnd = made[2];
    g_ctr.fade = 256;
    load_custom_art();
    for (int i = 0; i < 2; i++) { g_def_side[i] = g_side[i].custom; g_def_sw[i] = g_side[i].cw; g_def_sh[i] = g_side[i].ch; }
    if (g_side[0].custom || g_side[1].custom) log_line("side art: using pictures from SideArt");
    if (g_ctr.ok) {
        g_ctr.src = g_def_center = load_image("SideArt\\center.bmp", &g_ctr.sw, &g_ctr.sh);
        g_def_cw = g_ctr.sw; g_def_ch = g_ctr.sh;
    }
    for (;;) {
        MSG msg;
        while (PeekMessageA(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageA(&msg);
        side_update();
        MsgWaitForMultipleObjects(0, NULL, FALSE, g_ctr.shown ? 8 : (g_ctr.ok && *g_RealLx == MENU_W ? 40 : 200), QS_ALLINPUT);
    }
}

/* ================================================================== DirectDrawCreate hook */
typedef HRESULT (WINAPI *DDCREATE)(void*, void**, void*);
static DDCREATE g_dd_create;
static volatile LONG g_patched;

static void apply_patches(void)
{
    load_config();
    HMODULE exe = GetModuleHandleA(NULL);
    BYTE* base = (BYTE*)exe;
    IMAGE_NT_HEADERS* nt = (IMAGE_NT_HEADERS*)(base + ((IMAGE_DOS_HEADER*)base)->e_lfanew);
    IMAGE_SECTION_HEADER* sec = IMAGE_FIRST_SECTION(nt);        /* first section = .text */
    g_text_from = base + sec->VirtualAddress;
    g_text_to = g_text_from + sec->Misc.VirtualSize;

    log_line("ACWidescreenFix 1.4");
    log_line(apply_fog_patch());
    log_line(apply_tilecache_patch());

    g_RealLx = (int*)GetProcAddress(exe, "?RealLx@@3HA");
    g_RealLy = (int*)GetProcAddress(exe, "?RealLy@@3HA");
    g_ScreenPtr = (BYTE**)GetProcAddress(exe, "?ScreenPtr@@3PAXA");
    g_SCRSizeX = (int*)GetProcAddress(exe, "?SCRSizeX@@3HA");
    g_GetPalColor = (GETPALCOLOR)GetProcAddress(exe, "?GetPalColor@@YAXEPAE00@Z");
    if (!g_RealLx || !g_RealLy) { log_line("screen-size variables are not exported by this exe - hud patch, drag scroll and side art skipped"); return; }

    log_line(find_drag_vars());
    log_line(apply_hud_patch());

    if (!g_ScreenPtr || !g_SCRSizeX || !g_GetPalColor) { log_line("side art: frame buffer is not exported by this exe - not available"); return; }
    char art[MAX_PATH];
    int want_center = cfg_center || cfg_dump; (void)art;      /* per-screen pictures work without center.bmp */
    if (want_center) {
        ctr_init_hashes();
        if (hook_entry("?Draw@SQPicture@@QAEXHH@Z", c_pic_draw, 1) && hook_entry("?FlipPages@@YAXXZ", c_flip, 0) && hook_entry("?ShowString@@YAXHHPBDPAVRLCFont@@@Z", c_text_draw, 0)) g_ctr.ok = 1;
        log_line(g_ctr.ok ? "centre picture: hooks installed" : "centre picture: game routines not recognised - not available");
    }
    if (!cfg_side && !g_ctr.ok) log_line("side art: switched off (SideArt=0)");
    else if (CreateThread(NULL, 0, side_thread, NULL, 0, NULL)) log_line("side art: started");
}

static HRESULT WINAPI hook_DirectDrawCreate(void* guid, void** dd, void* outer)
{
    if (InterlockedExchange(&g_patched, 1) == 0) apply_patches();
    return g_dd_create(guid, dd, outer);
}

/* replaces <module>!DirectDrawCreate in the exe's import table; returns the previous target */
static FARPROC patch_iat(const char* module, FARPROC new_fn)
{
    BYTE* base = (BYTE*)GetModuleHandleA(NULL);
    IMAGE_DOS_HEADER* dos = (IMAGE_DOS_HEADER*)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return NULL;
    IMAGE_NT_HEADERS* nt = (IMAGE_NT_HEADERS*)(base + dos->e_lfanew);
    DWORD rva = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress;
    if (!rva) return NULL;
    for (IMAGE_IMPORT_DESCRIPTOR* d = (IMAGE_IMPORT_DESCRIPTOR*)(base + rva); d->FirstThunk; d++) {
        if (!str_ieq((const char*)(base + d->Name), module) || !d->OriginalFirstThunk) continue;
        IMAGE_THUNK_DATA* iat = (IMAGE_THUNK_DATA*)(base + d->FirstThunk);
        IMAGE_THUNK_DATA* org = (IMAGE_THUNK_DATA*)(base + d->OriginalFirstThunk);
        for (; iat->u1.Function && org->u1.AddressOfData; iat++, org++) {
            if (org->u1.Ordinal & IMAGE_ORDINAL_FLAG) continue;
            IMAGE_IMPORT_BY_NAME* imp = (IMAGE_IMPORT_BY_NAME*)(base + org->u1.AddressOfData);
            if (!str_ieq((const char*)imp->Name, "DirectDrawCreate")) continue;
            FARPROC prev = (FARPROC)iat->u1.Function;
            DWORD old;
            if (!VirtualProtect(&iat->u1.Function, sizeof(DWORD), PAGE_READWRITE, &old)) return NULL;
            iat->u1.Function = (DWORD)new_fn;
            VirtualProtect(&iat->u1.Function, sizeof(DWORD), old, &old);
            return prev;
        }
    }
    return NULL;
}

BOOL WINAPI DllMainCRTStartup(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(inst);
        static const char* const mods[2] = { "mdraw.dll", "csemu.dll" };
        for (int i = 0; i < 2 && !g_dd_create; i++) {
            FARPROC prev = patch_iat(mods[i], (FARPROC)hook_DirectDrawCreate);
            if (!prev) continue;
            /* cnc-ddraw if it is installed next to the game, otherwise the game's own wrapper */
            HMODULE cnc = LoadLibraryA("ddraw.dll");
            FARPROC cnc_create = cnc ? GetProcAddress(cnc, "DirectDrawCreate") : NULL;
            g_dd_create = (DDCREATE)(cnc_create ? cnc_create : prev);
        }
    }
    return TRUE;
}
