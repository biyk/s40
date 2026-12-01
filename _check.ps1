# _check.ps1 (ASCII only) - syntax + config + encoding guard for every script in the project.
$root='C:\Users\Name\Desktop\s40'
function Chk($f){
  if(-not (Test-Path $f)){ 'MISSING: '+$f; return }
  $e=$null
  [void][System.Management.Automation.Language.Parser]::ParseFile($f,[ref]$null,[ref]$e)
  if($e.Count -eq 0){ 'PARSE OK   '+(Split-Path $f -Leaf) }
  else { $e | ForEach-Object { 'PARSE ERR '+(Split-Path $f -Leaf)+' line '+$_.Extent.StartLineNumber+': '+$_.Message } }
}
# PARSE GUARD - auto-discovery, same reasoning as add_bom.ps1 (13.10): a hand-kept list silently
# forgets every new script, and the operator learns about the syntax error first. The three critical
# files are checked FIRST so the important verdicts are on top of the output.
foreach($n in 'SteamOnceUI.ps1','run_ui.ps1','add_bom.ps1'){ Chk (Join-Path $root $n) }
foreach($f in (Get-ChildItem $root -Filter *.ps1 -File | Sort-Object Name)){
  if($f.Name -in @('SteamOnceUI.ps1','run_ui.ps1','add_bom.ps1')){ continue }
  Chk $f.FullName
}
try{ $null=Get-Content (Join-Path $root 'steam_config.json') -Raw -Encoding UTF8 | ConvertFrom-Json; 'JSON OK' }
catch{ 'JSON ERR: '+$_.Exception.Message }
# ENCODING GUARD: a .ps1 containing non-ASCII bytes MUST be UTF-8 WITH BOM, otherwise PowerShell 5.1
# reads it as ANSI and Cyrillic literals destroy the parse (the classic "148 errors" incident).
$bad=@()
foreach($f in (Get-ChildItem $root -Filter *.ps1 -File)){
  $b=[System.IO.File]::ReadAllBytes($f.FullName)
  $bom=($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
  $nonAscii=$false
  for($i=0;$i -lt $b.Length;$i++){ if($b[$i] -gt 127){ $nonAscii=$true; break } }
  if($nonAscii -and -not $bom){ $bad+=$f.Name }
}
if($bad.Count -eq 0){ 'ENCODING OK (every Cyrillic script has a BOM)' }
else { 'ENCODING WARN - add BOM (add_bom.ps1): '+($bad -join ', ') }
# ENTRY-POINT GUARD: run_ui.ps1 / add_bom.ps1 / _check.ps1 must stay PURE ASCII on purpose. The IDE
# strips the BOM from every .ps1 it re-saves, and a Cyrillic launcher without BOM does not even parse
# (13.10: the operator's run died in run_ui.ps1 line 47). An ASCII entry point survives it and then
# heals the BOM of everything else before starting the cycle.
foreach($n in 'run_ui.ps1','add_bom.ps1','_check.ps1'){
  $p=Join-Path $root $n
  if(-not(Test-Path $p)){ 'MISSING: '+$n; continue }
  $b=[System.IO.File]::ReadAllBytes($p); $na=$false
  for($i=0;$i -lt $b.Length;$i++){ if($b[$i] -gt 127){ $na=$true; break } }
  if($na){ 'ASCII GUARD FAIL (entry point must be Cyrillic-free): '+$n } else { 'ASCII OK   '+$n }
}
