@echo off
rem Builds dplayx.dll (32-bit, no C runtime) with Zig 0.14.x - https://ziglang.org/download/
rem Usage: build.cmd C:\path\to\zig-x86_64-windows-0.14.1
set ZIG=%~1
if "%ZIG%"=="" echo Usage: build.cmd ^<zig folder^> & exit /b 1
"%ZIG%\zig.exe" rc -fo c2fix_dplayx.res c2fix_dplayx.rc || exit /b 1
"%ZIG%\zig.exe" cc -target x86-windows-gnu -shared -nostdlib -isystem "%ZIG%\lib\libc\include\any-windows-any" -O2 -fno-builtin -fno-stack-protector -Wall -o dplayx.dll c2fix_dplayx.c c2fix_dplayx.def c2fix_dplayx.res -lkernel32 -luser32 -lgdi32 -Wl,--entry=DllMainCRTStartup@12 -s
