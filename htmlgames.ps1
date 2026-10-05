$ErrorActionPreference='Continue'
[Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor 3072
$sid='76561198043001820'
$log='C:\Users\Public\steam_agent_log.txt'
function Log($m){ "$((Get-Date -Format s))  $m"|Out-File $log -Append -Encoding utf8; Write-Host $m }

Log '=== OWN SESSION ==='
Log ('proc_session=' + [System.Diagnostics.Process]::GetCurrentProcess().SessionId)

Log '=== ROUTE A2: public HTML games page (no key) ==='
$urls = @(
 "https://steamcommunity.com/profiles/$sid/games/?numpages=10",
 "https://steamcommunity.com/profiles/$sid/games/"
)
foreach($u in $urls){
  try{
    $r=Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 25 -Headers @{ 'User-Agent'='Mozilla/5.0'; 'Accept-Language'='en' }
    Log ("URL=$u STATUS=" + $r.StatusCode + " LEN=" + $r.Content.Length)
    $isLogin = $r.Content -match 'Sign In' -and $r.Content -notmatch 'game_row'
    $rows = ([regex]'class="game_row"').Matches($r.Content).Count
    Log ("  game_row_count=$rows looksLikeLoginWall=$isLogin")
    if($rows -gt 0 -or -not $isLogin){
      $r.Content | Out-File 'C:\Users\Public\gamespage.html' -Encoding utf8
      Log '  saved gamespage.html'
    }
  }catch{
    Log ("URL=$u ERR=" + $_.Exception.Message)
  }
}
