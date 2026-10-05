$s = Get-Process steam -ErrorAction SilentlyContinue | Select-Object -First 1
if ($s) {
  Write-Host ('steam PID=' + $s.Id + '  started=' + $s.StartTime + '  now=' + (Get-Date))
} else { Write-Host 'steam NOT running' }
Write-Host '--- game 027 process? ---'
$g = Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -like '*steamapps\common\027\*' } catch { $false } }
if ($g) { $g | ForEach-Object { Write-Host ('  running: ' + $_.Name + ' PID=' + $_.Id) } } else { Write-Host '  027 not running' }
Write-Host '--- real SteamCycleForever procs (excluding this query) ---'
$me = $PID
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $me -and $_.CommandLine -like '*SteamCycleForever.ps1*' } | ForEach-Object { Write-Host ('  PID ' + $_.ProcessId) }
