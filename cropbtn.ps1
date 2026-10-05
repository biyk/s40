Add-Type -AssemblyName System.Drawing
$src=[System.Drawing.Image]::FromFile('C:\Users\Public\install3.png')
[int]$x=720;[int]$y=585;[int]$w=280;[int]$h=80
$rect=New-Object 'System.Drawing.Rectangle' $x,$y,$w,$h
$crop=New-Object 'System.Drawing.Bitmap' $w,$h
$g=[System.Drawing.Graphics]::FromImage($crop)
$g.DrawImage($src,(New-Object 'System.Drawing.Rectangle' 0,0,$w,$h),$rect,[System.Drawing.GraphicsUnit]::Pixel)
$pen=New-Object System.Drawing.Pen([System.Drawing.Color]::Lime,1)
$f=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Yellow)
$font=New-Object System.Drawing.Font('Arial',7)
for($gx=0;$gx -le $w;$gx+=20){ $g.DrawLine($pen,$gx,0,$gx,$h); $g.DrawString(($x+$gx).ToString(),$font,$f,$gx,0) }
for($gy=0;$gy -le $h;$gy+=20){ $g.DrawLine($pen,0,$gy,$w,$gy); $g.DrawString(($y+$gy).ToString(),$font,$f,0,$gy) }
$g.Dispose()
$crop.Save('C:\Users\Public\crop_btn.png',[System.Drawing.Imaging.ImageFormat]::Png)
$crop.Dispose();$src.Dispose()
"saved crop_btn.png native x=$x..$($x+$w) y=$y..$($y+$h)"
