# tail steam logs around appid 3071220 launch. ASCII only.
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$logs='C:\Program Files (x86)\Steam\logs'
Get-ChildItem $logs -Filter *.txt | Sort-Object LastWriteTime -Descending | Select-Object -First 8 Name,LastWriteTime,Length | Format-Table -AutoSize
foreach($f in @('steam_log.txt','content_log.txt')){
  $p=Join-Path $logs $f
  if(Test-Path $p){
    ('===== '+$f+' tail 40 =====')
    Get-Content $p -Tail 40 | ForEach-Object { $_ }
  }
}
'===== grep 3071220 in all logs ====='
Get-ChildItem $logs -Filter *.txt -ErrorAction SilentlyContinue | ForEach-Object {
  $hits = Select-String -Path $_.FullName -Pattern '3071220' -ErrorAction SilentlyContinue | Select-Object -Last 6
  foreach($h in $hits){ $_.Name+': '+$h.Line.Trim() }
}
