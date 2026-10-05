# crop_ref.ps1 (ASCII only) - cut a rectangle out of an existing screenshot and save it as a
# reference/evidence image. Usage:
#   powershell -File crop_ref.ps1 -src data\shots\x.png -x 640 -y 70 -w 680 -h 760 -out data\refs\eula_dialog.png
param(
  [string]$src='C:\Users\Name\Desktop\s40\data\shots\newwin_front.png',
  [int]$x=0,[int]$y=0,[int]$w=400,[int]$h=300,
  [string]$out='C:\Users\Name\Desktop\s40\data\refs\crop.png'
)
Add-Type -AssemblyName System.Drawing
$full=New-Object System.Drawing.Bitmap($src)
$x=[Math]::Max(0,$x); $y=[Math]::Max(0,$y)
$w=[Math]::Min($w,$full.Width-$x); $h=[Math]::Min($h,$full.Height-$y)
$crop=$full.Clone((New-Object System.Drawing.Rectangle($x,$y,$w,$h)),[System.Drawing.Imaging.PixelFormat]::DontCare)
New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
$crop.Save($out,[System.Drawing.Imaging.ImageFormat]::Png)
Write-Host ('crop '+$w+'x'+$h+' from '+$src+' @'+$x+','+$y+' -> '+$out)
$crop.Dispose(); $full.Dispose()
