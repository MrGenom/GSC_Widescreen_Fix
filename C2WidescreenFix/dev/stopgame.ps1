# Dev helper: stop the game instance started for testing (engine.exe from this game folder)
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'engine.exe' -and $_.ExecutablePath -like "$root\*" } | ForEach-Object {
  Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue; "stopped $($_.Name) $($_.ProcessId)" }
Start-Sleep -Milliseconds 1500
"still running: " + ((Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'engine.exe' -and $_.ExecutablePath -like "$root\*" } | Measure-Object).Count)
