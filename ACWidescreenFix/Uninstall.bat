@echo off
rem American Conquest Widescreen Fix - remove (deletes cnc-ddraw, restores mode.dat resolution)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0ACWidescreenFix.ps1" -Restore %*
echo.
pause
