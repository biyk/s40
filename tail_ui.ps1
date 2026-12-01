# tail_ui.ps1 (ASCII only) - last N lines of the cycle log (the elevated child writes there).
# Opens with FileShare=ReadWrite on purpose: plain Get-Content asks FileShare.Read, which BLOCKS
# the running cycle from appending its next log line while we read (a reader must never lock the
# writer - that exact collision killed a 50-round run).
param([int]$N=30)
$p='C:\Users\Name\Desktop\s40\data\steam_ui_once_log.txt'
$lines=@()
for($t=1;$t -le 5 -and $lines.Count -eq 0;$t++){
  try{
    $fs=[System.IO.File]::Open($p,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::ReadWrite)
    try{ $sr=New-Object System.IO.StreamReader($fs,[System.Text.Encoding]::UTF8); $lines=@($sr.ReadToEnd() -split "`r?`n"); $sr.Dispose() } finally { $fs.Dispose() }
  } catch { Start-Sleep -Milliseconds 200 }
}
if($lines.Count -eq 0){ Write-Host ('cannot read '+$p); exit 1 }
$tail=@($lines | Where-Object { $_ -ne '' } | Select-Object -Last $N)
foreach($l in $tail){ Write-Host ([string]$l) }
