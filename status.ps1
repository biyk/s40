Write-Host '--- SteamCycleForever processes ---'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*SteamCycleForever*' } | ForEach-Object {
  Write-Host ('PID ' + $_.ProcessId)
}
Write-Host '--- state file ---'
$st='C:\Users\Name\Desktop\s40\data\steam_cycle_state.json'
if(Test-Path $st){ Get-Content $st } else { Write-Host '(none)' }
Write-Host '--- forever log tail (15) ---'
$lg='C:\Users\Name\Desktop\s40\data\steam_cycle_forever_log.txt'
if(Test-Path $lg){ Get-Content $lg -Tail 15 } else { Write-Host '(none)' }
