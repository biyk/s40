$lc='C:\Program Files (x86)\Steam\userdata\82736092\config\localconfig.vdf'
$cfg='C:\Program Files (x86)\Steam\config\config.vdf'
$lic='C:\Program Files (x86)\Steam\userdata\82736092\config\licensecache'
'=== localconfig.vdf first 40 lines ==='
Get-Content $lc -TotalCount 40
'=== key occurrences in localconfig.vdf ==='
$c=Get-Content $lc -Raw
foreach($k in 'LastPlayed','Playtime','RecentApps','"apps"','AutoRunGameFromSave','LaunchOptions','"UserLocalConfigStore"','Language'){
  $n=([regex][regex]::Escape($k)).Matches($c).Count
  "$k => $n"
}
'=== config.vdf: Apps / LastPlayed / Playtime counts ==='
$cc=Get-Content $cfg -Raw
foreach($k in '"Apps"','LastPlayed','Playtime','"Steam"','language'){
  $n=([regex][regex]::Escape($k)).Matches($cc).Count
  "$k => $n"
}
'=== licensecache head (hexdump 64) ==='
$bytes=[System.IO.File]::ReadAllBytes($lic)
'len='+$bytes.Length
($bytes[0..63] | ForEach-Object { $_.ToString('x2') }) -join ' '
$asc=-join ($bytes[0..200] | ForEach-Object { if($_ -ge 32 -and $_ -lt 127){[char]$_}else{'.'} })
'ascii='+$asc
