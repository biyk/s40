$roots = @(
 'C:\Program Files (x86)\Steam\appcache\htmlcache',
 'C:\Program Files (x86)\Steam\appcache\librarycache',
 'C:\Users\Name\AppData\Local\Steam',
 'C:\Program Files (x86)\Steam\config',
 'C:\Program Files (x86)\Steam\logs'
)
foreach($r in $roots){
  "=== $r (exists=" + (Test-Path $r) + ") ==="
  if(Test-Path $r){
    Get-ChildItem $r -Force -ErrorAction SilentlyContinue | Select-Object Mode,Length,Name | Format-Table -Auto | Out-String -Width 200 | ForEach-Object { $_ }
  }
}
"=== cookie-ish files anywhere under Steam (name match) ==="
Get-ChildItem 'C:\Program Files (x86)\Steam' -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'cookie|Cookies|LoginData|ssfn|machine_auth' } | Select-Object FullName,Length | Format-Table -Auto | Out-String -Width 200
"=== loginusers.vdf raw ==="
Get-Content 'C:\Program Files (x86)\Steam\config\loginusers.vdf' -Raw
