$ErrorActionPreference = 'SilentlyContinue'
$log = 'C:\Users\Public\steam_agent_log.txt'
function Log($m){ "$((Get-Date -Format s))  $m" | Out-File $log -Append -Encoding utf8; Write-Host $m }

Log '=== ENV CHECK ==='
Log ('whoami=' + (whoami))
Log ('steam_pid=' + (Get-Process steam).Id + ' session=' + (Get-Process steam).SessionId)
Log ('SteamExe=' + (Test-Path 'C:\Program Files (x86)\Steam\Steam.exe'))

# Route A feasibility: try GetOwnedGames without key -> expect 401; confirm network to API works
Log '=== ROUTE A PROBE ==='
try{
  $r = Invoke-WebRequest -Uri 'https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/?steamid=76561198043001820&format=json' -UseBasicParsing -TimeoutSec 20
  Log ('nokey_status=' + $r.StatusCode)
  Log ('nokey_body=' + $r.Content.Substring(0,[Math]::Min(200,$r.Content.Length)))
} catch {
  Log ('nokey_err=' + $_.Exception.Message)
}
