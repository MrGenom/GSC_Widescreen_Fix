# Dev helper: stop the game instance started for testing (DMCR.EXE and its vopl.exe music helper from this game folder)
param([string]$Root = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
$root = $Root
Get-CimInstance Win32_Process | Where-Object { $_.Name -in @('DMCR.EXE', 'vopl.exe') -and ($_.ExecutablePath -like "$root\*" -or -not $_.ExecutablePath) } | ForEach-Object {
  if ($_.Name -eq 'vopl.exe' -and $_.CommandLine -notmatch '/HWND=') { return }
  Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue; "stopped $($_.Name) $($_.ProcessId)"
}
Start-Sleep -Milliseconds 1500
"still running: " + ((Get-Process DMCR, vopl -ErrorAction SilentlyContinue | Measure-Object).Count)
