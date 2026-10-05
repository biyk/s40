Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*SteamCycle.ps1*' } | ForEach-Object {
  Write-Host ('Stopping PID ' + $_.ProcessId + ' :: ' + $_.CommandLine)
  Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
}
Write-Host 'done'
