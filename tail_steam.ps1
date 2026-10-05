# tail_steam.ps1 (ASCII only) - tail Steam's own logs and show steam processes, to see HOW Steam
# stopped (clean exit vs crash). Paths with "(x86)" must not be typed inline in a shell, hence this file.
param([int]$Lines = 25)
'=== steam-ish processes ==='
$ps = @(Get-Process | Where-Object { $_.ProcessName -match 'steam|GameOverlay' })
if($ps.Count -eq 0){ '  (none - Steam is NOT running)' }
foreach($p in $ps){
  $st = try { $p.StartTime } catch { '?' }
  '  pid=' + $p.Id + ' ' + $p.ProcessName + ' start=' + $st
}
$root = 'C:\Program Files (x86)\Steam\logs'
foreach($f in 'content_log.txt','steamclient_log.txt','launcher_log.txt','runscript_log.txt'){
  $path = Join-Path $root $f
  if(Test-Path $path){
    ''
    '===== last ' + $Lines + ' lines of ' + $f + ' (mtime ' + (Get-Item $path).LastWriteTime + ') ====='
    Get-Content $path -Tail $Lines -Encoding UTF8
  }
}
