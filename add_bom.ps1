# add_bom.ps1 (ASCII only) - re-save scripts as UTF-8 WITH BOM so PS 5.1 parses Cyrillic literals.
# WHY AUTO-DISCOVERY (13.10): a hand-kept list is a trap - the new disk_trim.ps1 was not added to it,
# the BOM was stripped by the IDE, and the operator got "Unexpected token )" on the very first run.
# Now EVERY .ps1 in this folder that needs a BOM gets one, so a new script can't be forgotten.
# Usage: add_bom.ps1                       -> every root .ps1 that needs it
#        add_bom.ps1 -Paths a.ps1,b.ps1    -> force exactly these files
param([string]$Paths)
# NOTE: with `-File add_bom.ps1 -Paths a,b` PowerShell binds the WHOLE "a,b" as one string, so split here.
$root= if($PSScriptRoot){ $PSScriptRoot } else { 'C:\Users\Name\Desktop\s40' }
if($Paths){
  $files=@($Paths -split ',' | ForEach-Object { (Resolve-Path $_.Trim()).Path })
} else {
  $strict=New-Object System.Text.UTF8Encoding($false,$true)
  $files=@()
  foreach($f in @(Get-ChildItem -LiteralPath $root -Filter '*.ps1' -File)){
    $b=[System.IO.File]::ReadAllBytes($f.FullName)
    if($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF){ continue }
    $s=''; $ok=$true
    try{ $s=$strict.GetString($b) }catch{ $ok=$false }
    if(-not $ok){
      # never rewrite bytes we cannot decode - that would destroy the file (a CP1251 legacy script)
      Write-Host ($f.FullName+' -> SKIPPED: not valid UTF-8, convert by hand'); continue
    }
    if($s -notmatch '[^\x00-\x7F]'){ continue }   # pure ASCII parses fine without a BOM
    $files+=$f.FullName
  }
}
$enc=New-Object System.Text.UTF8Encoding($true)
foreach($f in $files){
  $txt=[System.IO.File]::ReadAllText($f,[System.Text.Encoding]::UTF8)
  [System.IO.File]::WriteAllText($f,$txt,$enc)
  $bytes=[System.IO.File]::ReadAllBytes($f)
  Write-Host ($f+' -> BOM='+($(if($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF){'yes'}else{'NO'})))
}
if($files.Count -eq 0){ Write-Host 'add_bom: BOM not needed anywhere (every Cyrillic script has one)' }
