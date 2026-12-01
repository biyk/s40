# probe_steam_alive.ps1 -- is the Steam client actually alive, and what does its log say right now
$ErrorActionPreference='Continue'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
Write-Output '--- steam* processes ---'
foreach($p in (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(steam|steamwebhelper|GameOverlayUI|steamerrorhandler)' })){
  $ws=[Math]::Round($p.WorkingSet64/1MB,0); $th=0; try{ $th=$p.Threads.Count }catch{}
  $st='?'; try{ $st=$p.StartTime.ToString('HH:mm:ss') }catch{}
  $rs='?'; try{ $rs=$p.Responding }catch{}
  Write-Output ('  pid='+$p.Id+' '+$p.ProcessName+' wsMB='+$ws+' threads='+$th+' start='+$st+' responding='+$rs) }
$st=@(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^steam' })
Write-Output ('  steam* count = '+$st.Count)
Write-Output '--- steam.exe itself ---'
$s=@(Get-Process -Name steam -ErrorAction SilentlyContinue)
Write-Output ('  steam.exe count = '+$s.Count)
Write-Output '--- log tails ---'
foreach($f in 'C:\Program Files (x86)\Steam\logs\console_log.txt','C:\Program Files (x86)\Steam\logs\content_log.txt'){
  if(Test-Path $f){
    Write-Output ('  == '+(Split-Path $f -Leaf)+' mtime='+((Get-Item $f).LastWriteTime.ToString('HH:mm:ss')))
    foreach($l in (Get-Content $f -Tail 8 -Encoding UTF8)){ Write-Output ('     '+$l) } } }
