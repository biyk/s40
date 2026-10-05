Add-Type -AssemblyName System.Drawing
$src=[System.Drawing.Image]::FromFile('C:\Users\Public\shot_filter3.png')
"native=$($src.Width)x$($src.Height)"
$x=940;$y=290;$w=280;$h=200
$rect=New-Object System.Drawing.Rectangle($x,$y,$w,$h)
$crop=New-Object System.Drawing.Bitmap($w,$h)
$g=[System.Drawing.Graphics]::FromImage($crop)
$g.DrawImage($src,(New-Object System.Drawing.Rectangle(0,0,$w,$h)),$rect,[System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
# draw grid every 20px with labels to read native coords
$gp=[System.Drawing.Graphics]::FromImage($crop)
$pen=New-Object System.Drawing.Pen([System.Drawing.Color]::Lime,1)
$f=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Yellow)
$font=New-Object System.Drawing.Font('Arial',8)
for($gx=0;$gx -le $w;$gx+=20){ $gp.DrawLine($pen,$gx,0,$gx,$h); $gp.DrawString(($x+$gx).ToString(),$font,$f,$gx,0) }
for($gy=0;$gy -le $h;$gy+=20){ $gp.DrawLine($pen,0,$gy,$w,$gy); $gp.DrawString(($y+$gy).ToString(),$font,$f,2,$gy) }
$gp.Dispose()
$crop.Save('C:\Users\Public\crop_status.png',[System.Drawing.Imaging.ImageFormat]::Png)
$crop.Dispose();$src.Dispose()
"saved crop_status.png native x=$x..$($x+$w) y=$y..$($y+$h)"
