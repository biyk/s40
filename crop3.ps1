Add-Type -AssemblyName System.Drawing
$src=[System.Drawing.Image]::FromFile('C:\Users\Public\shot_filter3.png')
$src.Dispose()
$src=[System.Drawing.Image]::FromFile('C:\Users\Public\shot_never.png')
[int]$x=330;[int]$y=268;[int]$w=270;[int]$h=30;[int]$z=4
[int]$cw=$w*$z;[int]$ch=$h*$z
$rect=New-Object 'System.Drawing.Rectangle' $x,$y,$w,$h
$dst=New-Object 'System.Drawing.Rectangle' 0,0,$cw,$ch
$crop=New-Object 'System.Drawing.Bitmap' $cw,$ch
$g=[System.Drawing.Graphics]::FromImage($crop)
$g.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$g.DrawImage($src,$dst,$rect,[System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
$crop.Save('C:\Users\Public\crop_header.png',[System.Drawing.Imaging.ImageFormat]::Png)
$crop.Dispose();$src.Dispose()
"saved crop_header.png ${z}x native x=$x..$($x+$w) y=$y..$($y+$h)"
