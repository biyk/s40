$src='C:\Users\Public'
$dst='C:\Users\Name\Desktop\s40\data'
New-Item -ItemType Directory -Force $dst | Out-Null
foreach($f in @('steam_skip_list.csv','steam_done_list.csv','steam_queue.csv','steam_cycle_log.txt','steam_cycle_forever_log.txt','steam_cycle_state.json','steam_cycle.stop')){
  $p=Join-Path $src $f
  if(Test-Path $p){ Move-Item -Force $p (Join-Path $dst $f); Write-Host ('moved  '+$f) } else { Write-Host ('none   '+$f) }
}
Write-Host '--- data dir now ---'
Get-ChildItem $dst | ForEach-Object { Write-Host ('  '+$_.Name+'  ('+$_.Length+' B)') }
