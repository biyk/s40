# probe_procs.ps1 (ASCII only) - resolve a few pids to process name + path (read-only).
#   powershell -File probe_procs.ps1 -Pids 480,552
param([int[]]$Pids=@())
if($Pids.Count -eq 0){ $Pids=@(480,552,2180,4688) }
foreach($id in $Pids){
  $p=Get-Process -Id $id -ErrorAction SilentlyContinue
  if($p){
    $path='(n/a)'
    try{ $path=$p.Path }catch{ $path='(denied)' }
    $st='(n/a)'
    try{ if($p.StartTime){ $st=$p.StartTime.ToString('HH:mm:ss') } }catch{ $st='(denied)' }
    $cim=Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
    Write-Host ('pid='+$id+' name='+$p.ProcessName+' cimname='+$cim.Name+' path='+$path+' mainwin='+$p.MainWindowHandle+' start='+$st)
  } else {
    Write-Host ('pid='+$id+' name=(exited)')
  }
}
