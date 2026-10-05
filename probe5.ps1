$f = 'C:\Program Files (x86)\Steam\appcache\librarycache\assetcache.vdf'
if (-not (Test-Path $f)) { Write-Host 'assetcache MISSING'; exit }
$b = [System.IO.File]::ReadAllBytes($f)
Write-Host ('size=' + $b.Length)
$hex = (($b[0..7]) | ForEach-Object { $_.ToString('X2') }) -join ' '
Write-Host ('first8=' + $hex)
$ascii = [System.Text.Encoding]::UTF8.GetString($b)
$clean = ($ascii -replace '[^\x20-\x7E]', '.')
Write-Host ('--- head 1200 ---')
Write-Host ($clean.Substring(0, [Math]::Min(1200, $clean.Length)))
$appids = [regex]::Matches($ascii, '\b\d{4,8}\b') | ForEach-Object { $_.Value } | Sort-Object -Unique
Write-Host ('distinct numeric tokens (len 4-8) = ' + $appids.Count)
