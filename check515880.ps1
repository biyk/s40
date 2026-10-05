$acf = 'C:\Program Files (x86)\Steam\steamapps\appmanifest_515880.acf'
if (Test-Path $acf) {
  Write-Host 'MANIFEST EXISTS'
  Get-Content $acf | Select-String 'StateFlags|SizeOnDisk|BytesDownloaded|BytesToDownload|installdir'
} else {
  Write-Host 'NO MANIFEST (not installing / removed)'
}
Write-Host '--- steamapps\common listing ---'
$common = 'C:\Program Files (x86)\Steam\steamapps\common'
if (Test-Path $common) { Get-ChildItem $common | Select-Object -First 20 Name } else { Write-Host 'no common dir' }
Write-Host '--- any 001 folder? ---'
Get-ChildItem $common -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '001*' } | ForEach-Object { Write-Host $_.Name }
