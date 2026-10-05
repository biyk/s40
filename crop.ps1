Add-Type -AssemblyName System.Drawing
$src=[System.Drawing.Image]::FromFile('C:\Users\Public\shot_filter.png')
"native=$($src.Width)x$($src.Height)"
# crop the search/filter row region at native res
$x=290;$y=195;$w=460;$h=110
$rect=New-Object System.Drawing.Rectangle($x,$y,$w,$h)
$crop=New-Object System.Drawing.Bitmap($w,$h)
$g=[System.Drawing.Graphics]::FromImage($crop)
$g.DrawImage($src,(New-Object System.Drawing.Rectangle(0,0,$w,$h)),$rect,[System.Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
$crop.Save('C:\Users\Public\crop_row.png',[System.Drawing.Imaging.ImageFormat]::Png)
$crop.Dispose();$src.Dispose()
"saved crop_row.png covering native x=$x..$($x+$w) y=$y..$($y+$h)"
