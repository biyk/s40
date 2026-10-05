Add-Type -AssemblyName System.Windows.Forms,System.Drawing
function Shot($path){
  $b=[System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height)
  $g=[System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size)
  $bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose();$bmp.Dispose()
  "saved $path $($b.Width)x$($b.Height)"
}
$log='C:\Users\Public\steam_agent_log.txt'
function Log($m){ "$((Get-Date -Format s))  $m"|Out-File $log -Append -Encoding utf8 }
Start-Process 'steam://open/main'; Start-Sleep 3
$p=Shot 'C:\Users\Public\shot_main.png'
Log "C.1 activated steam main; $p"
Start-Sleep 1
Start-Process 'steam://open/library'; Start-Sleep 6
$p2=Shot 'C:\Users\Public\shot_library.png'
Log "C.2/C.3 opened library; $p2"
Log $p; Log $p2
