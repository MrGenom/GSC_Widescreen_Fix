@echo off
rem Cossacks II Widescreen Fix - install. Extra options are passed through, e.g.:
rem   Install.bat -Resolution 5760x1200 -Antialiasing 4x
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0C2WidescreenFix.ps1" %*
echo.
pause
