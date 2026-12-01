# probe_green2.ps1 (ASCII only) - exact colors of the OK button of the captured Steam dialog, and a
# tight bbox of green pixels restricted to the bottom band (where buttons live).
param([string]$Png='')
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
if(-not $Png){ $Png=@(Get-ChildItem 'C:\Users\Name\Desktop\s40\data\shots' -Filter '*_steamdlg.png' | Sort-Object LastWriteTime -Descending)[0].FullName }
'png: '+$Png
$b=New-Object System.Drawing.Bitmap($Png)
foreach($pt in @(@(349,452),@(320,452),@(400,452),@(349,440),@(349,465),@(300,452),@(430,452),@(349,300),@(100,60))){
  $c=$b.GetPixel($pt[0],$pt[1])
  Write-Host ('  @'+$pt[0]+','+$pt[1]+' rgb='+$c.R+','+$c.G+','+$c.B+' hex='+('{0:X2}{1:X2}{2:X2}' -f $c.R,$c.G,$c.B))
}
# tight scan of the bottom 120 rows only
$h0=$b.Height-120
$minx=99999;$miny=99999;$maxx=-1;$maxy=-1;$n=0
for($y=$h0;$y -lt $b.Height;$y++){
  for($x=0;$x -lt $b.Width;$x++){
    $c=$b.GetPixel($x,$y); $g=[int]$c.G; $r=[int]$c.R; $bl=[int]$c.B
    if($g -gt 120 -and ($g-$bl) -gt 50 -and ($r-$g) -lt 40 -and $bl -lt 110){
      $n++; if($x -lt $minx){$minx=$x}; if($x -gt $maxx){$maxx=$x}; if($y -lt $miny){$miny=$y}; if($y -gt $maxy){$maxy=$y}
    }
  }
}
'green in bottom band: n='+$n
if($n -gt 0){
  'bbox x '+$minx+'..'+$maxx+' w='+($maxx-$minx+1)+'  y '+$miny+'..'+$maxy+' h='+($maxy-$miny+1)
  'center '+([int](($minx+$maxx)/2))+','+([int](($miny+$maxy)/2))
}
