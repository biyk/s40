# probe_acf2.ps1 -- dump an appmanifest without the huge FileMap block
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File probe_acf2.ps1 [-AppId 2238290]
param([int]$AppId=2238290)
$dir='C:\Program Files (x86)\Steam\steamapps'
$m=Join-Path $dir ('appmanifest_'+$AppId+'.acf')
if(-not (Test-Path -LiteralPath $m)){ Write-Output ('NO MANIFEST: '+$m); Get-ChildItem $dir 'appmanifest_*.acf' | ForEach-Object { Write-Output ('  have: '+$_.Name) }; exit 1 }
$raw=Get-Content -LiteralPath $m -Raw -Encoding UTF8
$cut=[regex]::Replace($raw,'(?s)"FileMap".*','"FileMap" <elided>')
Write-Output $cut
Write-Output '--- first FileMap paths (to see if they include the nested folder) ---'
$fm=[regex]::Match($raw,'(?s)"FileMap"(.*)').Groups[1].Value
$paths=[regex]::Matches($fm,'"([A-Za-z0-9_ .\-/\\\\]+\.(exe|dll|dat|txt|ini|assets|resS|resource|bin|cfg))"') | Select-Object -First 12
foreach($p in $paths){ Write-Output ('  '+$p.Groups[1].Value) }
