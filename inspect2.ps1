$steam = 'C:\Program Files (x86)\Steam'

Write-Host '=== listening ports 27060-27065 (client local server?) ==='
$conns = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -ge 27060 -and $_.LocalPort -le 27066 }
if ($conns) { $conns | ForEach-Object { Write-Host ('  LISTEN ' + $_.LocalAddress + ':' + $_.LocalPort) } } else { Write-Host '  none' }

Write-Host '=== appcache top-level files ==='
Get-ChildItem (Join-Path $steam 'appcache') -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending | ForEach-Object { Write-Host ('  ' + [math]::Round($_.Length/1KB,0) + 'KB  ' + $_.Name) }
Write-Host '=== appcache dirs ==='
Get-ChildItem (Join-Path $steam 'appcache') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ('  dir: ' + $_.Name) }

Write-Host '=== config top-level (biggest 20) ==='
Get-ChildItem (Join-Path $steam 'config') -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending | Select-Object -First 20 | ForEach-Object { Write-Host ('  ' + [math]::Round($_.Length/1KB,0) + 'KB  ' + $_.Name) }

Write-Host '=== userdata 82736092\config (biggest 20) ==='
$ud = Join-Path $steam 'userdata\82736092\config'
Get-ChildItem $ud -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending | Select-Object -First 20 | ForEach-Object { Write-Host ('  ' + [math]::Round($_.Length/1KB,0) + 'KB  ' + $_.Name) }

Write-Host '=== stats.csv? ==='
$st = Join-Path $steam 'appcache\stats.csv'
if (Test-Path $st) { Get-Content $st -TotalCount 4; Write-Host ('  total lines: ' + @(Get-Content $st).Count) } else { Write-Host '  no appcache\stats.csv' }
