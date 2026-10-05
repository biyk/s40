$apps = 'C:\Program Files (x86)\Steam\steamapps'
Write-Host '--- appmanifest_*.acf (StateFlags: 4=installed, 1026/other=installing) ---'
Get-ChildItem $apps -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | ForEach-Object {
  $c = Get-Content $_.FullName -Raw
  $id = [regex]::Match($c,'"appid"\s+"(\d+)"').Groups[1].Value
  $nm = [regex]::Match($c,'"name"\s+"([^"]*)"').Groups[1].Value
  $fl = [regex]::Match($c,'"StateFlags"\s+"(\d+)"').Groups[1].Value
  $sz = [regex]::Match($c,'"SizeOnDisk"\s+"(\d+)"').Groups[1].Value
  $st = if($fl -eq '4'){'INSTALLED'}else{'installing/other'}
  Write-Host ('appid=' + $id + '  flags=' + $fl + '  [' + $st + ']  size=' + $sz + '  name=' + $nm)
}
Write-Host '--- folders under steamapps\common ---'
$common = Join-Path $apps 'common'
Get-ChildItem $common -Directory -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ('  ' + $_.Name) }
