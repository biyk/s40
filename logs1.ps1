$dir='C:\Program Files (x86)\Steam\logs'
'=== logs folder (by mtime desc) ==='
Get-ChildItem $dir -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 25 Length,LastWriteTime,Name | Format-Table -Auto | Out-String -Width 200
$appid='3609170'
'=== grep appid 3609170 across logs ==='
Get-ChildItem $dir -File -ErrorAction SilentlyContinue | ForEach-Object {
  $f=$_.FullName
  try{
    $hits = Select-String -Path $f -Pattern $appid -SimpleMatch -ErrorAction SilentlyContinue
    foreach($h in $hits){ "[$($_.Name)] L$($h.LineNumber): $($h.Line.Trim())" }
  }catch{}
} | Select-Object -First 60
