param([int]$x=550,[int]$y=250,[int]$w=260,[int]$h=100,[int]$scale=4,[string]$out='C:\Users\Public\grid.png')
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$bmp=New-Object System.Drawing.Bitmap($w,$h)
$g=[System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($x,$y,0,0,(New-Object System.Drawing.Size($w,$h)))
$g.Dispose()
$big=New-Object System.Drawing.Bitmap($($w*$scale),$($h*$scale))
$gg=[System.Drawing.Graphics]::FromImage($big)
$gg.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$gg.DrawImage($bmp,0,0,$($w*$scale),$($h*$scale))
$pens=New-Object System.Drawing.Pen([System.Drawing.Color]::Lime,1)
$font=New-Object System.Drawing.Font("Consolas",9)
$brush=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Yellow)
for($py=0;$py -lt $h;$py+=10){
  $yy=$py*$scale
  $gg.DrawLine($pens,0,$yy,$big.Width,$yy)
  $gg.DrawString(($y+$py).ToString(),$font,$brush,2,($yy+1))
}
for($px=0;$px -lt $w;$px+=20){
  $xx=$px*$scale
  $gg.DrawLine($pens,$xx,0,$xx,$big.Height)
  $gg.DrawString(($x+$px).ToString(),$font,$brush,($xx+1),2)
}
$gg.Dispose();$bmp.Dispose()
$big.Save($out,[System.Drawing.Imaging.ImageFormat]::Png);$big.Dispose()
Write-Host ('grid '+$out+' region x='+$x+' y='+$y+' w='+$w+' h='+$h+' scale='+$scale)
