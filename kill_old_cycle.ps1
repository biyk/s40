$procs=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object {
  $_.ProcessId -ne $PID -and ($_.CommandLine -match 'SteamCycleForever|start_forever|SteamCycle\.ps1') })
Write-Host ('found '+$procs.Count+' old-cycle powershell procs')
foreach($p in $procs){ Write-Host ('  stopping PID '+$p.ProcessId+' :: '+$p.CommandLine) }
foreach($p in $procs){ try{ Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop }catch{ Write-Host ('   err: '+$_.Exception.Message) } }
# also drop the stop-file so even a zombie loop exits at the next boundary
New-Item -ItemType File -Force 'C:\Users\Name\Desktop\s40\data\steam_cycle.stop' | Out-Null
Write-Host 'stop file created'
