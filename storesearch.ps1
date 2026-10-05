[Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072
$log='C:\Users\Public\steam_agent_log.txt'
function Log($m){ "$((Get-Date -Format s))  $m"|Out-File $log -Append -Encoding utf8; Write-Host $m }
$names=@('**','001 Game Creator Demo','0101','027','03.04','03.04 Demo','0.5%','0Gravity')
foreach($n in $names){
  $u='https://store.steampowered.com/api/storesearch/?term=' + [uri]::EscapeDataString($n) + '&l=english&cc=US'
  try{
    $r=Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 20
    $j=$r.Content | ConvertFrom-Json
    $hit=$j.items | Where-Object { $_.name -eq $n } | Select-Object -First 1
    if(-not $hit){ $hit=$j.items | Select-Object -First 1 }
    $id=$hit.id; if(-not $id){$id=$hit.appid}
    Log ("NAME='$n' -> id=" + $id + " found_name='" + $hit.name + "'")
  }catch{
    Log ("NAME='$n' ERR=" + $_.Exception.Message)
  }
}
