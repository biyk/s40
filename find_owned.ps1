$steam = 'C:\Program Files (x86)\Steam'

Write-Host '=== local client server probe (27060) ==='
foreach ($ep in @('ping', 'apps', 'servercsquery', 'appinfo', '')) {
  try {
    $u = "http://localhost:27060/" + $ep
    $r = Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 4
    $b = $r.Content
    $disp = if ($b.Length -gt 300) { $b.Substring(0,300) } else { $b }
    Write-Host ("GET /" + $ep + " -> " + $r.StatusCode + " len=" + $b.Length)
    Write-Host ("    " + $disp)
  } catch {
    Write-Host ("GET /" + $ep + " FAILED: " + $_.Exception.Message)
  }
}

Write-Host ''
Write-Host '=== biggest files in appcache (candidates for owned list) ==='
Get-ChildItem (Join-Path $steam 'appcache') -Recurse -File -ErrorAction SilentlyContinue |
  Sort-Object Length -Descending | Select-Object -First 20 |
  ForEach-Object { Write-Host ("  " + [math]::Round($_.Length/1KB,0) + " KB  " + $_.FullName) }

Write-Host ''
Write-Host '=== localconfig.vdf (launched apps live here) ==='
$lc = Join-Path $steam 'config\localconfig.vdf'
if (Test-Path $lc) { Write-Host ("  exists size=" + (Get-Item $lc).Length) } else { Write-Host '  MISSING' }

Write-Host ''
Write-Host '=== appinfo_games.csv anywhere in project? ==='
Get-ChildItem 'C:\Users\Name\Desktop\s40' -Filter '*.csv' -Recurse -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ('  ' + $_.FullName) }
