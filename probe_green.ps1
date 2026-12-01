# probe_green.ps1 (ASCII only) - sample colors of a captured dialog PNG to design the accent-button
# predicate: print a coarse color grid + the bounding box of "green-ish" pixels.
param([string]$Png='',[int]$Step=12)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
if(-not $Png){
  $Png=@(Get-ChildItem 'C:\Users\Name\Desktop\s40\data\shots' -Filter '*_steamdlg.png' | Sort-Object LastWriteTime -Descending)[0].FullName
}
'png: '+$Png
$b=New-Object System.Drawing.Bitmap($Png)
'size: '+$b.Width+'x'+$b.Height
# bottom half only (buttons live at the bottom), coarse grid
for($y=[int]($b.Height*0.55);$y -lt $b.Height;$y+=$Step){
  $row=''
  for($x=0;$x -lt $b.Width;$x+=$Step){
    $c=$b.GetPixel($x,$y)
    $g=[int]$c.G; $r=[int]$c.R; $bl=[int]$c.B
    $ch='.'
    if($g -gt 120 -and ($g-$bl) -gt 50 -and ($g-$r) -gt -40 -and ($g-$r) -lt 90 -and $bl -lt 110){ $ch='G' }
    elseif($bl -gt 150 -and ($bl-$r) -gt 60){ $ch='B' }
    elseif($r -gt 200 -and $g -gt 200 -and $bl -gt 200){ $ch='W' }
    $row+=$ch
  }
  Write-Host ('y='+$y+' '+$row)
}
# exact bbox of green pixels
$minx=99999;$miny=99999;$maxx=-1;$maxy=-1;$n=0;$sample=''
for($y=0;$y -lt $b.Height;$y++){ for($x=0;$x -lt $b.Width;$x++){
  $c=$b.GetPixel($x,$y); $g=[int]$c.G; $r=[int]$c.R; $bl=[int]$c.B
  if($g -gt 120 -and ($g-$bl) -gt 50 -and ($g-$r) -gt -40 -and ($g-$r) -lt 90 -and $bl -lt 110){
    $n++; if($x -lt $minx){$minx=$x}; if($x -gt $maxx){$maxx=$x}; if($y -lt $miny){$miny=$y}; if($y -gt $maxy){$maxy=$y}
    if($n -eq 1){ $sample=$c.R.ToString()+','+$c.G.ToString()+','+$c.B.ToString() }
  }
} }
'green pixels: '+$n
if($n -gt 0){ 'bbox: x '+$minx+'..'+$maxx+' (w='+($maxx-$minx+1)+')  y '+$miny+'..'+$maxy+' (h='+($maxy-$miny+1)+')  center='+([int](($minx+$maxx)/2))+','+([int](($miny+$maxy)/2)) }
# print a few distinct colors inside the box
if($n -gt 0){
  'colors inside bbox:'
  foreach($pt in @(@(($minx+$maxx)/2,($miny+$maxy)/2),@($minx+5,$miny+5),@($maxx-5,$maxy-5))){
    $c=$b.GetPixel([int]$pt[0],[int]$pt[1])
    Write-Host ('  @'+[int]$pt[0]+','+[int]$pt[1]+' = rgb '+$c.R+','+$c.G+','+$c.B+' hex #'+('{0:X2}{1:X2}{2:X2}' -f $c.R,$c.G,$c.B))
  }
}
# top-right X close button area
'close-button area (top right), colors every 4px:'
for($y=8;$y -lt 34;$y+=4){
  $row=''
  for($x=($b.Width-40);$x -lt ($b.Width-6);$x+=4){ $c=$b.GetPixel($x,$y); $row+= $(if(([int]$c.R -gt 120 -or [int]$c.G -gt 120 -or [int]$c.B -gt 120)){'#'}else{'.'}) }
  Write-Host ('  y='+$y+' '+$row)
}
$b.Dispose()
