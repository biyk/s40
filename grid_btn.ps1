Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen
$bmp = New-Object System.Drawing.Bitmap($b.Width,$b.Height)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size)
# crop region around the install button
$x0=700; $y0=620; $w=340; $h=130
$reg = New-Object System.Drawing.Bitmap($w,$h)
$rg = [System.Drawing.Graphics]::FromImage($reg)
$rg.DrawImage($bmp, (New-Object System.Drawing.Rectangle(0,0,$w,$h)), (New-Object System.Drawing.Rectangle($x0,$y0,$w,$h)), [System.Drawing.GraphicsUnit]::Pixel)
$pen = New-Object System.Drawing.Pen([System.Drawing.Color]::Lime,1)
$pen2 = New-Object System.Drawing.Pen([System.Drawing.Color]::Yellow,1)
$brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Yellow)
$f = New-Object System.Drawing.Font('Consolas',8)
for($x=0; $x -lt $w; $x+=20){
  $nx = $x0 + $x
  if(($nx % 100) -eq 0){ $rg.DrawLine($pen2,$x,0,$x,$h); $rg.DrawString([string]$nx,$f,$brush,($x+1),1) }
  else { $rg.DrawLine($pen,$x,0,$x,$h) }
}
for($y=0; $y -lt $h; $y+=20){
  $ny = $y0 + $y
  if(($ny % 100) -eq 0){ $rg.DrawLine($pen2,0,$y,$w,$y); $rg.DrawString([string]$ny,$f,$brush,1,($y+1)) }
  else { $rg.DrawLine($pen,0,$y,$w,$y) }
}
$rg.Dispose()
# scale up 2x for readability
$big = New-Object System.Drawing.Bitmap(($w*2),($h*2))
$bg = [System.Drawing.Graphics]::FromImage($big)
$bg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
$bg.DrawImage($reg,0,0,$w*2,$h*2)
$bg.Dispose()
$out='C:\Users\Public\grid_btn.png'
$big.Save($out,[System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose();$bmp.Dispose();$reg.Dispose();$big.Dispose()
Write-Host ('saved ' + $out + ' region x=' + $x0 + '-' + ($x0+$w) + ' y=' + $y0 + '-' + ($y0+$h))
