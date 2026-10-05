$root = 'C:\Program Files (x86)\Steam'
Write-Host ('steam_root = ' + $root)
Write-Host ('steamapps exists: ' + (Test-Path (Join-Path $root 'steamapps')))
$mf = @(Get-ChildItem (Join-Path $root 'steamapps') -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)
Write-Host ('manifest count in root steamapps: ' + $mf.Count)
foreach ($m in $mf) { Write-Host ('  ' + $m.Name) }

# libraryfolders: which drives hold libraries
$lf = Join-Path $root 'steamapps\libraryfolders.vdf'
if (Test-Path $lf) {
  Write-Host '--- libraryfolders.vdf paths ---'
  (Get-Content $lf -Raw) | Select-String -Pattern '"path"\s+"([^"]+)"' -AllMatches | ForEach-Object { $_.Matches } | ForEach-Object { Write-Host ('  ' + $_.Groups[1].Value) }
}

# Any steamui / running check
$win = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'steam' } | Select-Object -ExpandProperty Name)
Write-Host ('steam procs: ' + ($win -join ','))
