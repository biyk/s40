# test_btn.ps1 (ASCII only) - OFFLINE regression test for the accent-button algorithm.
# It loads THE SAME scanner the cycle runs (compiled C# in blue_btn.ps1) and applies it to a saved
# PNG instead of the live screen, so detector changes can be checked without touching Steam.
# Also prints scan time: a scan of a rect with NO button must be milliseconds, not minutes
# (PowerShell-based scanning took 215 s and froze every wait-loop in the production cycle).
#   powershell -File test_btn.ps1 -Path data\shots\newwin_front.png -x 650 -y 440 -w 620 -h 420 -Expect none
#   powershell -File test_btn.ps1 -Path <shot> -x -y -w -h -Expect "X,Y"      (tolerance 6 px)
#   -Mode 0 blue (default) | 1 green | 2 blue-or-green
#   -MinH  minimum block HEIGHT in px (default 14 = the old hard floor). A thin block is a TEXT line,
#          not a button; the cycle now asks for >= ui.install_wait.dialog_min_button_h (22).
param(
  [Parameter(Mandatory=$true)][string]$Path,
  [int]$x=0,[int]$y=0,[int]$w=648,[int]$h=243,
  [int]$MinW=60,[int]$MaxW=300,[int]$Mode=0,[int]$MinH=14,
  [string]$Expect='none'   # 'none' = button must NOT be found; or "X,Y" = expected center (tolerance 6 px)
)
. (Join-Path $PSScriptRoot 'blue_btn.ps1')
if(-not (Test-Path $Path)){ Write-Host ('no such file: '+$Path); exit 2 }
$png=(Resolve-Path $Path).Path
$src=Split-Path $Path -Leaf
$sw=[Diagnostics.Stopwatch]::StartNew()
$a=[BLUE]::FindOnFile($png,$x,$y,$w,$h,$MinW,$MaxW,$Mode,$MinH)
$sw.Stop()
$ms=[Math]::Round($sw.Elapsed.TotalMilliseconds,0)
if(-not $a){
  Write-Host ($src+': BUTTON NOT FOUND in rect '+$x+','+$y+' '+$w+'x'+$h+' scan_ms='+$ms)
  if($Expect -eq 'none'){ Write-Host 'RESULT: PASS (expected none)'; exit 0 }
  Write-Host ('RESULT: FAIL (expected '+$Expect+')'); exit 1
}
$bx=[int]$a[0]; $by=[int]$a[1]
Write-Host ($src+': BUTTON FOUND @'+$bx+','+$by+' size='+[int]$a[2]+'x'+[int]$a[3]+' scan_ms='+$ms)
if($Expect -eq 'none'){ Write-Host 'RESULT: FAIL (expected no button, got one)'; exit 1 }
$e=$Expect -split ','
$dx=[Math]::Abs($bx-[int]$e[0]); $dy=[Math]::Abs($by-[int]$e[1])
if($dx -le 6 -and $dy -le 6){ Write-Host ('RESULT: PASS (expected '+$Expect+', off '+$dx+','+$dy+')'); exit 0 }
Write-Host ('RESULT: FAIL (expected '+$Expect+', off '+$dx+','+$dy+')'); exit 1
