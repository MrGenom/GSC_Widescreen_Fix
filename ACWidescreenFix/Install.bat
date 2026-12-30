@echo off
rem American Conquest Widescreen Fix - install. Extra options are passed through, e.g.:
rem   Install.bat -Resolution 5760x1200 -Sharpen 0.7 -NoAdmin
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0ACWidescreenFix.ps1" %*
echo.
pause
