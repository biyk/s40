# read-only probe: sample colors in the top nav tab area of a screenshot to design a
# stronger library_open detector (active LIBRARY tab = blue text)
Add-Type -AssemblyName System.Drawing
$paths = @('C:\Users\Name\Desktop\s40\data\shots\live.png','C:\Users\Name\Desktop\s40\data\shots\state_now.png','C:\Users\Name\Desktop\s40\data\shots\dl_now.png')
foreach($p in $paths){
  if(-not (Test-Path $p)){ continue }
  $bmp = New-Object System.Drawing.Bitmap $p
  Write-Host ('=== ' + (Split-Path $p -Leaf) + ' size ' + $bmp.Width + 'x' + $bmp.Height)
  # scan top nav band y=30..65, x=60..560 for bluish text pixels (active tab)
  $blue = @{}
  for($y=30;$y -le 65;$y++){
    for($x=60;$x -le 560;$x++){
      $c = $bmp.GetPixel($x,$y)
      if($c.B -gt 150 -and ($c.B - $c.R) -gt 50 -and ($c.B - $c.G) -gt 20){
        $hex = '0x{0:X2}{1:X2}{2:X2}' -f $c.R,$c.G,$c.B
        if(-not $blue.ContainsKey($hex)){ $blue[$hex] = New-Object System.Collections.ArrayList }
        [void]$blue[$hex].Add("$x,$y")
      }
    }
  }
  if($blue.Count -eq 0){ Write-Host '  blue pixels in top band: NONE' }
  else {
    foreach($k in ($blue.Keys | Sort-Object)){
      $pts = $blue[$k]
      $xs = $pts | ForEach-Object { [int]($_ -split ',')[0] } | Sort-Object
      $ys = $pts | ForEach-Object { [int]($_ -split ',')[1] } | Sort-Object
      Write-Host ('  ' + $k + ' n=' + $pts.Count + ' x=' + $xs[0] + '..' + $xs[-1] + ' y=' + $ys[0] + '..' + $ys[-1])
    }
  }
  # also dump what the sidebar header area (8,88,200,22) looks like: brightest pixel color there
  $maxB = 0; $maxHex=''; $maxAt=''
  for($y=88;$y -lt 110;$y++){
    for($x=8;$x -lt 208;$x++){
      if($x -ge $bmp.Width -or $y -ge $bmp.Height){ continue }
      $c = $bmp.GetPixel($x,$y)
      $lum = [int]$c.R + [int]$c.G + [int]$c.B
      if($lum -gt $maxB){ $maxB=$lum; $maxHex='0x{0:X2}{1:X2}{2:X2}' -f $c.R,$c.G,$c.B; $maxAt="$x,$y" }
    }
  }
  Write-Host ('  sidebar header brightest: ' + $maxHex + ' @' + $maxAt)
  $bmp.Dispose()
}
