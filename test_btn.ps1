# test_btn.ps1 (ASCII only) - OFFLINE regression test for the blue-button algorithm:
# runs the same "lowest solid blue run" logic as SteamOnceUI.ps1 against a saved PNG instead of
# the live screen, so detector changes can be checked without touching Steam.
#   powershell -File test_btn.ps1 -Path data\shots\newwin_front.png -x 650 -y 440 -w 620 -h 420
param(
  [Parameter(Mandatory=$true)][string]$Path,
  [int]$x=0,[int]$y=0,[int]$w=648,[int]$h=243,
  [int]$MinW=60,[int]$MaxW=300,
  [string]$Expect='none'   # 'none' = button must NOT be found; or "X,Y" = expected center (tolerance 6 px)
)
Add-Type -AssemblyName System.Drawing
function Test-Blue($c){ return ($c.B -gt 150 -and ($c.B - $c.R) -gt 60 -and ($c.B - $c.G) -gt 30 -and $c.R -lt 150) }
function Get-BlueRuns($bmp,[int]$w,[int]$y){
  $runs=@(); $s=-1; $last=-1
  for($px=0;$px -lt $w;$px++){
    if(Test-Blue ($bmp.GetPixel($px,$y))){ if($s -lt 0){ $s=$px }; $last=$px }
    elseif($s -ge 0 -and ($px-$last) -gt 3){ $runs+=,@{x1=$s;x2=$last}; $s=-1 }
  }
  if($s -ge 0){ $runs+=,@{x1=$s;x2=$last} }
  return ,$runs
}
function Find-BlueButton($bmp,[int]$w,[int]$ht,[int]$x0,[int]$y0,[int]$minW,[int]$maxW){
  for($py=$ht-1;$py -ge 0;$py--){
    foreach($rn in (Get-BlueRuns $bmp $w $py)){
      $bw=$rn.x2-$rn.x1
      if($bw -lt $minW -or $bw -gt $maxW){ continue }
      $top=$py; $guard=[Math]::Min($py,80)
      while($top -gt 0 -and ($py-$top) -lt $guard){
        $hit=0; $samples=0
        for($qx=$rn.x1;$qx -le $rn.x2;$qx+=4){ $samples++; if(Test-Blue ($bmp.GetPixel($qx,$top-1))){ $hit++ } }
        if($samples -eq 0 -or ($hit/$samples) -lt 0.15){ break }
        $top--
      }
      $bh=$py-$top+1
      if($bh -lt 14){ continue }
      $blue=0; $tot=0
      for($ry=$top;$ry -le $py;$ry++){
        for($qx=$rn.x1;$qx -le $rn.x2;$qx+=3){ $tot++; if(Test-Blue ($bmp.GetPixel($qx,$ry))){ $blue++ } }
      }
      if($tot -eq 0 -or ($blue/$tot) -lt 0.5){ continue }
      return @{ x=$x0+[int](($rn.x1+$rn.x2)/2); y=$y0+[int](($top+$py)/2); w=$bw; h=$bh }
    }
  }
  return $null
}
if(-not (Test-Path $Path)){ Write-Host ('no such file: '+$Path); exit 2 }
$full=New-Object System.Drawing.Bitmap($Path)
if($x -lt 0){ $x=0 }; if($y -lt 0){ $y=0 }
if($x+$w -gt $full.Width){ $w=$full.Width-$x }
if($y+$h -gt $full.Height){ $h=$full.Height-$y }
# crop the region first: the scanner works in BITMAP-LOCAL pixels (same as Get-RegionBmp on screen)
$region=$full.Clone((New-Object System.Drawing.Rectangle($x,$y,$w,$h)),[System.Drawing.Imaging.PixelFormat]::DontCare)
$b=Find-BlueButton $region $w $h $x $y $MinW $MaxW
$region.Dispose(); $full.Dispose()
$src=Split-Path $Path -Leaf
if(-not $b){
  Write-Host ($src+': BUTTON NOT FOUND in rect '+$x+','+$y+' '+$w+'x'+$h)
  if($Expect -eq 'none'){ Write-Host 'RESULT: PASS (expected none)'; exit 0 }
  Write-Host ('RESULT: FAIL (expected '+$Expect+')'); exit 1
}
Write-Host ($src+': BUTTON FOUND @'+$b.x+','+$b.y+' size='+$b.w+'x'+$b.h)
if($Expect -eq 'none'){ Write-Host 'RESULT: FAIL (expected no button, got one)'; exit 1 }
$e=$Expect -split ','
$dx=[Math]::Abs($b.x-[int]$e[0]); $dy=[Math]::Abs($b.y-[int]$e[1])
if($dx -le 6 -and $dy -le 6){ Write-Host ('RESULT: PASS (expected '+$Expect+', off '+$dx+','+$dy+')'); exit 0 }
Write-Host ('RESULT: FAIL (expected '+$Expect+', off '+$dx+','+$dy+')'); exit 1
