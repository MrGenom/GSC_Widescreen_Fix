#!/bin/sh
# Dev helper: builds src/c2fix_dplayx.c -> cache/build/dplayx.dll with the Zig toolchain unpacked in cache/tools/zig
cd "$(dirname "$0")/../src" || exit 1
ZD="$(ls -d ../cache/tools/zig/*/)"
mkdir -p ../cache/build
MSYS_NO_PATHCONV=1 "$ZD/zig.exe" rc -fo ../cache/build/c2fix_dplayx.res c2fix_dplayx.rc || exit 1
"$ZD/zig.exe" cc -target x86-windows-gnu -shared -nostdlib -isystem "$ZD/lib/libc/include/any-windows-any" $EXTRA -O2 -fno-builtin -fno-stack-protector -Wall -o ../cache/build/dplayx.dll c2fix_dplayx.c c2fix_dplayx.def ../cache/build/c2fix_dplayx.res -lkernel32 -luser32 -lgdi32 "-Wl,--entry=DllMainCRTStartup@12" -s 2>&1 | head -30
ls -la ../cache/build/dplayx.dll
