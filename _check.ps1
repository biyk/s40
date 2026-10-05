# _check.ps1 (ASCII only) - syntax + config + encoding guard for every script in the project.
$root='C:\Users\Name\Desktop\s40'
function Chk($f){
  if(-not (Test-Path $f)){ 'MISSING: '+$f; return }
  $e=$null
  [void][System.Management.Automation.Language.Parser]::ParseFile($f,[ref]$null,[ref]$e)
  if($e.Count -eq 0){ 'PARSE OK   '+(Split-Path $f -Leaf) }
  else { $e | ForEach-Object { 'PARSE ERR '+(Split-Path $f -Leaf)+' line '+$_.Extent.StartLineNumber+': '+$_.Message } }
}
Chk (Join-Path $root 'SteamOnceUI.ps1')
Chk (Join-Path $root 'run_ui.ps1')
foreach($n in 'stray_win.ps1','probe_procs.ps1','probe_newwin.ps1','probe_uninst.ps1','probe_eula.ps1','probe_crash.ps1','tail_steam.ps1','probe_elev.ps1','probe_elev_child.ps1','blue_btn.ps1','test_btn.ps1','regress.ps1','crop_ref.ps1','ls_shots.ps1','add_bom.ps1'){
  Chk (Join-Path $root $n)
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
