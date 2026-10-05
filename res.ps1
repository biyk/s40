Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen
Write-Host ('Bounds=' + $b.Width + 'x' + $b.Height + ' @ ' + $b.X + ',' + $b.Y)
$p = 'C:\Users\Public\install_started.png'
$i = [System.Drawing.Image]::FromFile($p)
Write-Host ('Png=' + $i.Width + 'x' + $i.Height)
$i.Dispose()
$scr = [System.Windows.Forms.Screen]::PrimaryScreen
Write-Host ('Primary=' + $scr.Bounds.Width + 'x' + $scr.Bounds.Height + ' DPI-scaled=' + $scr.Primary)
