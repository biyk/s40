$target='SteamOnceUI'
$procs=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match $target -and $_.ProcessId -ne $PID })
Write-Host ('found '+$procs.Count+' SteamOnceUI powershell procs')
foreach($p in $procs){ Write-Host ('  stopping PID '+$p.ProcessId); try{ Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop }catch{ Write-Host ('   err: '+$_.Exception.Message) } }
