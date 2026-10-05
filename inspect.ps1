function Show($name,$n){
  $p = 'C:\Users\Public\' + $name
  '======== ' + $name + ' ========'
  if(Test-Path $p){
    $c = Get-Content $p
    'lines=' + $c.Count + ' bytes=' + (Get-Item $p).Length
    $c | Select-Object -First $n
  } else { '(missing)' }
}
Show 'games.txt' 15
Show 'uia.txt' 30
Show 'verify.txt' 30
Show 's1c.txt' 30
Show 'listgames.ps1' 60
