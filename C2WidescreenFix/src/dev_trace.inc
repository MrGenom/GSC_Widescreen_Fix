/* DEV ONLY (-DDEV_TRACE): Direct3D 8 call tracer. Wraps the device's draw calls and, for one frame some
   time after a battle has started, logs every distinct caller with its call count and primitive total. */
#define TR_DEPTH 7
typedef struct { DWORD ret; DWORD chain[TR_DEPTH]; int calls; int prims; int verts; int kind; } TR;
static TR g_tr[256]; static int g_trn; static int g_tr_frame; static int g_tr_armed; static int g_tr_rt_changes; static int g_tr_dumped;
static void** g_dev_vt; static void* o_dip; static void* o_dp; static void* o_dpup; static void* o_dipup; static void* o_present; static void* o_setrt; static void* o_create_dev;
/* fp = frame pointer of the hook; the game is built with frame pointers, so the chain can be walked */
static void tr_add_fp(void** fp, int kind, int prims, int verts)
{
    if (!g_tr_armed) return;
    DWORD chain[TR_DEPTH]; DWORD key = 0;
    void** f = (void**)fp[0];
    for (int i = 0; i < TR_DEPTH; i++) {
        chain[i] = 0;
        if (f && !IsBadReadPtr(f, 8)) { chain[i] = (DWORD)f[1]; void** n = (void**)f[0]; f = (n > f) ? n : NULL; }
        key = key * 31 + chain[i];
    }
    for (int i = 0; i < g_trn; i++) if (g_tr[i].ret == key && g_tr[i].kind == kind) { g_tr[i].calls++; g_tr[i].prims += prims; if (verts > g_tr[i].verts) g_tr[i].verts = verts; return; }
    if (g_trn < 256) { g_tr[g_trn].ret = key; memcpy(g_tr[g_trn].chain, chain, sizeof(chain)); g_tr[g_trn].kind = kind; g_tr[g_trn].calls = 1; g_tr[g_trn].prims = prims; g_tr[g_trn].verts = verts; g_trn++; }
}
#define tr_add(ret, kind, prims, verts) tr_add_fp((void**)__builtin_frame_address(0), kind, prims, verts)
static HRESULT WINAPI t_dip(void* dev, int type, UINT minIndex, UINT numVerts, UINT startIndex, UINT primCount)
{ tr_add((DWORD)__builtin_return_address(0), 1, primCount, numVerts); return ((HRESULT (WINAPI*)(void*, int, UINT, UINT, UINT, UINT))o_dip)(dev, type, minIndex, numVerts, startIndex, primCount); }
static HRESULT WINAPI t_dp(void* dev, int type, UINT start, UINT primCount)
{ tr_add((DWORD)__builtin_return_address(0), 2, primCount, 0); return ((HRESULT (WINAPI*)(void*, int, UINT, UINT))o_dp)(dev, type, start, primCount); }
static HRESULT WINAPI t_dpup(void* dev, int type, UINT primCount, const void* data, UINT stride)
{ tr_add((DWORD)__builtin_return_address(0), 3, primCount, 0); return ((HRESULT (WINAPI*)(void*, int, UINT, const void*, UINT))o_dpup)(dev, type, primCount, data, stride); }
static HRESULT WINAPI t_dipup(void* dev, int type, UINT minIndex, UINT numVerts, UINT primCount, const void* idx, int fmt, const void* data, UINT stride)
{ tr_add((DWORD)__builtin_return_address(0), 4, primCount, numVerts); return ((HRESULT (WINAPI*)(void*, int, UINT, UINT, UINT, const void*, int, const void*, UINT))o_dipup)(dev, type, minIndex, numVerts, primCount, idx, fmt, data, stride); }
static HRESULT WINAPI t_setrt(void* dev, void* rt, void* zs)
{ if (g_tr_armed) g_tr_rt_changes++; tr_add((DWORD)__builtin_return_address(0), 5, 0, 0); return ((HRESULT (WINAPI*)(void*, void*, void*))o_setrt)(dev, rt, zs); }
static HRESULT WINAPI t_present(void* dev, const RECT* s, const RECT* d, HWND w, void* dirty)
{
    g_tr_frame++;
    if (g_tr_armed && !g_tr_dumped) {
        g_tr_dumped = 1;
        LOGF("trace: frame %d, %d callers, %d render target changes, game %dx%d", g_tr_frame, g_trn, g_tr_rt_changes, g_vw, g_vh);
        for (int i = 0; i < g_trn; i++) LOGF("trace: kind %d calls %d prims %d maxverts %d chain %X %X %X %X %X %X %X", g_tr[i].kind, g_tr[i].calls, g_tr[i].prims, g_tr[i].verts, (unsigned)g_tr[i].chain[0], (unsigned)g_tr[i].chain[1], (unsigned)g_tr[i].chain[2], (unsigned)g_tr[i].chain[3], (unsigned)g_tr[i].chain[4], (unsigned)g_tr[i].chain[5], (unsigned)g_tr[i].chain[6]);
        g_tr_armed = 0;
    }
    /* arm for exactly one frame: 300 frames after the game went above menu resolution */
    static int big_frames;
    if (g_vw > 1024 && !g_tr_dumped) { if (++big_frames == 300) { g_tr_armed = 1; g_trn = 0; g_tr_rt_changes = 0; } }
    return ((HRESULT (WINAPI*)(void*, const RECT*, const RECT*, HWND, void*))o_present)(dev, s, d, w, dirty);
}
static void tr_patch(void** vt, int idx, void* fn, void** orig)
{ DWORD old; *orig = vt[idx]; VirtualProtect(&vt[idx], 4, PAGE_READWRITE, &old); vt[idx] = fn; VirtualProtect(&vt[idx], 4, old, &old); }
static HRESULT WINAPI t_create_dev(void* d3d, UINT adapter, int type, HWND wnd, DWORD flags, void* pp, void*** out)
{
    HRESULT hr = ((HRESULT (WINAPI*)(void*, UINT, int, HWND, DWORD, void*, void***))o_create_dev)(d3d, adapter, type, wnd, flags, pp, out);
    DWORD* p = (DWORD*)pp;
    LOGF("trace: CreateDevice hr=%08X flags=%X backbuffer %ux%u fmt %u count %u ms %u swap %u wnd %X windowed %u", (unsigned)hr, (unsigned)flags, (unsigned)p[0], (unsigned)p[1], (unsigned)p[2], (unsigned)p[3], (unsigned)p[4], (unsigned)p[5], (unsigned)p[6], (unsigned)p[7]);
    if (hr == 0 && out && *out && !g_dev_vt) {
        g_dev_vt = **(void****)out;
        tr_patch(g_dev_vt, 71, t_dip, &o_dip); tr_patch(g_dev_vt, 70, t_dp, &o_dp); tr_patch(g_dev_vt, 72, t_dpup, &o_dpup);
        tr_patch(g_dev_vt, 73, t_dipup, &o_dipup); tr_patch(g_dev_vt, 15, t_present, &o_present); tr_patch(g_dev_vt, 31, t_setrt, &o_setrt);
        log_line("trace: device hooks installed");
    }
    return hr;
}
static void* (WINAPI *o_d3dcreate)(UINT);
static void* WINAPI t_d3dcreate(UINT ver)
{
    void*** d3d = (void***)o_d3dcreate(ver);
    if (d3d && !o_create_dev) tr_patch(*d3d, 15, t_create_dev, &o_create_dev);
    LOGF("trace: Direct3DCreate8 -> %X", (unsigned)(DWORD_PTR)d3d);
    return d3d;
}
static void install_trace(void)
{
    void* prev = hook_import("D3D8.DLL", "Direct3DCreate8", t_d3dcreate);
    if (prev) o_d3dcreate = (void* (WINAPI*)(UINT))prev;
    LOGF("trace: Direct3DCreate8 hook %s", prev ? "installed" : "FAILED");
}
