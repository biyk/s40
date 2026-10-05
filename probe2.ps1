$ports=53724,53725,27036
$eps=@('/localserver/GetAuthSessionForWeb','/localserver/','/','/localserver/GetAuthenticationNonce')
foreach($p in $ports){
  foreach($e in $eps){
    $u="http://127.0.0.1:$p$e"
    try{
      $r=Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 4
      $b=$r.Content; if($b.Length -gt 400){$b=$b.Substring(0,400)}
      "OK $u STATUS=$($r.StatusCode) LEN=$($r.Content.Length)"; "   body=$b"
    }catch{
      $m=$_.Exception.Message.Split("`n")[0]
      "ERR $u : $m"
    }
  }
}
