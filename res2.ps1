Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$b=[System.Windows.Forms.SystemInformation]::VirtualScreen
Write-Host ('VirtualScreen: ' + $b.Width + 'x' + $b.Height + '  loc=' + $b.X + ',' + $b.Y)
$scr=[System.Windows.Forms.Screen]::PrimaryScreen
Write-Host ('Primary bounds: ' + $scr.Bounds.Width + 'x' + $scr.Bounds.Height)
Write-Host ('Working area:   ' + $scr.WorkingArea.Width + 'x' + $scr.WorkingArea.Height)
Write-Host ('DPI-ish auto-scale: ' + [math]::Round($scr.Bounds.Width/1.0,0))
foreach($f in @('C:\Users\Public\f1.png','C:\Users\Public\cap.png')){
  if(Test-Path $f){ $img=[System.Drawing.Image]::FromFile($f); Write-Host ($f + ' -> ' + $img.Width + 'x' + $img.Height); $img.Dispose() }
}
