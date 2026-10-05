# read-only: print appmanifest StateFlags for every installed app
$dir='C:\Program Files (x86)\Steam\steamapps'
Get-ChildItem $dir -Filter 'appmanifest_*.acf' | ForEach-Object {
  $c=Get-Content $_.FullName -Raw
  $f=[regex]::Match($c,'"StateFlags"\s+"(\d+)"').Groups[1].Value
  $n=[regex]::Match($c,'"name"\s+"([^"]*)"').Groups[1].Value
  $s=[regex]::Match($c,'"SizeOnDisk"\s+"(\d+)"').Groups[1].Value
  Write-Host ($_.Name + '  flags=' + $f + '  size=' + $s + '  name=' + $n)
}
$dl = Get-ChildItem $dir -Filter 'download' -Directory -ErrorAction SilentlyContinue
if($dl){ Get-ChildItem $dl.FullName -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ('download\ ' + $_.Name) } }
