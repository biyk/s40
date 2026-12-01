# probe_now2.ps1 (ASCII only) - what is alive right now: game processes under steamapps\common,
# StateFlags of installed manifests, and the tail of content_log (launch related lines only).
$ErrorActionPreference='Continue'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$root='C:\Program Files (x86)\Steam'
'--- processes with path under steamapps\common ---'
foreach($p in (Get-Process -ErrorAction SilentlyContinue)){
  try{ if($p.Path -and $p.Path.StartsWith($root+'\steamapps\common',[StringComparison]::OrdinalIgnoreCase)){ Write-Host ('  pid='+$p.Id+' name='+$p.Name+' path='+$p.Path+' title="'+$p.MainWindowTitle+'"') } }catch{ Write-Host ('  (path denied) '+$p.Id+' '+$p.Name) }
}
'--- manifests ---'
Get-ChildItem (Join-Path $root 'steamapps') -Filter 'appmanifest_*.acf' | ForEach-Object {
  $c=Get-Content $_.FullName -Raw -Encoding UTF8
  $id=[regex]::Match($c,'"appid"\s+"(\d+)"').Groups[1].Value
  $st=[regex]::Match($c,'"StateFlags"\s+"(\d+)"').Groups[1].Value
  $nm=[regex]::Match($c,'"name"\s+"([^"]*)"').Groups[1].Value
  $inst=[regex]::Match($c,'"installdir"\s+"([^"]*)"').Groups[1].Value
  Write-Host ('  appid='+$id+' flags='+$st+' installdir='+$inst+' name='+$nm)
}
'--- content_log: last 25 lines mentioning launch/run/apperror ---'
$log=Join-Path $root 'logs\content_log.txt'
if(Test-Path $log){
  $t=Get-Content $log -Encoding UTF8 -Tail 400
  $t | Where-Object { $_ -match 'run|Launch|AppError|executable' } | Select-Object -Last 25 | ForEach-Object { Write-Host ('  '+$_) }
}
'--- steam_ui_once_log tail (last 25) ---'
$ul='C:\Users\Name\Desktop\s40\data\steam_ui_once_log.txt'
if(Test-Path $ul){ Get-Content $ul -Encoding UTF8 -Tail 25 | ForEach-Object { Write-Host ('  '+$_) } }
