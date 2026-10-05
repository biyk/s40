$steam = 'C:\Program Files (x86)\Steam'
foreach ($d in @('appcache\librarycache','appcache\stats','userdata\82736092\config\librarycache','config')) {
  $p = Join-Path $steam $d
  if (Test-Path $p) {
    $n = @(Get-ChildItem $p -File -ErrorAction SilentlyContinue).Count
    Write-Host ($d + '  -> files=' + $n)
  } else { Write-Host ($d + '  -> MISSING') }
}

$p = Join-Path $steam 'appcache\librarycache'
if (Test-Path $p) {
  Write-Host 'sample librarycache names:'
  Get-ChildItem $p -File | Select-Object -First 8 | ForEach-Object { Write-Host ('  ' + $_.Name) }
}

$lc = Join-Path $steam 'config\localconfig.vdf'
if (Test-Path $lc) {
  $c = Get-Content $lc -Raw
  $lastPlayed = [regex]::Matches($c,'"LastPlayed"\s+"')
  $gamesub = [regex]::Match($c,'"(Apps)"\s*\{')
  Write-Host ('localconfig.vdf size=' + (Get-Item $lc).Length + '  LastPlayed count=' + $lastPlayed.Count)
} else { Write-Host 'localconfig.vdf MISSING' }
