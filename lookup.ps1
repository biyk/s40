$csv='C:\Users\Name\Desktop\appinfo_games.csv'
$data = Get-Content $csv
$names=@('**','001 Game Creator Demo','0101','027','03.04','03.04 Demo','0.5%','0Gravity','ON35HO7','0X13 Demo')
foreach($n in $names){
  $pat = '^\d+,\s*' + [regex]::Escape($n) + '$'
  $all = $data | Where-Object { $_ -match $pat }
  "NAME='$n' matches=$($all.Count)"
  $all | Select-Object -First 4 | ForEach-Object { "   " + $_ }
}
