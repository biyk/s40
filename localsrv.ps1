$ErrorActionPreference='Continue'
$log='C:\Users\Public\steam_agent_log.txt'
function Log($m){ "$((Get-Date -Format s))  $m"|Out-File $log -Append -Encoding utf8; Write-Host $m }
Log '=== LOCAL STEAM SERVER PROBE (27060) ==='
$eps = 'http://localhost:27060/localserver/GetAuthSessionForWeb','http://localhost:27060/localserver/','http://127.0.0.1:27060/localserver/GetAuthSessionForWeb'
foreach($e in $eps){
  try{
    $r=Invoke-WebRequest -Uri $e -UseBasicParsing -TimeoutSec 8
    Log ("EP=$e STATUS=" + $r.StatusCode)
    $body=$r.Content
    if($body.Length -gt 400){$body=$body.Substring(0,400)}
    Log ('  body=' + $body)
  }catch{
    Log ("EP=$e ERR=" + $_.Exception.Message)
  }
}
Log '=== ports listening by steam ==='
$conns = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -in 27060,8080 }
if($conns){ $conns | ForEach-Object { Log ('  listen ' + $_.LocalAddress + ':' + $_.LocalPort) } } else { Log '  no 27060/8080 listener' }
