$lc = 'C:\Program Files (x86)\Steam\userdata\82736092\config\librarycache'
Write-Host ('path=' + $lc + '  exists=' + (Test-Path $lc))
if (Test-Path $lc) {
  $files = @(Get-ChildItem $lc -Filter '*.json' -ErrorAction SilentlyContinue)
  Write-Host ('json file count = ' + $files.Count)
  Write-Host '--- a few appid filenames ---'
  $files | Select-Object -First 8 | ForEach-Object { Write-Host ('  ' + $_.Name) }
  Write-Host '--- sample content of one json (first 900 chars) ---'
  $one = $files | Where-Object { $_.Name -eq '3609170.json' } | Select-Object -First 1
  if (-not $one) { $one = $files | Select-Object -First 1 }
  $s = Get-Content $one.FullName -Raw
  if ($s.Length -gt 900) { $s = $s.Substring(0,900) }
  Write-Host $s
}
