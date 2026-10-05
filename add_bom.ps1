# add_bom.ps1 (ASCII only) - re-save scripts as UTF-8 WITH BOM so PS 5.1 parses Cyrillic literals.
# Usage: add_bom.ps1                       -> the default list below
#        add_bom.ps1 -Paths a.ps1,b.ps1    -> only these files
param([string[]]$Paths)
$files= if($Paths){ @($Paths | ForEach-Object { (Resolve-Path $_).Path }) } else { @('C:\Users\Name\Desktop\s40\SteamOnceUI.ps1','C:\Users\Name\Desktop\s40\run_ui.ps1') }
$enc=New-Object System.Text.UTF8Encoding($true)
foreach($f in $files){
  $txt=[System.IO.File]::ReadAllText($f,[System.Text.Encoding]::UTF8)
  [System.IO.File]::WriteAllText($f,$txt,$enc)
  $bytes=[System.IO.File]::ReadAllBytes($f)
  Write-Host ($f+' -> BOM='+($(if($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF){'yes'}else{'NO'})))
}
