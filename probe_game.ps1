# probe_game.ps1 -- is the game process alive (by NAME, no Path access -> works unelevated) + playtime
param([string]$NameFilter='150|Memory|Lane|Unity|Floors')
Write-Output '--- processes matching name ---'
foreach($p in (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match $NameFilter })){
  Write-Output ('  pid='+$p.Id+' name='+$p.ProcessName+' start='+$p.StartTime+' cpu='+[Math]::Round($p.CPU,1)) }
Write-Output '--- Steam windows ---'
Add-Type -AssemblyName System.Windows.Forms
foreach($p in (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'Steam|steamwebhelper|GameOverlay' })){
  foreach($hw in @($p.MainWindowTitle)){ if($hw){ Write-Output ('  pid='+$p.Id+' '+$p.ProcessName+' title='+$hw) } } }
Write-Output '--- localconfig playtime for 2238290 ---'
$lc='C:\Program Files (x86)\Steam\config\localconfig.vdf'
if(Test-Path $lc){
  $t=Get-Content $lc -Raw -Encoding UTF8
  foreach($m in [regex]::Matches($t,'"2238290"[\s\S]{0,400}?\}')){ Write-Output ('  '+($m.Value -replace "`r?`n|[\t ]+",' ')) } }
Write-Output '--- manifest state ---'
$acf='C:\Program Files (x86)\Steam\steamapps\appmanifest_2238290.acf'
$t=Get-Content $acf -Raw -Encoding UTF8
foreach($k in 'StateFlags','LastPlayed','Playtime'){ $m=[regex]::Match($t,'"'+$k+'"\s+"([^"]*)"'); if($m.Success){ Write-Output ('  '+$k+' = '+$m.Groups[1].Value) } }
