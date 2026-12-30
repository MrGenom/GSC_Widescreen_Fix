@echo off
rem Cossacks II Widescreen Fix - remove
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0C2WidescreenFix.ps1" -Restore %*
echo.
pause
