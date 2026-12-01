# probe_tree.ps1 -- show the folder tree of a Steam install dir and every exe with its size
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File probe_tree.ps1 [-Dir <path>]
param([string]$Dir='C:\Program Files (x86)\Steam\steamapps\common\150floorsDemo_v2.2.3_Windows')
$ErrorActionPreference='Continue'
if(-not (Test-Path -LiteralPath $Dir)){ Write-Output ('NO DIR: '+$Dir); exit 1 }
Write-Output ('ROOT: '+$Dir)
Write-Output '--- items at root ---'
foreach($f in (Get-ChildItem -LiteralPath $Dir -Force -ErrorAction SilentlyContinue)){
  Write-Output ($(if($f.PSIsContainer){'DIR '}else{'FILE'}) + ' | ' + $f.Name + $(if(-not $f.PSIsContainer){' | '+$f.Length})) }
Write-Output '--- all directories (depth<=3) ---'
foreach($d in (Get-ChildItem -LiteralPath $Dir -Recurse -Directory -Depth 2 -ErrorAction SilentlyContinue)){
  Write-Output ('     DIR: '+$d.FullName.Substring($Dir.Length)) }
Write-Output '--- all EXE anywhere ---'
foreach($e in (Get-ChildItem -LiteralPath $Dir -Recurse -Filter '*.exe' -File -ErrorAction SilentlyContinue)){
  Write-Output ('     EXE: '+$e.FullName.Substring($Dir.Length)+' | '+$e.Length+' | '+$e.LastWriteTime) }
Write-Output '--- appmanifest of this install dir ---'
foreach($m in (Get-ChildItem (Join-Path (Split-Path $Dir -Parent) 'appmanifest_*.acf') -ErrorAction SilentlyContinue)){
  $txt=Get-Content -LiteralPath $m.FullName -Raw -Encoding UTF8
  if($txt -match [regex]::Escape('"'+(Split-Path $Dir -Leaf)+'"')){
    foreach($l in ($txt -split "`n")){ if($l -match 'installdir|launch|appid|StateFlags|SizeOnDisk|Executable'){ Write-Output ('     '+$l.Trim()) } } } }
