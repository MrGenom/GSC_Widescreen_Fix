/*
    C2WidescreenFix - dplayx.dll proxy for Cossacks II: Napoleonic Wars and Cossacks II: Battle for Europe (Steam)

    1. Forwards the DirectPlay exports to the real dplayx.dll in the system directory.

    2. Display layer.
       The game renders through Direct3D 8 in *windowed* mode into a borderless window and switches the
       desktop resolution itself with ChangeDisplaySettings (1024x768 for menus and videos, the chosen
       resolution in battle). On a multi-monitor desktop that stretches the menus over all monitors.
       Here the display mode is never changed. Instead:
         - ChangeDisplaySettings only records the resolution the game wants ("virtual" size);
         - the game window is placed on the real desktop so that the picture keeps its aspect ratio
           (1024x768 -> 1600x1200 in the middle of a 5760x1200 desktop; equal sizes -> 1:1). Direct3D
           stretches the back buffer to the window when presenting;
         - the game still believes its window is <virtual size> at (0,0): window / cursor functions and
           mouse messages are translated between the two coordinate systems;
         - a black backdrop window covers the rest of the desktop while the game is active.
       With SharpScaling=1 (what Install.bat sets) the window covers the whole desktop instead and the picture is
       scaled inside it by dgVoodoo with a proper resampling filter - see "Direct3D 8 presentation" below.

    Settings: C2WidescreenFix.ini next to the game exe, section [fix].  Log: C2WidescreenFix.log.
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

/* ================================================================== log */
static char g_log[65536];
static int g_log_len;
static CRITICAL_SECTION g_log_cs;

static void log_line(const char* msg)
{
    EnterCriticalSection(&g_log_cs);
    int n = lstrlenA(msg);
    if (g_log_len + n + 2 < (int)sizeof(g_log)) {
        memcpy(g_log + g_log_len, msg, n); g_log_len += n;
        g_log[g_log_len++] = '\r'; g_log[g_log_len++] = '\n';
        char path[MAX_PATH];
        if (game_path(path, "C2WidescreenFix.log")) {
            HANDLE f = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
            if (f != INVALID_HANDLE_VALUE) { DWORD w; WriteFile(f, g_log, g_log_len, &w, NULL); CloseHandle(f); }
        }
    }
    LeaveCriticalSection(&g_log_cs);
}
#define LOGF(...) do { char b_[320]; wsprintfA(b_, __VA_ARGS__); log_line(b_); } while (0)

/* ================================================================== settings */
static int cfg_layer = 1;        /* 1 = display layer on (no display mode changes, aspect-correct menus) */
static int cfg_d3dfs = 0;        /* SharpScaling=1: the Direct3D device is created as a full-screen one, so that dgVoodoo scales
                                    the picture with its resampling filter (see "Direct3D 8 presentation"). Needs dgVoodoo. */
static int cfg_fullwin = 0;      /* follows SharpScaling: the game window covers the whole desktop, the picture is scaled inside it */
static int cfg_menu_native = 0;  /* MenuNative=1: 1024x768 screens are shown unscaled in the middle of the desktop (needs SharpScaling) */
static int cfg_menu_scale = 100;  /* MenuScale: size of that picture in percent (100 = pixel for pixel, 0 = as large as fits) */
static int cfg_pool_mb = 624;     /* GamePoolMB: largest address-space reservation the game's memory manager may make (0 = do not interfere) */
static int cfg_menu_frame = 1;    /* MenuFrame: the menu frame is drawn at the edges of the monitor (needs the files made by Install.bat) */
static int cfg_menu_onpic = 1;    /* MenuOnPicture: the picture shows through the menu wherever the game draws nothing of its own */
static int cfg_mask_tol = 40;     /* MaskTolerance: how much a frame pixel may differ from the background and still count as background */
static int cfg_menu_sharpen = 60; /* MenuSharpen: sharpening of an enlarged picture in percent (0 = plain bilinear) */
static int cfg_debug = 0;        /* 1 = log every hooked call (first few hundred) */
static int cfg_hud_center = 1;   /* 1 = interface panels on the centre monitor when the picture is three monitors wide */
static int cfg_hud_width = 0;    /* width of that centre area in game pixels, 0 = one third of the screen */
static int cfg_terrain = 512;    /* size of the terrain geometry cache (the game: 128 chunks, not enough for wide screens) */

static void load_config(void)
{
    char ini[MAX_PATH];
    if (!game_path(ini, "C2WidescreenFix.ini")) return;
    cfg_layer = GetPrivateProfileIntA("fix", "DisplayLayer", cfg_layer, ini);
    cfg_debug = GetPrivateProfileIntA("fix", "Debug", cfg_debug, ini);
    cfg_d3dfs = GetPrivateProfileIntA("fix", "SharpScaling", cfg_d3dfs, ini);
    cfg_fullwin = cfg_d3dfs;
    cfg_menu_native = GetPrivateProfileIntA("fix", "MenuNative", cfg_menu_native, ini);
    cfg_menu_scale = GetPrivateProfileIntA("fix", "MenuScale", cfg_menu_scale, ini);
    if (cfg_menu_scale != 0 && cfg_menu_scale < 50) cfg_menu_scale = 100;
    cfg_pool_mb = GetPrivateProfileIntA("fix", "GamePoolMB", cfg_pool_mb, ini);
    cfg_menu_frame = GetPrivateProfileIntA("fix", "MenuFrame", cfg_menu_frame, ini);
    cfg_menu_onpic = GetPrivateProfileIntA("fix", "MenuOnPicture", cfg_menu_onpic, ini);
    cfg_mask_tol = GetPrivateProfileIntA("fix", "MaskTolerance", cfg_mask_tol, ini);
    cfg_menu_sharpen = GetPrivateProfileIntA("fix", "MenuSharpen", cfg_menu_sharpen, ini);
    if (cfg_menu_sharpen < 0) cfg_menu_sharpen = 0;
    if (cfg_menu_sharpen > 100) cfg_menu_sharpen = 100;
    cfg_terrain = GetPrivateProfileIntA("fix", "TerrainCache", cfg_terrain, ini);
    cfg_hud_center = GetPrivateProfileIntA("fix", "HudCenter", cfg_hud_center, ini);
    cfg_hud_width = GetPrivateProfileIntA("fix", "HudWidth", cfg_hud_width, ini);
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

/* ================================================================== import hooking */
/* replaces <module>!<func> in the exe's import table; returns the previous target or NULL */
static void* hook_import(const char* module, const char* func, void* new_fn)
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
            if (lstrcmpA((const char*)imp->Name, func)) continue;
            void* prev = (void*)iat->u1.Function;
            DWORD old;
            if (!VirtualProtect(&iat->u1.Function, sizeof(DWORD), PAGE_READWRITE, &old)) return NULL;
            iat->u1.Function = (DWORD)new_fn;
            VirtualProtect(&iat->u1.Function, sizeof(DWORD), old, &old);
            return prev;
        }
    }
    return NULL;
}

/* ================================================================== display layer */
static HWND g_main;              /* the game window */
static WNDPROC g_main_proc;      /* its original window procedure */
static HWND g_back;              /* black backdrop */
static int g_dw, g_dh;           /* real desktop size */
static int g_vw, g_vh;           /* resolution the game believes the desktop has */
static RECT g_view;              /* where the game picture sits on the real desktop */
static int g_active = 1;
static int g_dbg_left = 400;

#define DBG(...) do { if (cfg_debug && g_dbg_left > 0) { g_dbg_left--; LOGF(__VA_ARGS__); } } while (0)

static LONG (WINAPI *o_ChangeDisplaySettingsA)(DEVMODEA*, DWORD);
static BOOL (WINAPI *o_SetWindowPos)(HWND, HWND, int, int, int, int, UINT);
static HWND (WINAPI *o_CreateWindowExA)(DWORD, LPCSTR, LPCSTR, DWORD, int, int, int, int, HWND, HMENU, HINSTANCE, LPVOID);
static BOOL (WINAPI *o_GetCursorPos)(POINT*);
static BOOL (WINAPI *o_SetCursorPos)(int, int);
static BOOL (WINAPI *o_ClipCursor)(const RECT*);
static BOOL (WINAPI *o_GetClientRect)(HWND, RECT*);
static BOOL (WINAPI *o_GetWindowRect)(HWND, RECT*);
static BOOL (WINAPI *o_ClientToScreen)(HWND, POINT*);
static BOOL (WINAPI *o_ScreenToClient)(HWND, POINT*);
static int  (WINAPI *o_GetSystemMetrics)(int);

static int view_w(void) { return g_view.right - g_view.left; }
static int view_h(void) { return g_view.bottom - g_view.top; }

static void read_desktop(void)
{
    if (g_dw) return;
    DEVMODEA dm; memset(&dm, 0, sizeof(dm)); dm.dmSize = sizeof(dm);
    if (EnumDisplaySettingsA(NULL, ENUM_CURRENT_SETTINGS, &dm)) { g_dw = dm.dmPelsWidth; g_dh = dm.dmPelsHeight; }
    if (g_dw <= 0 || g_dh <= 0) { g_dw = GetSystemMetrics(SM_CXSCREEN); g_dh = GetSystemMetrics(SM_CYSCREEN); }
    if (!g_vw) { g_vw = g_dw; g_vh = g_dh; }
    LOGF("desktop %dx%d", g_dw, g_dh);
}

/* picture area: as large as the desktop allows, aspect ratio kept, centred */
static int compose_wanted(int w, int h);
static void calc_view(void)
{
    read_desktop();
    int w = g_dh * g_vw / g_vh, h = g_dh;
    if (w > g_dw) { w = g_dw; h = g_dw * g_vh / g_vw; }
    if (cfg_menu_scale > 0 && compose_wanted(g_vw, g_vh)) {                           /* native-size menu: unscaled (or MenuScale) and never larger than the fit */
        int nw = g_vw * cfg_menu_scale / 100, nh = g_vh * cfg_menu_scale / 100;
        if (nw < w && nh <= h) { w = nw; h = nh; }
    }
    w &= ~1; h &= ~1;
    g_view.left = (g_dw - w) / 2; g_view.top = (g_dh - h) / 2;
    g_view.right = g_view.left + w; g_view.bottom = g_view.top + h;
}

static void clip_to_view(void)
{
    if (g_main && g_active && GetForegroundWindow() == g_main) o_ClipCursor(&g_view);
}

/* where the game window itself sits on the desktop */
static void win_rect(RECT* r)
{
    if (cfg_fullwin) { r->left = r->top = 0; r->right = g_dw; r->bottom = g_dh; }
    else *r = g_view;
}

static void apply_layout(const char* why)
{
    calc_view();
    if (!g_main) return;
    RECT wr; win_rect(&wr);
    o_SetWindowPos(g_main, NULL, wr.left, wr.top, wr.right - wr.left, wr.bottom - wr.top, SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOCOPYBITS);
    if (g_back) {
        int full = cfg_fullwin || (view_w() >= g_dw && view_h() >= g_dh);
        if (full || !g_active) ShowWindow(g_back, SW_HIDE);
        else o_SetWindowPos(g_back, g_main, 0, 0, g_dw, g_dh, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    }
    clip_to_view();
    LOGF("layout (%s): game %dx%d -> %d,%d %dx%d", why, g_vw, g_vh, g_view.left, g_view.top, view_w(), view_h());
}

/* real screen point -> the game's coordinates */
static void to_virtual(POINT* p)
{
    int w = view_w(), h = view_h();
    if (w <= 0 || h <= 0) return;
    int x = (p->x - g_view.left) * g_vw / w, y = (p->y - g_view.top) * g_vh / h;
    if (x < 0) x = 0;
    if (y < 0) y = 0;
    if (x > g_vw - 1) x = g_vw - 1;
    if (y > g_vh - 1) y = g_vh - 1;
    p->x = x; p->y = y;
}
static void to_real(POINT* p)
{
    p->x = g_view.left + (p->x * view_w() + g_vw / 2) / g_vw;
    p->y = g_view.top + (p->y * view_h() + g_vh / 2) / g_vh;
}

static LRESULT CALLBACK back_proc(HWND h, UINT m, WPARAM wp, LPARAM lp)
{
    if (m == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
    if (m == WM_ERASEBKGND) { RECT r; GetClientRect(h, &r); FillRect((HDC)wp, &r, (HBRUSH)GetStockObject(BLACK_BRUSH)); return 1; }
    return DefWindowProcA(h, m, wp, lp);
}

static LRESULT CALLBACK main_proc(HWND h, UINT m, WPARAM wp, LPARAM lp)
{
    if ((m >= WM_MOUSEFIRST && m <= WM_MBUTTONDBLCLK) || (m >= 0x020B && m <= 0x020D)) {
        /* client coordinates of the real window -> the game's resolution */
        int w = view_w(), hh = view_h();
        if (w > 0 && hh > 0) {
            RECT wr; win_rect(&wr);
            int x = ((short)LOWORD(lp) + wr.left - g_view.left) * g_vw / w, y = ((short)HIWORD(lp) + wr.top - g_view.top) * g_vh / hh;
            if (x < 0) x = 0;
            if (y < 0) y = 0;
            if (x > g_vw - 1) x = g_vw - 1;
            if (y > g_vh - 1) y = g_vh - 1;
            lp = MAKELPARAM(x, y);
        }
    } else if (m == WM_MOUSEWHEEL) {
        POINT p = { (short)LOWORD(lp), (short)HIWORD(lp) }; to_virtual(&p); lp = MAKELPARAM(p.x, p.y);
    } else if (m == WM_ACTIVATEAPP) {
        g_active = wp != 0;
        if (g_back) {
            int full = cfg_fullwin || (view_w() >= g_dw && view_h() >= g_dh);
            if (g_active && !full) o_SetWindowPos(g_back, g_main, 0, 0, g_dw, g_dh, SWP_NOACTIVATE | SWP_SHOWWINDOW);
            else ShowWindow(g_back, SW_HIDE);
        }
        if (g_active) clip_to_view(); else o_ClipCursor(NULL);
    } else if (m == WM_SETFOCUS || m == WM_ACTIVATE) {
        LRESULT r = CallWindowProcA(g_main_proc, h, m, wp, lp);
        if (m == WM_SETFOCUS || LOWORD(wp) != WA_INACTIVE) clip_to_view();
        return r;
    }
    return CallWindowProcA(g_main_proc, h, m, wp, lp);
}

/* dgVoodoo treats a full-screen device like the real thing: when the game loses the focus it minimises the window
   and reports a lost device, and the game then needs 10-15 seconds to come back. To avoid that, the messages that
   tell about the lost focus are kept away from the window procedure dgVoodoo puts in front of ours; the game itself
   still gets them. One procedure per "layer", because dgVoodoo may subclass the window again for every new device. */
#define TOP_MAX 8
static WNDPROC g_top_next[TOP_MAX];
static int g_top_n;
static LRESULT top_common(int k, HWND h, UINT m, WPARAM wp, LPARAM lp)
{
    if ((m == WM_ACTIVATEAPP && !wp) || (m == WM_ACTIVATE && LOWORD(wp) == WA_INACTIVE) || m == WM_KILLFOCUS)
        return main_proc(h, m, wp, lp);
    return CallWindowProcA(g_top_next[k], h, m, wp, lp);
}
#define TOP(k) static LRESULT CALLBACK top_proc##k(HWND h, UINT m, WPARAM wp, LPARAM lp) { return top_common(k, h, m, wp, lp); }
TOP(0) TOP(1) TOP(2) TOP(3) TOP(4) TOP(5) TOP(6) TOP(7)
static const WNDPROC g_top[TOP_MAX] = { top_proc0, top_proc1, top_proc2, top_proc3, top_proc4, top_proc5, top_proc6, top_proc7 };

static void guard_focus(void)
{
    if (!cfg_d3dfs || !g_main) return;
    WNDPROC cur = (WNDPROC)GetWindowLongA(g_main, GWL_WNDPROC);
    if (cur == main_proc) return;                               /* nobody in front of us */
    for (int i = 0; i < TOP_MAX; i++) if (cur == g_top[i]) return;
    if (g_top_n >= TOP_MAX) return;
    g_top_next[g_top_n] = cur;
    SetWindowLongA(g_main, GWL_WNDPROC, (LONG)g_top[g_top_n]);
    LOGF("focus guard %d in front of window procedure %08X", g_top_n, (unsigned)(DWORD_PTR)cur);
    g_top_n++;
}

static void adopt_main_window(HWND h)
{
    g_main = h;
    g_main_proc = (WNDPROC)SetWindowLongA(h, GWL_WNDPROC, (LONG)main_proc);
    WNDCLASSA wc; memset(&wc, 0, sizeof(wc));
    wc.lpfnWndProc = back_proc; wc.hInstance = GetModuleHandleA(NULL); wc.lpszClassName = "C2WidescreenFixBack";
    wc.hCursor = LoadCursorA(NULL, (LPCSTR)IDC_ARROW);
    RegisterClassA(&wc);
    g_back = o_CreateWindowExA(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, wc.lpszClassName, "", WS_POPUP, 0, 0, 16, 16, NULL, NULL, wc.hInstance, NULL);
    apply_layout("window created");
}

static HWND WINAPI h_CreateWindowExA(DWORD ex, LPCSTR cls, LPCSTR name, DWORD style, int x, int y, int w, int h, HWND parent, HMENU menu, HINSTANCE inst, LPVOID param)
{
    HWND r = o_CreateWindowExA(ex, cls, name, style, x, y, w, h, parent, menu, inst, param);
    int atom = ((DWORD_PTR)cls >> 16) == 0;
    LOGF("CreateWindowEx class=%s title=%s style=%08X ex=%08X pos=%d,%d size=%dx%d parent=%X -> %X",
         atom ? "(atom)" : cls, name ? name : "(null)", (unsigned)style, (unsigned)ex, x, y, w, h, (unsigned)(DWORD_PTR)parent, (unsigned)(DWORD_PTR)r);
    /* the game window: class CEW_KERNEL; its title is "GSC engine" in Napoleonic Wars and the name of the game in Battle for Europe */
    if (r && !g_main && !parent && !(style & WS_CHILD) && ((!atom && !lstrcmpA(cls, "CEW_KERNEL")) || (name && !lstrcmpA(name, "GSC engine")))) {
        read_desktop();
        if (w >= 320 && h >= 200 && w <= g_dw && h <= g_dh && x != CW_USEDEFAULT) { g_vw = w; g_vh = h; }
        adopt_main_window(r);
    }
    return r;
}

static LONG WINAPI h_ChangeDisplaySettingsA(DEVMODEA* dm, DWORD flags)
{
    read_desktop();
    if (!dm) { LOGF("ChangeDisplaySettings(restore) ignored"); return DISP_CHANGE_SUCCESSFUL; }
    int w = (dm->dmFields & DM_PELSWIDTH) ? (int)dm->dmPelsWidth : g_vw, h = (dm->dmFields & DM_PELSHEIGHT) ? (int)dm->dmPelsHeight : g_vh;
    LOGF("ChangeDisplaySettings %dx%d bpp=%d flags=%X -> not applied", w, h, (dm->dmFields & DM_BITSPERPEL) ? (int)dm->dmBitsPerPel : 0, (unsigned)flags);
    if (w < 320 || h < 200) return DISP_CHANGE_BADMODE;
    if (flags & CDS_TEST) return DISP_CHANGE_SUCCESSFUL;
    g_vw = w; g_vh = h;
    apply_layout("mode change");
    return DISP_CHANGE_SUCCESSFUL;
}

static BOOL WINAPI h_SetWindowPos(HWND h, HWND after, int x, int y, int cx, int cy, UINT flags)
{
    if (h && h == g_main) {
        DBG("SetWindowPos main %d,%d %dx%d flags=%X", x, y, cx, cy, flags);
        calc_view();
        RECT wr; win_rect(&wr);
        BOOL r = o_SetWindowPos(h, after, wr.left, wr.top, wr.right - wr.left, wr.bottom - wr.top, flags & ~(SWP_NOMOVE | SWP_NOSIZE));
        if (g_back && IsWindowVisible(g_back)) o_SetWindowPos(g_back, g_main, 0, 0, 0, 0, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE);
        return r;
    }
    return o_SetWindowPos(h, after, x, y, cx, cy, flags);
}

static BOOL WINAPI h_GetCursorPos(POINT* p)
{
    static unsigned calls;
    if (!(++calls & 31)) guard_focus();                         /* called every frame: a cheap place to re-check */
    BOOL r = o_GetCursorPos(p);
    if (r && g_main) to_virtual(p);
    return r;
}
static BOOL WINAPI h_SetCursorPos(int x, int y)
{
    if (!g_main) return o_SetCursorPos(x, y);
    if (GetForegroundWindow() != g_main) return TRUE;           /* another program is active: leave its cursor alone */
    POINT p = { x, y }; to_real(&p);
    DBG("SetCursorPos %d,%d -> %d,%d", x, y, (int)p.x, (int)p.y);
    return o_SetCursorPos(p.x, p.y);
}
static BOOL WINAPI h_ClipCursor(const RECT* r)
{
    if (!g_main) return o_ClipCursor(r);
    DBG("ClipCursor %s", r ? "rect" : "NULL");
    if (GetForegroundWindow() != g_main) return TRUE;           /* never confine the cursor of another program */
    if (!r) { if (g_active && GetForegroundWindow() == g_main) return o_ClipCursor(&g_view); return o_ClipCursor(NULL); }
    POINT a = { r->left, r->top }, b = { r->right, r->bottom }; to_real(&a); to_real(&b);
    RECT c = { a.x, a.y, b.x, b.y };
    return o_ClipCursor(&c);
}
static BOOL WINAPI h_GetClientRect(HWND h, RECT* r)
{
    if (h && h == g_main && r) { r->left = r->top = 0; r->right = g_vw; r->bottom = g_vh; return TRUE; }
    return o_GetClientRect(h, r);
}
static BOOL WINAPI h_GetWindowRect(HWND h, RECT* r)
{
    if (h && h == g_main && r) { r->left = r->top = 0; r->right = g_vw; r->bottom = g_vh; return TRUE; }
    return o_GetWindowRect(h, r);
}
static BOOL WINAPI h_ClientToScreen(HWND h, POINT* p) { if (h && h == g_main) return TRUE; return o_ClientToScreen(h, p); }
static BOOL WINAPI h_ScreenToClient(HWND h, POINT* p) { if (h && h == g_main) return TRUE; return o_ScreenToClient(h, p); }
static int WINAPI h_GetSystemMetrics(int i)
{
    if (g_main && i == SM_CXSCREEN) return g_vw;
    if (g_main && i == SM_CYSCREEN) return g_vh;
    return o_GetSystemMetrics(i);
}

static void install_display_layer(void)
{
    static const struct { const char* name; void* fn; void** orig; int needed; } H[] = {
        { "ChangeDisplaySettingsA", h_ChangeDisplaySettingsA, (void**)&o_ChangeDisplaySettingsA, 1 },
        { "CreateWindowExA", h_CreateWindowExA, (void**)&o_CreateWindowExA, 1 },
        { "SetWindowPos", h_SetWindowPos, (void**)&o_SetWindowPos, 0 },
        { "GetCursorPos", h_GetCursorPos, (void**)&o_GetCursorPos, 0 },
        { "SetCursorPos", h_SetCursorPos, (void**)&o_SetCursorPos, 0 },
        { "ClipCursor", h_ClipCursor, (void**)&o_ClipCursor, 0 },
        { "GetClientRect", h_GetClientRect, (void**)&o_GetClientRect, 0 },
        { "GetWindowRect", h_GetWindowRect, (void**)&o_GetWindowRect, 0 },
        { "ClientToScreen", h_ClientToScreen, (void**)&o_ClientToScreen, 0 },
        { "ScreenToClient", h_ScreenToClient, (void**)&o_ScreenToClient, 0 },
        { "GetSystemMetrics", h_GetSystemMetrics, (void**)&o_GetSystemMetrics, 0 },
    };
    /* defaults, so that every o_ pointer is callable even if the exe does not import the function */
    o_ChangeDisplaySettingsA = ChangeDisplaySettingsA; o_SetWindowPos = SetWindowPos; o_CreateWindowExA = CreateWindowExA;
    o_GetCursorPos = GetCursorPos; o_SetCursorPos = SetCursorPos; o_ClipCursor = ClipCursor; o_GetClientRect = GetClientRect;
    o_GetWindowRect = GetWindowRect; o_ClientToScreen = ClientToScreen; o_ScreenToClient = ScreenToClient; o_GetSystemMetrics = GetSystemMetrics;

    char missing[200]; missing[0] = 0; int n = 0;
    for (int i = 0; i < (int)(sizeof(H) / sizeof(H[0])); i++) {
        void* prev = hook_import("USER32.dll", H[i].name, H[i].fn);
        if (prev) { *H[i].orig = prev; n++; }
        else if (lstrlenA(missing) + lstrlenA(H[i].name) + 2 < (int)sizeof(missing)) { lstrcatA(missing, " "); lstrcatA(missing, H[i].name); }
    }
    LOGF("display layer: %d functions hooked%s%s", n, missing[0] ? ", not imported by the game:" : "", missing);
}

/* ================================================================== Direct3D 8 presentation */
/* The game creates its device in windowed mode, and a windowed back buffer is stretched to the window with a
   plain bilinear filter - the 1024x768 menus look soft. With SharpScaling=1 the device is created as a
   full-screen one instead; dgVoodoo (FullscreenAttributes = fake, ScalingMode = stretched_ar) then scales the
   picture itself with its resampling filter and never touches the display mode. */
typedef struct {
    UINT bbw, bbh, fmt, count, ms, swap; HWND wnd; BOOL windowed; BOOL ds; UINT dsfmt; DWORD flags; UINT hz, interval;
} PPARAMS;
static void* (WINAPI *o_Direct3DCreate8)(UINT);
static HRESULT (WINAPI *o_CreateDevice)(void*, UINT, UINT, HWND, DWORD, PPARAMS*, void**);
static HRESULT (WINAPI *o_Reset)(void*, PPARAMS*);

static void patch_slot(void* obj, int idx, void* fn, void** orig)
{
    void** vt = *(void***)obj;
    DWORD old;
    if (vt[idx] == fn || !VirtualProtect(&vt[idx], sizeof(void*), PAGE_READWRITE, &old)) return;
    *orig = vt[idx]; vt[idx] = fn;
    VirtualProtect(&vt[idx], sizeof(void*), old, &old);
}

/* ------------------------------------------------------------------ native-size menus (MenuNative=1)
   The menus, videos and loading screens are drawn by the game for 1024x768 and cannot be laid out for anything else.
   Instead of scaling that picture up, the device gets a back buffer of the size of the desktop, the game renders
   into an off-screen 1024x768 target, and right before every Present the frame is put into the middle of the back
   buffer pixel for pixel (or enlarged by MenuScale) on top of a backdrop. The game still believes in 1024x768. */
#define VT(obj, i) ((*(void***)(obj))[i])
typedef struct { float x, y, z, rhw; DWORD color; float u, v; } CVERT;

static void* g_cdev;                /* the device whose frames are composed */
static void* g_ctex; static void* g_csurf;
#define NBLUR 7
static void* g_btex[NBLUR]; static void* g_bsurf[NBLUR];   /* small targets for the blurred backdrop */
static int g_bw[NBLUR], g_bh[NBLUR];
static DWORD g_csb;                 /* state block for saving the game's render states */
static int g_cw, g_ch;              /* size the game renders in */
static int g_cpending;              /* the device being created needs composing */
static int g_crefs;                 /* device references held by our objects */
static int g_cframes; static unsigned g_cframes2;
static HRESULT (WINAPI *o_Present)(void*, const RECT*, const RECT*, HWND, void*);
static ULONG (WINAPI *o_DevRelease)(void*);
static ULONG (WINAPI *o_DevAddRef)(void*);

static int compose_wanted(int w, int h)
{
    read_desktop();
    return cfg_menu_native && cfg_d3dfs && w == 1024 && h == 768 && g_dw >= w && g_dh >= h && (g_dw > w || g_dh > h);
}

static ULONG com_release(void* o) { return ((ULONG (WINAPI*)(void*))VT(o, 2))(o); }
static ULONG dev_refs(void* dev) { o_DevAddRef(dev); return o_DevRelease(dev); }

/* ---- pictures for the area around the menu: C2WidescreenFix.art\<name>.bmp (24-bit, ideally the size of the desktop)
   with <name>.key.bmp, a 64x48 thumbnail of the game screen the picture belongs to. Every few frames the blurred
   64x48 copy of the current frame is compared with the thumbnails and the picture of the closest one is shown;
   a screen that has a thumbnail but no picture of its own gets _common.bmp; other screens get the blurred backdrop.
   Pure magenta in a thumbnail = not compared: for screens whose middle changes with the state of the game (the
   strategic map of Battle for Europe) only the parts the game never draws over are compared. */
#define KEY_W 64
#define KEY_H 48
#define MAX_ART 32
#define ART_TILE 2048
#define MAX_TILES 12
typedef struct { char name[64]; unsigned sum, n; BYTE key[KEY_W * KEY_H * 3]; } ART;   /* n = pixels compared, sum over them */
#define KEY_SKIP(k) ((k)[0] == 255 && (k)[1] == 0 && (k)[2] == 255)
static ART g_art[MAX_ART]; static int g_nart = -1;         /* -1 = folder not read yet */
static int g_art_cur = -1, g_art_cand = -1, g_art_votes;
static void* g_keysurf;                                    /* system-memory copy of the 64x48 frame */
static void* g_atex[MAX_TILES]; static int g_ax[MAX_TILES], g_ay[MAX_TILES], g_atw[MAX_TILES], g_ath[MAX_TILES];
static int g_ntiles, g_aw, g_ah, g_arefs;
static int g_art_common;                                   /* the loaded picture is _common.bmp */

static int g_bmp_bpp;                                      /* bits per pixel of the picture load_bmp returned last */
static BYTE* load_bmp(const char* path, int* w, int* h, int* stride, int* topdown, void** block)
{
    HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return NULL;
    DWORD size = GetFileSize(f, NULL), got = 0;
    BYTE* b = (size > 54 && size < 0x10000000) ? (BYTE*)VirtualAlloc(NULL, size, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE) : NULL;
    if (b && (!ReadFile(f, b, size, &got, NULL) || got != size)) { VirtualFree(b, 0, MEM_RELEASE); b = NULL; }
    CloseHandle(f);
    if (!b) return NULL;
    DWORD off = *(DWORD*)(b + 10); int bw = *(int*)(b + 18), bh = *(int*)(b + 22);
    int td = bh < 0; if (td) bh = -bh;
    int bpp = *(WORD*)(b + 28);
    int st = (bw * (bpp / 8) + 3) & ~3;
    if (b[0] != 'B' || b[1] != 'M' || (bpp != 24 && bpp != 32) || *(DWORD*)(b + 30) != 0 || bw <= 0 || bh <= 0 || bw > 16384 || bh > 16384 ||
        off >= size || (DWORD)st * (DWORD)bh > size - off) { VirtualFree(b, 0, MEM_RELEASE); return NULL; }
    *w = bw; *h = bh; *stride = st; *topdown = td; *block = b; g_bmp_bpp = bpp;
    return b + off;
}

static void art_scan(void)
{
    char mask[MAX_PATH], path[MAX_PATH]; WIN32_FIND_DATAA fd;
    g_nart = 0;
    if (!game_path(mask, "C2WidescreenFix.art\\*.key.bmp")) return;
    HANDLE h = FindFirstFileA(mask, &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        int n = lstrlenA(fd.cFileName) - 8;                     /* without ".key.bmp" */
        if (n <= 0 || n >= 64 || g_nart >= MAX_ART) continue;
        char rel[MAX_PATH]; wsprintfA(rel, "C2WidescreenFix.art\\%s", fd.cFileName);
        if (!game_path(path, rel)) continue;
        int w, hh, st, td; void* blk;
        BYTE* px = load_bmp(path, &w, &hh, &st, &td, &blk);
        if (!px) continue;
        if (w == KEY_W && hh == KEY_H && g_bmp_bpp == 24) {
            ART* a = &g_art[g_nart++];
            memcpy(a->name, fd.cFileName, n); a->name[n] = 0;
            for (int y = 0; y < KEY_H; y++) memcpy(a->key + y * KEY_W * 3, px + (td ? y : KEY_H - 1 - y) * st, KEY_W * 3);
            a->sum = 0; a->n = 0;
            for (int i = 0; i < KEY_W * KEY_H; i++) { const BYTE* k = a->key + i * 3; if (KEY_SKIP(k)) continue; a->n++; a->sum += k[0] + k[1] + k[2]; }
            if (a->n < 64) g_nart--;                                /* nothing to recognise the screen by */
        }
        VirtualFree(blk, 0, MEM_RELEASE);
    } while (FindNextFileA(h, &fd));
    FindClose(h);
    LOGF("native menu: %d picture(s) for the area around the menu", g_nart);
}

/* ---- the menu straight on the picture.  For a screen that has <name>.mask.bmp (1024x768, white = interface elements
   of the menu background) and <name>.ref.bmp (the background the game was given, see "menu backgrounds from our
   folder": its painting is the part of the picture that lies behind the menu), the game frame is drawn only where it
   matters: on the interface elements and wherever the frame differs from that background, i.e. where the game has
   drawn something of its own - text, buttons, lists, message boxes. Everywhere else the picture itself shows through,
   in full sharpness. The alpha mask is rebuilt from the current frame, so nothing the game draws can get lost. */
#define MASK_T 1024
static void* g_mtex;                                       /* A8R8G8B8, alpha = where the game frame is shown */
static void* g_fullsurf;                                   /* system-memory copy of the frame */
static void* g_ref_blk; static BYTE* g_ref; static int g_ref_stride, g_ref_td;
static BYTE* g_matte;
static int g_mask_ok, g_mask_fresh;
static unsigned g_mask_n; static LONGLONG g_mask_ticks;

static int g_dim_on;
static int g_mrefs;                                        /* device references held by the mask texture */
static void mask_unload(void)
{
    if (g_mtex) { com_release(g_mtex); g_mtex = NULL; }
    if (g_ref_blk) { VirtualFree(g_ref_blk, 0, MEM_RELEASE); g_ref_blk = NULL; g_ref = NULL; }
    g_mask_ok = g_mask_fresh = 0; g_dim_on = 0; g_mrefs = 0;
}

static void mask_load(void* dev, const char* name)
{
    char rel[MAX_PATH], path[MAX_PATH]; int w, h, st, td; void* blk;
    if (!g_fullsurf || g_cw != 1024 || g_ch != 768) return;
    wsprintfA(rel, "C2WidescreenFix.art\\%s.mask.bmp", name);
    BYTE* px = game_path(path, rel) ? load_bmp(path, &w, &h, &st, &td, &blk) : NULL;
    if (!px) return;
    int ok = (w == 1024 && h == 768 && g_bmp_bpp == 24);
    if (ok && !g_matte) g_matte = (BYTE*)VirtualAlloc(NULL, 1024 * 768, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (ok && g_matte)
        for (int y = 0; y < 768; y++) { const BYTE* s = px + (td ? y : 767 - y) * st; BYTE* d = g_matte + y * 1024; for (int x = 0; x < 1024; x++) d[x] = s[x * 3]; }
    VirtualFree(blk, 0, MEM_RELEASE);
    if (!ok || !g_matte) return;
    wsprintfA(rel, "C2WidescreenFix.art\\%s.ref.bmp", name);
    g_ref = game_path(path, rel) ? load_bmp(path, &w, &h, &g_ref_stride, &g_ref_td, &g_ref_blk) : NULL;
    if (!g_ref) { g_ref_blk = NULL; return; }
    if (w != 1024 || h != 768 || g_bmp_bpp != 24 ||
        ((HRESULT (WINAPI*)(void*, UINT, UINT, UINT, DWORD, UINT, UINT, void**))VT(dev, 20))(dev, MASK_T, MASK_T, 1, 0, 21 /* A8R8G8B8 */, 1, &g_mtex) || !g_mtex) {
        mask_unload(); return;
    }
    g_mask_ok = 1; g_mask_n = 0; g_mask_ticks = 0;
}

/* A message box makes the game darken its whole frame. That is recognised here (frame = background * k + c in the
   parts of the painting a message box never covers), so that the same darkening can be put on the whole desktop -
   picture and menu frame included - and the comparison with the background keeps working under it. */
static int g_dim_on; static int g_dim_k[3], g_dim_c[3];    /* per channel (B, G, R): frame = background * k / 256 + c */

static void dim_estimate(const BYTE* fbits, int fpitch)
{
    float n = 0, sx[3] = { 0, 0, 0 }, sy[3] = { 0, 0, 0 }, sxx[3] = { 0, 0, 0 }, sxy[3] = { 0, 0, 0 };
    int k[3], c[3];
    g_dim_on = 0;
    for (int pass = 0; pass < 2; pass++) {                      /* a band under the top bar and a strip at the left edge */
        int y0 = pass ? 180 : 92, y1 = pass ? 700 : 172, x1 = pass ? 140 : 1020;
        for (int y = y0; y < y1; y += 3) {
            const BYTE* p = fbits + y * fpitch; const BYTE* q = g_ref + (g_ref_td ? y : 767 - y) * g_ref_stride; const BYTE* m = g_matte + y * 1024;
            for (int x = 4; x < x1; x += 5) {
                if (m[x] > 8) continue;
                n += 1;
                for (int ch = 0; ch < 3; ch++) { float a = q[x * 3 + ch], b = p[x * 4 + ch]; sx[ch] += a; sy[ch] += b; sxx[ch] += a * a; sxy[ch] += a * b; }
            }
        }
    }
    if (n < 500) return;
    int plain = 1;
    for (int ch = 0; ch < 3; ch++) {
        float den = n * sxx[ch] - sx[ch] * sx[ch];
        if (den < n * n * 4) return;                            /* a flat background tells nothing */
        float kk = (n * sxy[ch] - sx[ch] * sy[ch]) / den, cc = (sy[ch] - kk * sx[ch]) / n;
        if (kk < 0 || kk > 1.1f) return;
        k[ch] = (int)(kk * 256 + 0.5f); c[ch] = (int)(cc + (cc < 0 ? -0.5f : 0.5f));
        if (k[ch] < 236 || c[ch] > 6 || c[ch] < -6) plain = 0;
    }
    if (plain) return;
    { static int said; if (cfg_debug && said < 6) { said++; DBG("dim: n=%d k=%d,%d,%d c=%d,%d,%d", (int)n, k[0], k[1], k[2], c[0], c[1], c[2]); } }
    /* is it really a uniform darkening? */
    unsigned res = 0, cnt = 0;
    for (int y = 92; y < 172; y += 3) {
        const BYTE* p = fbits + y * fpitch; const BYTE* q = g_ref + (g_ref_td ? y : 767 - y) * g_ref_stride; const BYTE* m = g_matte + y * 1024;
        for (int x = 4; x < 1020; x += 5) {
            if (m[x] > 8) continue;
            for (int ch = 0; ch < 3; ch++) { int d = p[x * 4 + ch] - (((q[x * 3 + ch] * k[ch]) >> 8) + c[ch]); res += d < 0 ? -d : d; cnt++; }
        }
    }
    { static int said; if (cfg_debug && said < 6) { said++; DBG("dim: residual %u", cnt ? res / cnt : 0); } }
    if (!cnt || res / cnt > 10) return;
    for (int ch = 0; ch < 3; ch++) { g_dim_k[ch] = k[ch] > 256 ? 256 : k[ch]; g_dim_c[ch] = c[ch]; }
    g_dim_on = 1;
}

static void mask_update(void* dev)
{
    struct { int pitch; BYTE* bits; } fr, mk;
    LARGE_INTEGER t0, t1; QueryPerformanceCounter(&t0);
    if (((HRESULT (WINAPI*)(void*, void*, const RECT*, UINT, void*, const POINT*))VT(dev, 28))(dev, g_csurf, NULL, 0, g_fullsurf, NULL)) return;
    if (((HRESULT (WINAPI*)(void*, void*, const RECT*, DWORD))VT(g_fullsurf, 9))(g_fullsurf, &fr, NULL, 0x10)) return;
    if (((HRESULT (WINAPI*)(void*, UINT, void*, const RECT*, DWORD))VT(g_mtex, 16))(g_mtex, 0, &mk, NULL, 0)) { ((HRESULT (WINAPI*)(void*))VT(g_fullsurf, 10))(g_fullsurf); return; }
    dim_estimate(fr.bits, fr.pitch);
    int prev = -1; unsigned differ = 0;
    for (int r = 0; r < MASK_T; r++) {
        int y = r * 768 / MASK_T;
        DWORD* d = (DWORD*)(mk.bits + r * mk.pitch);
        if (y == prev) { memcpy(d, (BYTE*)d - mk.pitch, MASK_T * 4); continue; }     /* the texture is taller than the frame */
        prev = y;
        const BYTE* p = fr.bits + y * fr.pitch;
        const BYTE* q = g_ref + (g_ref_td ? y : 767 - y) * g_ref_stride;
        const BYTE* m = g_matte + y * 1024;
        for (int x = 0; x < 1024; x++, p += 4, q += 3) {
            int e0 = q[0], e1 = q[1], e2 = q[2];
            if (g_dim_on) { e0 = ((e0 * g_dim_k[0]) >> 8) + g_dim_c[0]; e1 = ((e1 * g_dim_k[1]) >> 8) + g_dim_c[1]; e2 = ((e2 * g_dim_k[2]) >> 8) + g_dim_c[2]; }
            int d0 = p[0] - e0, d1 = p[1] - e1, d2 = p[2] - e2;
            int sum = (d0 < 0 ? -d0 : d0) + (d1 < 0 ? -d1 : d1) + (d2 < 0 ? -d2 : d2);
            /* the outermost pixels of the background come out of the game's texture filter a little off */
            int tol = (x < 2 || x > 1021 || y < 2 || y > 765) ? cfg_mask_tol * 4 : cfg_mask_tol;
            int a = sum <= tol ? 0 : (sum - tol) * 6;
            if (a > 255) a = 255;
            if (a && m[x] < 16) differ++;
            if (m[x] > a) a = m[x];
            d[x] = ((DWORD)a << 24) | 0x00FFFFFF;
        }
    }
    ((HRESULT (WINAPI*)(void*, UINT))VT(g_mtex, 17))(g_mtex, 0);
    ((HRESULT (WINAPI*)(void*))VT(g_fullsurf, 10))(g_fullsurf);
    g_mask_fresh = 1;
    QueryPerformanceCounter(&t1); g_mask_ticks += t1.QuadPart - t0.QuadPart;
    if (++g_mask_n == 60 && cfg_debug) {
        LARGE_INTEGER f; QueryPerformanceFrequency(&f);
        DBG("mask: %u painting pixels differ from the background, %u microseconds per update", differ, (unsigned)(g_mask_ticks * 1000000 / f.QuadPart / 60));
    }
}

static void art_unload(void)
{
    mask_unload();
    for (int i = 0; i < g_ntiles; i++) if (g_atex[i]) { com_release(g_atex[i]); g_atex[i] = NULL; }
    g_ntiles = 0; g_arefs = 0; g_art_common = 0;
}

/* cuts a picture into textures of ART_TILE x ART_TILE; 32-bit pictures keep their alpha channel */
static int make_tiles(void* dev, const BYTE* px, int w, int h, int st, int td, int bpp, void** tex, int* ax, int* ay, int* atw, int* ath)
{
    int n = 0, bytes = bpp / 8;
    for (int ty = 0; ty < h; ty += ART_TILE) for (int tx = 0; tx < w; tx += ART_TILE) {
        if (n >= MAX_TILES) break;
        int tw = w - tx < ART_TILE ? w - tx : ART_TILE, th = h - ty < ART_TILE ? h - ty : ART_TILE;
        void* t = NULL; struct { int pitch; BYTE* bits; } lr;
        if (((HRESULT (WINAPI*)(void*, UINT, UINT, UINT, DWORD, UINT, UINT, void**))VT(dev, 20))(dev, ART_TILE, ART_TILE, 1, 0, bpp == 32 ? 21 : 22, 1 /* managed */, &t) || !t) break;
        if (!((HRESULT (WINAPI*)(void*, UINT, void*, const RECT*, DWORD))VT(t, 16))(t, 0, &lr, NULL, 0)) {
            for (int y = 0; y < th; y++) {
                const BYTE* s = px + (td ? ty + y : h - 1 - (ty + y)) * st + tx * bytes;
                DWORD* d = (DWORD*)(lr.bits + y * lr.pitch);
                if (bpp == 32) memcpy(d, s, tw * 4);
                else for (int x = 0; x < tw; x++, s += 3) d[x] = 0xFF000000 | (s[2] << 16) | (s[1] << 8) | s[0];
                if (tw < ART_TILE) d[tw] = d[tw - 1];           /* one more column / row, so that filtering finds no garbage */
            }
            if (th < ART_TILE) memcpy(lr.bits + th * lr.pitch, lr.bits + (th - 1) * lr.pitch, (tw < ART_TILE ? tw + 1 : tw) * 4);
            ((HRESULT (WINAPI*)(void*, UINT))VT(t, 17))(t, 0);
        }
        tex[n] = t; ax[n] = tx; ay[n] = ty; atw[n] = tw; ath[n] = th; n++;
    }
    return n;
}

/* ---- the frame of the menu at the edges of the monitor.  <name>.frame.txt names a frame picture (frame_<kind>.bmp,
   32-bit with alpha, made by the installer in the size of the monitor): the bars, the portrait medallion and the corner
   ornaments of the menu, redrawn for a wide screen. It is drawn over the picture and under the game frame, which
   then only contributes the panel in the middle and whatever the game draws itself. Screens of the same style share
   one frame picture, so it stays loaded when the screen changes. */
static void* g_ftex[MAX_TILES]; static int g_fx[MAX_TILES], g_fy[MAX_TILES], g_ftw[MAX_TILES], g_fth[MAX_TILES];
static int g_fntiles, g_fw, g_fh, g_frefs, g_frame_on;
static char g_fkind[32];

static void frame_unload(void)
{
    for (int i = 0; i < g_fntiles; i++) if (g_ftex[i]) { com_release(g_ftex[i]); g_ftex[i] = NULL; }
    g_fntiles = 0; g_frefs = 0; g_frame_on = 0; g_fkind[0] = 0;
}

static void frame_select(void* dev, const char* name)
{
    char rel[MAX_PATH], path[MAX_PATH], kind[32]; DWORD got = 0; int w, h, st, td; void* blk;
    g_frame_on = 0;
    if (!cfg_menu_frame) return;
    wsprintfA(rel, "C2WidescreenFix.art\\%s.frame.txt", name);
    if (!game_path(path, rel)) return;
    HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    if (!ReadFile(f, kind, sizeof(kind) - 1, &got, NULL)) got = 0;
    CloseHandle(f);
    int n = 0;
    while (n < (int)got && ((kind[n] >= 'a' && kind[n] <= 'z') || (kind[n] >= '0' && kind[n] <= '9') || kind[n] == '_')) n++;
    kind[n] = 0;
    if (!n) return;
    if (g_fntiles && !lstrcmpA(kind, g_fkind)) { g_frame_on = 1; return; }
    frame_unload();
    wsprintfA(rel, "C2WidescreenFix.art\\frame_%s.bmp", kind);
    BYTE* px = game_path(path, rel) ? load_bmp(path, &w, &h, &st, &td, &blk) : NULL;
    if (!px) return;
    if (g_bmp_bpp == 32) {
        ULONG before = dev_refs(dev);
        g_fntiles = make_tiles(dev, px, w, h, st, td, 32, g_ftex, g_fx, g_fy, g_ftw, g_fth);
        g_frefs = (int)(dev_refs(dev) - before);
        g_fw = w; g_fh = h; lstrcpyA(g_fkind, kind); g_frame_on = g_fntiles > 0;
        DBG("native menu: frame %s %dx%d", rel, w, h);
    }
    VirtualFree(blk, 0, MEM_RELEASE);
}

static void art_load(void* dev, int idx)
{
    char rel[MAX_PATH], path[MAX_PATH]; int w, h, st, td; void* blk; int common = 0;
    if (idx < 0) { art_unload(); g_frame_on = 0; return; }
    wsprintfA(rel, "C2WidescreenFix.art\\%s.bmp", g_art[idx].name);
    if (!game_path(path, rel) || GetFileAttributesA(path) == INVALID_FILE_ATTRIBUTES) {
        common = 1;
        if (g_art_common && g_ntiles) {                         /* the shared picture is already on screen */
            mask_unload();
            if (cfg_menu_onpic) { ULONG b0 = dev_refs(dev); mask_load(dev, g_art[idx].name); g_mrefs = g_mtex ? (int)(dev_refs(dev) - b0) : 0; }
            frame_select(dev, g_art[idx].name);
            return;
        }
        lstrcpyA(rel, "C2WidescreenFix.art\\_common.bmp");
    }
    art_unload();
    BYTE* px = game_path(path, rel) ? load_bmp(path, &w, &h, &st, &td, &blk) : NULL;
    if (!px) { LOGF("native menu: cannot read %s (24-bit BMP expected)", rel); g_art[idx].name[0] = 0; return; }
    ULONG before = dev_refs(dev);
    g_aw = w; g_ah = h;
    g_ntiles = make_tiles(dev, px, w, h, st, td, g_bmp_bpp, g_atex, g_ax, g_ay, g_atw, g_ath);
    VirtualFree(blk, 0, MEM_RELEASE);
    g_arefs = (int)(dev_refs(dev) - before);
    g_art_common = common;
    if (cfg_menu_onpic) { ULONG b0 = dev_refs(dev); mask_load(dev, g_art[idx].name); g_mrefs = g_mtex ? (int)(dev_refs(dev) - b0) : 0; }
    frame_select(dev, g_art[idx].name);
    DBG("native menu: picture %s %dx%d for %s", rel, w, h, g_art[idx].name);
}

/* which screen is on?  src = the 64x48 render target with the shrunken frame */
static void art_match(void* dev, void* src)
{
    struct { int pitch; BYTE* bits; } lr;
    if (!g_keysurf || g_nart <= 0) return;
    if (((HRESULT (WINAPI*)(void*, void*, const RECT*, UINT, void*, const POINT*))VT(dev, 28))(dev, src, NULL, 0, g_keysurf, NULL)) return;
    if (((HRESULT (WINAPI*)(void*, void*, const RECT*, DWORD))VT(g_keysurf, 9))(g_keysurf, &lr, NULL, 0x10)) return;
    unsigned fsum = 0;
    for (int y = 0; y < KEY_H; y++) { const BYTE* p = lr.bits + y * lr.pitch; for (int x = 0; x < KEY_W; x++, p += 4) fsum += p[0] + p[1] + p[2]; }
    int best = -1; unsigned bestsum = 0xFFFFFFFF, second = 0xFFFFFFFF;
    for (int i = 0; i < g_nart; i++) {
        if (!g_art[i].name[0]) continue;
        int part = g_art[i].n < KEY_W * KEY_H;                  /* only some pixels of this thumbnail are compared */
        unsigned fs = fsum;
        if (part) {
            fs = 0; const BYTE* k = g_art[i].key;
            for (int y = 0; y < KEY_H; y++) { const BYTE* p = lr.bits + y * lr.pitch; for (int x = 0; x < KEY_W; x++, p += 4, k += 3) if (!KEY_SKIP(k)) fs += p[0] + p[1] + p[2]; }
        }
        /* as it is, and - for screens the game shows darkened - with the brightness of the thumbnail brought to that of the frame */
        unsigned r = g_art[i].sum ? fs / (g_art[i].sum >> 8 ? g_art[i].sum >> 8 : 1) : 256, sum = 0xFFFFFFFF;
        for (int pass = 0; pass < 2; pass++) {
            if (pass && (r < 90 || r > 245)) break;
            unsigned m = pass ? r : 256, s2 = 0;
            const BYTE* k = g_art[i].key;
            for (int y = 0; y < KEY_H; y++) {
                const BYTE* p = lr.bits + y * lr.pitch;
                for (int x = 0; x < KEY_W; x++, p += 4, k += 3) {
                    if (part && KEY_SKIP(k)) continue;
                    int d0 = p[0] - (int)((k[0] * m) >> 8), d1 = p[1] - (int)((k[1] * m) >> 8), d2 = p[2] - (int)((k[2] * m) >> 8);
                    s2 += (d0 < 0 ? -d0 : d0) + (d1 < 0 ? -d1 : d1) + (d2 < 0 ? -d2 : d2);
                }
            }
            if (s2 < sum) sum = s2;
        }
        if (part) sum = sum / g_art[i].n * (KEY_W * KEY_H) + sum % g_art[i].n * (KEY_W * KEY_H) / g_art[i].n;   /* per pixel, like the others */
        if (sum < bestsum) { second = bestsum; bestsum = sum; best = i; } else if (sum < second) second = sum;
    }
    ((HRESULT (WINAPI*)(void*))VT(g_keysurf, 10))(g_keysurf);
    unsigned avg = best < 0 ? 255 : bestsum / (KEY_W * KEY_H * 3), avg2 = second == 0xFFFFFFFF ? 255 : second / (KEY_W * KEY_H * 3);
    /* a close match, or a fair one that is far better than any other (screens with large boxes drawn over the background);
       no match at all = not a menu screen; in between (fades): keep what is shown */
    int want = (avg <= 32 || (avg <= 52 && avg2 >= avg + 14)) ? best : (avg >= 60 ? -1 : g_art_cur);
    { static unsigned calls; if (cfg_debug && !(calls++ % 40)) DBG("match: %s %u, next %u (shown: %s)", best < 0 ? "-" : g_art[best].name, avg, avg2, g_art_cur < 0 ? "none" : g_art[g_art_cur].name); }
    if (want == g_art_cur) { g_art_votes = 0; return; }
    if (want != g_art_cand) { g_art_cand = want; g_art_votes = 0; }
    if (++g_art_votes < 2) return;
    DBG("picture: %s (difference %u, next %u)", want < 0 ? "none" : g_art[want].name, avg, avg2);
    g_art_cur = want; g_art_votes = 0;
    art_load(dev, want);
}

static void compose_cleanup(void* dev)
{
    art_unload(); frame_unload(); g_art_cur = g_art_cand = -1;
    if (g_keysurf) { com_release(g_keysurf); g_keysurf = NULL; }
    if (g_fullsurf) { com_release(g_fullsurf); g_fullsurf = NULL; }
    if (g_csb) { ((HRESULT (WINAPI*)(void*, DWORD))VT(dev, 56))(dev, g_csb); g_csb = 0; }
    if (g_csurf) { com_release(g_csurf); g_csurf = NULL; }
    if (g_ctex) { com_release(g_ctex); g_ctex = NULL; }
    for (int i = 0; i < NBLUR; i++) {
        if (g_bsurf[i]) { com_release(g_bsurf[i]); g_bsurf[i] = NULL; }
        if (g_btex[i]) { com_release(g_btex[i]); g_btex[i] = NULL; }
    }
}

static void compose_setup(void* dev, UINT fmt)
{
    ULONG before = dev_refs(dev);
    void* ds = NULL;
    HRESULT r = ((HRESULT (WINAPI*)(void*, UINT, UINT, UINT, DWORD, UINT, UINT, void**))VT(dev, 20))(dev, g_cw, g_ch, 1, 1 /* render target */, fmt, 0, &g_ctex);
    if (!r) r = ((HRESULT (WINAPI*)(void*, UINT, void**))VT(g_ctex, 15))(g_ctex, 0, &g_csurf);
    {   /* halve five times, then double twice: a wide, smooth blur for next to nothing */
        static const int shift[NBLUR] = { 1, 2, 3, 4, 5, 4, 3 };
        for (int i = 0; i < NBLUR && !r; i++) {
            g_bw[i] = g_cw >> shift[i]; g_bh[i] = g_ch >> shift[i];
            r = ((HRESULT (WINAPI*)(void*, UINT, UINT, UINT, DWORD, UINT, UINT, void**))VT(dev, 20))(dev, g_bw[i], g_bh[i], 1, 1, fmt, 0, &g_btex[i]);
            if (!r) r = ((HRESULT (WINAPI*)(void*, UINT, void**))VT(g_btex[i], 15))(g_btex[i], 0, &g_bsurf[i]);
        }
    }
    if (!r) {
        ((HRESULT (WINAPI*)(void*, void**))VT(dev, 33))(dev, &ds);                     /* the device's own depth buffer (larger is fine) */
        r = ((HRESULT (WINAPI*)(void*, void*, void*))VT(dev, 31))(dev, g_csurf, ds);
        if (ds) com_release(ds);
    }
    if (!r) r = ((HRESULT (WINAPI*)(void*, UINT, DWORD*))VT(dev, 57))(dev, 1 /* D3DSBT_ALL */, &g_csb);
    if (g_nart < 0) art_scan();
    if (!r && g_nart > 0 && g_cw == KEY_W * 16 && g_ch == KEY_H * 16)
    {
        ((HRESULT (WINAPI*)(void*, UINT, UINT, UINT, void**))VT(dev, 27))(dev, KEY_W, KEY_H, fmt, &g_keysurf);   /* optional */
        if (cfg_menu_onpic) ((HRESULT (WINAPI*)(void*, UINT, UINT, UINT, void**))VT(dev, 27))(dev, g_cw, g_ch, fmt, &g_fullsurf);
    }
    if (r) { LOGF("native menu: setup failed %08X - the picture stays in the corner", (unsigned)r); compose_cleanup(dev); return; }
    g_crefs = (int)(dev_refs(dev) - before);
    g_cdev = dev; g_cframes = 0;
    LOGF("native menu: %dx%d frame composed into %dx%d (our objects hold %d device references)", g_cw, g_ch, g_dw, g_dh, g_crefs);
}

static void rs(void* dev, DWORD state, DWORD v) { ((HRESULT (WINAPI*)(void*, DWORD, DWORD))VT(dev, 50))(dev, state, v); }
static void tss(void* dev, DWORD stage, DWORD type, DWORD v) { ((HRESULT (WINAPI*)(void*, DWORD, DWORD, DWORD))VT(dev, 63))(dev, stage, type, v); }
static void quad(void* dev, float x0, float y0, float x1, float y1, float u0, float v0, float u1, float v1, DWORD color)
{
    CVERT q[4] = {
        { x0 - 0.5f, y0 - 0.5f, 0.5f, 1.0f, color, u0, v0 }, { x1 - 0.5f, y0 - 0.5f, 0.5f, 1.0f, color, u1, v0 },
        { x0 - 0.5f, y1 - 0.5f, 0.5f, 1.0f, color, u0, v1 }, { x1 - 0.5f, y1 - 0.5f, 0.5f, 1.0f, color, u1, v1 } };
    ((HRESULT (WINAPI*)(void*, UINT, UINT, const void*, UINT))VT(dev, 72))(dev, 5 /* triangle strip */, 2, q, sizeof(CVERT));
}

static void compose_frame(void* dev)
{
    void* bb = NULL; void* oldrt = NULL; void* oldds = NULL;
    if (((HRESULT (WINAPI*)(void*, UINT, UINT, void**))VT(dev, 16))(dev, 0, 0, &bb) || !bb) return;
    ((HRESULT (WINAPI*)(void*, void**))VT(dev, 32))(dev, &oldrt);
    ((HRESULT (WINAPI*)(void*, void**))VT(dev, 33))(dev, &oldds);
    ((HRESULT (WINAPI*)(void*, DWORD))VT(dev, 55))(dev, g_csb);                        /* capture */
    ((HRESULT (WINAPI*)(void*, DWORD))VT(dev, 76))(dev, 0x144);                         /* XYZRHW | DIFFUSE | TEX1 */
    ((HRESULT (WINAPI*)(void*, DWORD))VT(dev, 88))(dev, 0);                             /* no pixel shader */
    ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 1, NULL);
    rs(dev, 7, 0); rs(dev, 14, 0); rs(dev, 15, 0); rs(dev, 22, 1); rs(dev, 27, 0); rs(dev, 28, 0); rs(dev, 52, 0);
    rs(dev, 137, 0); rs(dev, 8, 3); rs(dev, 9, 2); rs(dev, 168, 0xF); rs(dev, 136, 0);
    tss(dev, 0, 1, 4); tss(dev, 0, 2, 2); tss(dev, 0, 3, 0);                            /* colour = texture * diffuse */
    tss(dev, 0, 4, 1); tss(dev, 1, 1, 1); tss(dev, 1, 4, 1);
    tss(dev, 0, 11, 0); tss(dev, 0, 24, 0); tss(dev, 0, 13, 3); tss(dev, 0, 14, 3); tss(dev, 0, 18, 0);
    tss(dev, 0, 16, 2); tss(dev, 0, 17, 2);
    /* blurred copy of the frame */
    void* src = g_ctex;
    for (int i = 0; i < NBLUR; i++) {
        ((HRESULT (WINAPI*)(void*, void*, void*))VT(dev, 31))(dev, g_bsurf[i], NULL);
        if (!((HRESULT (WINAPI*)(void*))VT(dev, 34))(dev)) {
            ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, src);
            quad(dev, 0, 0, (float)g_bw[i], (float)g_bh[i], 0, 0, 1, 1, 0xFFFFFFFF);
            ((HRESULT (WINAPI*)(void*))VT(dev, 35))(dev);
        }
        src = g_btex[i];
    }
    g_cframes2++;
    if (g_keysurf) art_match(dev, g_bsurf[3]);                  /* every frame: a loading screen is only presented a few times */
    if (g_mask_ok && (!g_mask_fresh || (g_cframes2 & 1))) mask_update(dev);             /* every other frame is plenty */
    ((HRESULT (WINAPI*)(void*, void*, void*))VT(dev, 31))(dev, bb, NULL);
    if (!((HRESULT (WINAPI*)(void*))VT(dev, 34))(dev)) {                                /* BeginScene */
        ((HRESULT (WINAPI*)(void*, DWORD, const void*, DWORD, DWORD, float, DWORD))VT(dev, 36))(dev, 0, NULL, 1, 0xFF000000, 1.0f, 0);
        /* backdrop: the blurred frame fills every monitor-sized part of the desktop, mirrored from part to part
           so that the parts join without a seam */
        if (g_ntiles) {
            /* the picture of this screen, enlarged if it is smaller than the desktop */
            float k = (float)g_dw / g_aw, k2 = (float)g_dh / g_ah; if (k2 > k) k = k2;
            float ox = (g_dw - g_aw * k) / 2, oy = (g_dh - g_ah * k) / 2;
            DWORD f = (g_aw == g_dw && g_ah == g_dh) ? 1 : 2;
            tss(dev, 0, 16, f); tss(dev, 0, 17, f);
            for (int i = 0; i < g_ntiles; i++) {
                ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, g_atex[i]);
                quad(dev, ox + g_ax[i] * k, oy + g_ay[i] * k, ox + (g_ax[i] + g_atw[i]) * k, oy + (g_ay[i] + g_ath[i]) * k,
                     0, 0, (float)g_atw[i] / ART_TILE, (float)g_ath[i] / ART_TILE, 0xFFFFFFFF);
            }
        } else {
            int parts = (g_dw * 10 >= g_dh * 36) ? 3 : 1;                               /* triple-wide desktops */
            float pw = (float)g_dw / parts, ph = (float)g_dh;
            float ta = (float)g_cw / g_ch, pa = pw / ph, u0 = 0, u1 = 1, v0 = 0, v1 = 1;
            if (pa > ta) { float k = ta / pa; v0 = (1 - k) / 2; v1 = 1 - v0; } else { float k = pa / ta; u0 = (1 - k) / 2; u1 = 1 - u0; }
            ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, src);
            for (int p = 0; p < parts; p++) {
                int mirror = (p - parts / 2) & 1;
                quad(dev, p * pw, 0, (p + 1) * pw, ph, mirror ? u1 : u0, v0, mirror ? u0 : u1, v1, 0xFF5C5C5C);
            }
        }
        if (g_ntiles && g_frame_on && g_fntiles) {
            /* the menu frame around the (middle) monitor */
            int parts = (g_dw * 10 >= g_dh * 36) ? 3 : 1;
            float fw = (float)g_dw / parts, fx0 = parts == 3 ? fw : 0, kx = fw / g_fw, ky = (float)g_dh / g_fh;
            DWORD f = (g_fw * parts == g_dw && g_fh == g_dh) ? 1 : 2;
            tss(dev, 0, 16, f); tss(dev, 0, 17, f);
            tss(dev, 0, 1, 2); tss(dev, 0, 2, 2); tss(dev, 0, 4, 2); tss(dev, 0, 5, 2);     /* colour and alpha of the texture */
            rs(dev, 27, 1); rs(dev, 19, 5); rs(dev, 20, 6); rs(dev, 171, 1);
            for (int i = 0; i < g_fntiles; i++) {
                ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, g_ftex[i]);
                quad(dev, fx0 + g_fx[i] * kx, g_fy[i] * ky, fx0 + (g_fx[i] + g_ftw[i]) * kx, (g_fy[i] + g_fth[i]) * ky,
                     0, 0, (float)g_ftw[i] / ART_TILE, (float)g_fth[i] / ART_TILE, 0xFFFFFFFF);
            }
            rs(dev, 27, 0); tss(dev, 0, 1, 4); tss(dev, 0, 4, 1);
        }
        if (g_dim_on && g_mask_ok && g_mask_fresh && g_ntiles) {
            /* the game has darkened its frame (message box): the same for everything drawn so far */
            DWORD kc = 0xFF000000, cc = 0xFF000000; int add = 0;
            for (int ch = 0; ch < 3; ch++) {
                int kv = g_dim_k[ch] * 255 / 256, cv = g_dim_c[ch] < 0 ? 0 : g_dim_c[ch];
                kc |= (DWORD)kv << (ch * 8); cc |= (DWORD)cv << (ch * 8); add |= cv;
            }
            ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, NULL);
            tss(dev, 0, 1, 3);                                                          /* the colour of the quad */
            rs(dev, 27, 1); rs(dev, 171, 1); rs(dev, 19, 1); rs(dev, 20, 3);            /* destination * colour */
            quad(dev, 0, 0, (float)g_dw, (float)g_dh, 0, 0, 1, 1, kc);
            if (add) { rs(dev, 19, 2); rs(dev, 20, 2); quad(dev, 0, 0, (float)g_dw, (float)g_dh, 0, 0, 1, 1, cc); }
            rs(dev, 27, 0); tss(dev, 0, 1, 4);
        }
        /* the frame itself */
        {
            int vw_ = view_w(), vh_ = view_h();
            int exact = (vw_ == g_cw && vh_ == g_ch);
            DWORD f = exact ? 1 : 2;                                                    /* point sampling when 1:1 */
            float x0 = (float)g_view.left, y0 = (float)g_view.top, x1 = (float)g_view.right, y1 = (float)g_view.bottom;
            int masked = g_mask_ok && g_mask_fresh && g_ntiles;
            tss(dev, 0, 16, f); tss(dev, 0, 17, f);
            ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, g_ctex);
            if (masked) {
                /* second texture: its alpha decides where the frame covers the picture */
                ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 1, g_mtex);
                tss(dev, 0, 4, 3); tss(dev, 0, 6, 0);
                tss(dev, 1, 1, 3); tss(dev, 1, 3, 1); tss(dev, 1, 4, 2); tss(dev, 1, 5, 2);
                tss(dev, 1, 11, 0); tss(dev, 1, 24, 0); tss(dev, 1, 13, 3); tss(dev, 1, 14, 3); tss(dev, 1, 16, 2); tss(dev, 1, 17, 2); tss(dev, 1, 18, 0);
                tss(dev, 2, 1, 1); tss(dev, 2, 4, 1);
                rs(dev, 27, 1); rs(dev, 19, 5); rs(dev, 20, 6); rs(dev, 171, 1);        /* source alpha, 1 - source alpha */
            }
            quad(dev, x0, y0, x1, y1, 0, 0, 1, 1, 0xFFFFFFFF);
            if (!exact && cfg_menu_sharpen > 0) {
                /* an enlarged picture is soft; unsharp mask in two more passes:  picture - k * blurred + k * picture */
                DWORD k = (DWORD)cfg_menu_sharpen * 255 / 100, col = 0xFF000000 | (k << 16) | (k << 8) | k;
                rs(dev, 27, 1); rs(dev, 19, masked ? 5 : 2); rs(dev, 20, 2);            /* blend: one (or the mask), one */
                rs(dev, 171, 3);                                                        /* destination - source */
                ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, g_btex[0]);
                quad(dev, x0, y0, x1, y1, 0, 0, 1, 1, col);
                rs(dev, 171, 1);                                                        /* destination + source */
                ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 0, g_ctex);
                quad(dev, x0, y0, x1, y1, 0, 0, 1, 1, col);
            }
            rs(dev, 27, 0); rs(dev, 171, 1);
            if (masked) { ((HRESULT (WINAPI*)(void*, DWORD, void*))VT(dev, 61))(dev, 1, NULL); tss(dev, 1, 1, 1); tss(dev, 1, 4, 1); tss(dev, 0, 4, 1); }
        }
        ((HRESULT (WINAPI*)(void*))VT(dev, 35))(dev);                                   /* EndScene */
    }
    ((HRESULT (WINAPI*)(void*, void*, void*))VT(dev, 31))(dev, oldrt, oldds);
    ((HRESULT (WINAPI*)(void*, DWORD))VT(dev, 54))(dev, g_csb);                        /* apply */
    if (oldrt) com_release(oldrt);
    if (oldds) com_release(oldds);
    com_release(bb);
    if (g_cframes < 3 && ++g_cframes == 3) LOGF("native menu: frames are being composed (render target %s)", oldrt == g_csurf ? "ours" : "NOT ours");
}

static HRESULT WINAPI h_Present(void* self, const RECT* s, const RECT* d, HWND w, void* dirty)
{
    if (self == g_cdev && g_csurf) compose_frame(self);
    return o_Present(self, s, d, w, dirty);
}

/* our objects must go before the device does, otherwise the game's last Release would not destroy it */
static ULONG WINAPI h_DevRelease(void* self)
{
    if (self == g_cdev && dev_refs(self) <= (ULONG)(g_crefs + g_arefs + g_mrefs + g_frefs) + 1) {
        g_cdev = NULL;
        ((HRESULT (WINAPI*)(void*, void*, void*))VT(self, 31))(self, NULL, NULL);
        compose_cleanup(self);
        log_line("native menu: device released");
    }
    return o_DevRelease(self);
}

static void fix_pp(PPARAMS* pp, const char* what)
{
    if (!pp) return;
    LOGF("%s: back buffer %ux%u fmt=%u count=%u ms=%u swap=%u windowed=%d flags=%X hz=%u interval=%X", what,
         pp->bbw, pp->bbh, pp->fmt, pp->count, pp->ms, pp->swap, (int)pp->windowed, (unsigned)pp->flags, pp->hz, pp->interval);
    g_cpending = 0;
    if (!cfg_d3dfs || !pp->windowed) return;
    pp->windowed = FALSE;
    if (!pp->bbw || !pp->bbh) { pp->bbw = g_vw; pp->bbh = g_vh; }
    if (pp->fmt < 21 || pp->fmt > 25) pp->fmt = 22;             /* D3DFMT_X8R8G8B8 */
    if (!pp->count) pp->count = 1;
    pp->hz = 0; pp->interval = 0;
    if (compose_wanted((int)pp->bbw, (int)pp->bbh)) { g_cw = pp->bbw; g_ch = pp->bbh; pp->bbw = g_dw; pp->bbh = g_dh; g_cpending = 1; }
}

static HRESULT WINAPI h_Reset(void* self, PPARAMS* pp)
{
    if (self == g_cdev) { g_cdev = NULL; ((HRESULT (WINAPI*)(void*, void*, void*))VT(self, 31))(self, NULL, NULL); compose_cleanup(self); }
    fix_pp(pp, "Reset");
    HRESULT r = o_Reset(self, pp);
    if (r) LOGF("Reset failed %08X", (unsigned)r);
    else if (g_cpending) compose_setup(self, pp->fmt);
    return r;
}

static HRESULT WINAPI h_CreateDevice(void* self, UINT adapter, UINT type, HWND focus, DWORD behavior, PPARAMS* pp, void** dev)
{
    PPARAMS saved; if (pp) saved = *pp;
    fix_pp(pp, "CreateDevice");
    HRESULT r = o_CreateDevice(self, adapter, type, focus, behavior, pp, dev);
    if (r && pp && cfg_d3dfs && saved.windowed) {               /* full-screen refused: fall back to what the game asked for */
        LOGF("CreateDevice (full-screen) failed %08X - retrying windowed", (unsigned)r);
        *pp = saved; g_cpending = 0;
        r = o_CreateDevice(self, adapter, type, focus, behavior, pp, dev);
    }
    if (r) LOGF("CreateDevice failed %08X", (unsigned)r);
    else if (dev && *dev) {
        patch_slot(*dev, 14, h_Reset, (void**)&o_Reset); patch_slot(*dev, 15, h_Present, (void**)&o_Present);
        if (!o_DevAddRef) o_DevAddRef = (ULONG (WINAPI*)(void*))VT(*dev, 1);
        patch_slot(*dev, 2, h_DevRelease, (void**)&o_DevRelease);
        guard_focus();
        if (g_cpending) compose_setup(*dev, pp->fmt);
    }
    return r;
}

static void* WINAPI h_Direct3DCreate8(UINT sdk)
{
    void* d3d = o_Direct3DCreate8(sdk);
    if (d3d) patch_slot(d3d, 15, h_CreateDevice, (void**)&o_CreateDevice);
    return d3d;
}

static void install_d3d_hook(void)
{
    void* prev = hook_import("d3d8.dll", "Direct3DCreate8", h_Direct3DCreate8);
    if (prev) o_Direct3DCreate8 = prev;
    LOGF("direct3d: %s%s", prev ? "hooked" : "Direct3DCreate8 import not found", prev ? (cfg_d3dfs ? ", full-screen presentation" : ", presentation left windowed") : "");
}

/* ================================================================== menu backgrounds from our folder
   The menu backgrounds are plain files, Interf3\background\<name>.jpg. If C2WidescreenFix.art\bg\<name>.jpg exists,
   the game gets that file instead (the installer puts there the backgrounds whose painting is replaced by the matching
   part of the picture shown around the menu). Two screens take their background from a sprite pack instead of such a
   file; for them the installer writes a copy of the screen description (Dialogs\v\<file>.xml) that refers to the
   file, into C2WidescreenFix.art\dlg\, and it is handed over the same way. The game's own files stay untouched. */
static HANDLE (WINAPI *o_CreateFileA)(LPCSTR, DWORD, DWORD, LPSECURITY_ATTRIBUTES, DWORD, DWORD, HANDLE);

static const char* find_name(const char* path, const char* key)
{
    for (const char* p = path; *p; p++) {
        int i = 0;
        for (; key[i]; i++) {
            char c = p[i];
            if (c >= 'A' && c <= 'Z') c += 32;
            if (c == '/') c = '\\';
            if (c != key[i]) break;
        }
        if (!key[i]) {
            const char* f = p + i; int n = 0;
            for (; f[n]; n++) if (f[n] == '\\' || f[n] == '/' || f[n] == ':') return NULL;
            return (n > 0 && n < 64) ? f : NULL;
        }
    }
    return NULL;
}

static HANDLE WINAPI h_CreateFileA(LPCSTR name, DWORD access, DWORD share, LPSECURITY_ATTRIBUTES sa, DWORD disp, DWORD flags, HANDLE tmpl)
{
    if (name && !(access & GENERIC_WRITE) && disp == OPEN_EXISTING) {
        const char* dir = "bg";
        const char* f = find_name(name, "interf3\\background\\");
        if (!f) f = find_name(name, "interf3\\totalwargraph\\");       /* Battle for Europe: background of the strategic map */
        if (!f) { f = find_name(name, "dialogs\\v\\"); dir = "dlg"; }
        if (f) {
            char rel[MAX_PATH], path[MAX_PATH];
            wsprintfA(rel, "C2WidescreenFix.art\\%s\\%s", dir, f);
            if (game_path(path, rel) && GetFileAttributesA(path) != INVALID_FILE_ATTRIBUTES) {
                DBG("file %s -> %s", name, rel);
                return o_CreateFileA(path, access, share, sa, disp, flags, tmpl);
            }
        }
    }
    return o_CreateFileA(name, access, share, sa, disp, flags, tmpl);
}

/* ================================================================== the game's memory pool
   The game's memory manager reserves address space for its own heap at start: it asks for 1024 MB and, while that
   fails, for 20 MB less, down to 350 MB. On today's Windows it gets about 940 MB of the 2 GB a 32-bit program has,
   although it uses 150-200 MB of it, and leaves some 150 MB for everything else - the Direct3D 11 driver, dgVoodoo and
   the menu pictures. The game then dies of memory shortage at random moments (seen: on leaving a battle). Here the
   requests above GamePoolMB are refused, so the game settles for a smaller pool by itself. */
static LPVOID (WINAPI *o_VirtualAlloc)(LPVOID, SIZE_T, DWORD, DWORD);
static LPVOID WINAPI h_VirtualAlloc(LPVOID addr, SIZE_T size, DWORD type, DWORD prot)
{
    static int done;
    int pool = !addr && type == MEM_RESERVE && size >= 0x15E00000;      /* 350 MB: the least the game accepts */
    if (pool && !done && cfg_pool_mb >= 350 && (size >> 20) > (SIZE_T)cfg_pool_mb) return NULL;
    LPVOID r = o_VirtualAlloc(addr, size, type, prot);
    if (pool && r && !done) { done = 1; LOGF("game memory pool: %u MB (limit %d MB)", (unsigned)(size >> 20), cfg_pool_mb); }
    return r;
}

static void install_file_hook(void)
{
    o_CreateFileA = CreateFileA;
    void* prev = hook_import("KERNEL32.dll", "CreateFileA", h_CreateFileA);
    if (prev) o_CreateFileA = prev; else log_line("menu backgrounds: CreateFileA import not found - the game's own backgrounds are used");
}

/* ================================================================== code patches */
#define W 0x100   /* wildcard */
#define LEN(a) ((int)(sizeof(a) / sizeof((a)[0])))
static BYTE* g_text_from; static BYTE* g_text_to;

static BYTE* find_unique(const unsigned short* sig, int len)
{
    BYTE* hit = NULL;
    for (BYTE* p = g_text_from; p + len <= g_text_to; p++) {
        if (*p != (BYTE)sig[0]) continue;
        int i = 1;
        for (; i < len; i++) if (sig[i] != W && p[i] != (BYTE)sig[i]) break;
        if (i == len) { if (hit) return NULL; hit = p; }
    }
    return hit;
}
static int write_code(BYTE* at, const void* bytes, int n)
{
    DWORD old;
    if (!VirtualProtect(at, n, PAGE_EXECUTE_READWRITE, &old)) return 0;
    memcpy(at, bytes, n);
    VirtualProtect(at, n, old, &old);
    FlushInstructionCache(GetCurrentProcess(), at, n);
    return 1;
}

/* Terrain. sg::Terrain keeps two caches for the visible 16x16-cell ground chunks: geometry (128 entries, a
   literal) and textures (min(128, free texture memory * 0.3 / surface size)). A 5760x1200 view shows more chunks
   than that; the rest of the ground is simply not drawn (grey gap at the bottom of the screen).
     init:    push offset MaxSurfaces(=128) / call min  ->  our own limit
              push 128 / call [vtbl+0x80]               ->  push <TerrainCache>
     render:  push 128 / call [vtbl+0x80]  (re-creation when the cache is empty)  ->  the same */
static const unsigned short SIG_TERRA_NSURF[] = {
    0x8D,0x4D,0xFC, 0x51, 0x68,W,W,W,W, 0xE8,W,W,W,W, 0x83,0xC4,0x08, 0x8B,0x55,0xEC, 0x89,0x82,0x70,0x11,0x00,0x00 };
static const unsigned short SIG_TERRA_GEOM1[] = {
    0x68,0x80,0x00,0x00,0x00, 0x8B,0x4D,0xEC, 0x8B,0x55,0xEC, 0x8B,0x02, 0xFF,0x90,0x80,0x00,0x00,0x00 };
static const unsigned short SIG_TERRA_GEOM2[] = {
    0x68,0x80,0x00,0x00,0x00, 0x8B,0x8D,W,W,W,W, 0x83,0xC1,0x40, 0x8B,0x95,W,W,W,W, 0x8B,0x42,0x40, 0xFF,0x90,0x80,0x00,0x00,0x00 };
static int g_terrain_max;

/* ------------------------------------------------------------------ HUD on the centre monitor
   The in-game interface is a set of root "dialog systems" (class DialogsSystem) that span the whole screen:
   x = 0 and x1 = RealLx - 1, recomputed every frame by ParentFrame::ProcessAligning; everything inside them is
   positioned relative to the root (left-anchored children by a fixed offset, right-anchored ones from the
   root width). So the whole interface moves to the centre monitor when the roots become [left .. right):
     - DialogsSystem::ProcessDialogs calls ProcessAligning(root): hooked, sets root.x = left;
     - ProcessAligning takes the screen width for parentless frames from RealLx: replaced by "right".
   The minimap is drawn by separate code at RealLx - MiniLx - 20: replaced by "right" as well. */
static int* g_RealLx; static int* g_RealLy;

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
    if (cw < 1024) cw = 1024;               /* the interface is designed for at least 1024 px */
    if (cw >= w) return;
    *left = ((w - cw) / 2) & ~1;
    *right = *left + cw;
}

__attribute__((used)) int __cdecl c_ui_right(void) { int l, r; ui_rect(&l, &r); return r; }
__attribute__((used)) void __cdecl c_root_align(BYTE* frame)
{
    static int seen[8]; static int nseen;
    if (!frame || *(int*)(frame + 0x58) || *(int*)(frame + 0x65) != 1) return;    /* roots that follow the screen width */
    int l, r; ui_rect(&l, &r);
    int* px = (int*)(frame + 0x3E);
    if (*px == l) return;
    int ours = (*px == 0);
    for (int i = 0; i < nseen && !ours; i++) if (seen[i] == *px) ours = 1;        /* a value we wrote earlier */
    if (!ours) return;
    *px = l;
    for (int i = 0; i < nseen; i++) if (seen[i] == l) return;
    if (l && nseen < 8) seen[nseen++] = l;
}
void* g_orig_root_align;
__attribute__((naked)) void t_root_align(void) {
    __asm__("pushal\n pushl %ecx\n call _c_root_align\n addl $4,%esp\n popal\n jmp *_g_orig_root_align"); }
/* replacement for  mov edx,[RealLx]  : keeps eax, ecx and the flags */
__attribute__((naked)) void t_right_edx(void) {
    __asm__("pushfl\n pushl %eax\n pushl %ecx\n call _c_ui_right\n movl %eax,%edx\n popl %ecx\n popl %eax\n popfl\n ret"); }

static int put_call(BYTE* at, void* target, int total)
{
    BYTE b[16];
    b[0] = 0xE8;
    *(DWORD*)(b + 1) = (DWORD)((BYTE*)target - (at + 5));
    for (int i = 5; i < total; i++) b[i] = 0x90;
    return write_code(at, b, total);
}

/* DialogsSystem::ProcessDialogs:  lea ecx,[ebp-7C] / push ecx / call ? / add esp,4 / mov ecx,[ebp-3A8] / call ProcessAligning */
static const unsigned short SIG_HUD_ROOT[] = {
    0x8D,0x4D,0x84, 0x51, 0xE8,W,W,W,W, 0x83,0xC4,0x04, 0x8B,0x8D,0x58,0xFC,0xFF,0xFF, 0xE8,W,W,W,W, 0x0F,0xB6,0x15 };
enum { HUD_ROOT_CALL = 18 };
/* ParentFrame::ProcessAligning:  mov [ebp-4],ecx / mov edx,[RealLx] / mov [ebp-14],edx / mov eax,[RealLy] / mov [ebp-18],eax / mov ecx,[ebp-44] */
static const unsigned short SIG_HUD_WIDTH[] = {
    0x89,0x4D,0xFC, 0x8B,0x15,W,W,W,W, 0x89,0x55,0xEC, 0xA1,W,W,W,W, 0x89,0x45,0xE8, 0x8B,0x4D,0xBC, 0x83,0x79,0x58,0x00 };
enum { HUD_WIDTH_SITE = 3 };
/* minimap:  mov edx,[RealLx] / sub edx,[MiniLx] / sub edx,14h / mov [MiniX],edx / mov eax,[RealLy] / sub eax,[MiniLy] / sub eax,14h */
static const unsigned short SIG_HUD_MINI[] = {
    0x8B,0x15,W,W,W,W, 0x2B,0x15,W,W,W,W, 0x83,0xEA,0x14, 0x89,0x15,W,W,W,W, 0xA1,W,W,W,W, 0x2B,0x05,W,W,W,W, 0x83,0xE8,0x14 };

static void apply_hud_patch(void)
{
    HMODULE exe = GetModuleHandleA(NULL);
    g_RealLx = (int*)GetProcAddress(exe, "?RealLx@@3HA");
    g_RealLy = (int*)GetProcAddress(exe, "?RealLy@@3HA");
    BYTE* root = find_unique(SIG_HUD_ROOT, LEN(SIG_HUD_ROOT));
    BYTE* width = find_unique(SIG_HUD_WIDTH, LEN(SIG_HUD_WIDTH));
    BYTE* mini = find_unique(SIG_HUD_MINI, LEN(SIG_HUD_MINI));
    if (!g_RealLx || !g_RealLy || !root || !width || !mini ||
        *(DWORD*)(width + HUD_WIDTH_SITE + 2) != (DWORD)g_RealLx || *(DWORD*)(mini + 2) != (DWORD)g_RealLx) {
        log_line("hud: code signature not found (other game version?) - panels stay at the screen edges");
        return;
    }
    BYTE* call = root + HUD_ROOT_CALL;
    g_orig_root_align = call + 5 + *(int*)(call + 1);
    put_call(call, t_root_align, 5);
    put_call(width + HUD_WIDTH_SITE, t_right_edx, 6);
    put_call(mini, t_right_edx, 6);
    log_line(cfg_hud_center ? "hud: panels go to the centre third of triple-wide screens" : "hud: installed but switched off (HudCenter=0)");
}

static void apply_code_patches(void)
{
    BYTE* base = (BYTE*)GetModuleHandleA(NULL);
    IMAGE_NT_HEADERS* nt = (IMAGE_NT_HEADERS*)(base + ((IMAGE_DOS_HEADER*)base)->e_lfanew);
    IMAGE_SECTION_HEADER* sec = IMAGE_FIRST_SECTION(nt);
    /* the code section: the first one in Napoleonic Wars, the second (after .textbss) in Battle for Europe */
    for (int i = 0; i < nt->FileHeader.NumberOfSections; i++)
        if (!lstrcmpA((const char*)sec[i].Name, ".text")) { sec += i; break; }
    g_text_from = base + sec->VirtualAddress;
    g_text_to = g_text_from + sec->Misc.VirtualSize;

    if (cfg_terrain > 128) {
        if (cfg_terrain > 1000) cfg_terrain = 1000;             /* the visible-chunk list holds 1024 */
        BYTE* ns = find_unique(SIG_TERRA_NSURF, LEN(SIG_TERRA_NSURF));
        BYTE* g1 = find_unique(SIG_TERRA_GEOM1, LEN(SIG_TERRA_GEOM1));
        BYTE* g2 = find_unique(SIG_TERRA_GEOM2, LEN(SIG_TERRA_GEOM2));
        if (ns && g1 && g2 && !IsBadReadPtr(*(void**)(ns + 5), 4) && **(int**)(ns + 5) == 128) {
            DWORD v = (DWORD)cfg_terrain, addr = (DWORD)&g_terrain_max;
            g_terrain_max = cfg_terrain;
            write_code(ns + 5, &addr, 4); write_code(g1 + 1, &v, 4); write_code(g2 + 1, &v, 4);
            LOGF("terrain cache: %d chunks (was 128)", cfg_terrain);
        } else log_line("terrain cache: code signature not found (other game version?) - not applied");
    } else log_line("terrain cache: left at the game default (TerrainCache<=128)");
    apply_hud_patch();
}

#ifdef DEV_TRACE
#include "dev_trace.inc"
#endif

/* ================================================================== entry */
BOOL WINAPI DllMainCRTStartup(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(inst);
        InitializeCriticalSection(&g_log_cs);
        load_config();
        log_line("C2WidescreenFix 1.4");
        if (cfg_layer) install_display_layer(); else log_line("display layer: switched off (DisplayLayer=0)");
        install_d3d_hook();
        if (cfg_menu_native) install_file_hook();
        if (cfg_pool_mb > 0) {
            void* p = hook_import("KERNEL32.dll", "VirtualAlloc", h_VirtualAlloc);
            o_VirtualAlloc = p ? p : VirtualAlloc;
            if (!p) log_line("game memory pool: VirtualAlloc import not found - not limited");
        }
        apply_code_patches();
#ifdef DEV_TRACE
        install_trace();
#endif
    }
    return TRUE;
}
