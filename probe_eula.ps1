# probe_eula.ps1 (ASCII only) - locate the blue affirmative button of the EULA dialog
# (Steam "user agreement" dialog, button "Accept") and optionally click it.
# Scan window is configurable; default covers the whole lower half of the Steam window,
# because ui.dialog_scan_rect [650,440,620,220] stops at y=660 and the EULA button is lower.
param(
  [int]$x=600,[int]$y=600,[int]$w=800,[int]$h=320,
  [switch]$Do,          # actually click (without it: report only)
  [switch]$All          # report every blue cluster row, not only the bottom-most
)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Runtime.InteropServices;
public class EB{
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,System.Text.StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 public static string GetTitle(IntPtr h){ var s=new System.Text.StringBuilder(512); GetWindowText(h,s,512); return s.ToString(); }
 public static void Click(int px,int py){ SetCursorPos(px,py); System.Threading.Thread.Sleep(300); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(0x4,0,0,0,IntPtr.Zero); }
 public static void TapAlt(){ keybd_event(0x12,0,0,IntPtr.Zero); keybd_event(0x12,0,2,IntPtr.Zero); }
}
"@
function Test-Blue($c){ return ($c.B -gt 150 -and ($c.B - $c.R) -gt 60 -and ($c.B - $c.G) -gt 30 -and $c.R -lt 150) }
$bmp=New-Object System.Drawing.Bitmap($w,$h)
$g=[System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($x,$y,0,0,(New-Object System.Drawing.Size($w,$h)))
$g.Dispose()
$rows=@()
for($py=0;$py -lt $h;$py++){
  $minX=-1;$maxX=-1;$n=0
  for($px=0;$px -lt $w;$px+=2){ if(Test-Blue ($bmp.GetPixel($px,$py))){ if($minX -lt 0){$minX=$px}; $maxX=$px; $n++ } }
  if($n -gt 0){ $rows+=,@{ y=$py; minX=$minX; maxX=$maxX; n=$n } }
}
Write-Host ('scan rect '+$x+','+$y+' '+$w+'x'+$h+'  blue rows='+$rows.Count)
if($All){
  foreach($r in $rows){ Write-Host ('  row y_abs='+($y+$r.y)+' x '+($x+$r.minX)+'..'+($x+$r.maxX)+' n='+$r.n) }
}
if($rows.Count -eq 0){ Write-Host 'NO BLUE FOUND'; $bmp.Dispose(); exit 0 }
# group consecutive rows into blobs, report each blob's bbox center
$blobs=@(); $cur=@($rows[0])
for($i=1;$i -lt $rows.Count;$i++){
  if($rows[$i].y - $rows[$i-1].y -le 2){ $cur+=,$rows[$i] } else { $blobs+=,$cur; $cur=@($rows[$i]) } }
$blobs+=,$cur
foreach($bl in $blobs){
  $a=[Math]::Min($bl[0].minX,$bl[$bl.Count-1].minX); $b=[Math]::Max($bl[0].maxX,$bl[$bl.Count-1].maxX)
  $ty=$bl[0].y; $by=$bl[$bl.Count-1].y
  $cx=$x+[int](($a+$b)/2); $cy=$y+[int](($ty+$by)/2)
  Write-Host ('BLOB abs x '+($x+$a)+'..'+($x+$b)+'  y '+($y+$ty)+'..'+($y+$by)+'  center='+$cx+','+$cy+'  hpx='+($by-$ty+1))
}
$last=$blobs[$blobs.Count-1]
$la=[Math]::Min($last[0].minX,$last[$last.Count-1].minX); $lb=[Math]::Max($last[0].maxX,$last[$last.Count-1].maxX)
$cx=$x+[int](($la+$lb)/2); $cy=$y+[int](($last[0].y+$last[$last.Count-1].y)/2)
Write-Host ('BOTTOM-MOST BLUE BUTTON center = '+$cx+','+$cy)
# crop around the button for visual proof (full-desktop grab, then Bitmap.Clone)
$vc=[System.Windows.Forms.SystemInformation]::VirtualScreen
$full=New-Object System.Drawing.Bitmap($vc.Width,$vc.Height)
$gg=[System.Drawing.Graphics]::FromImage($full)
$gg.CopyFromScreen($vc.Location,[System.Drawing.Point]::Empty,$vc.Size); $gg.Dispose()
$cx0=[Math]::Max(0,$cx-380); $cy0=[Math]::Max(0,$cy-170)
$rw=[Math]::Min(760,$full.Width-$cx0); $rh=[Math]::Min(340,$full.Height-$cy0)
$crop=$full.Clone((New-Object System.Drawing.Rectangle($cx0,$cy0,$rw,$rh)),[System.Drawing.Imaging.PixelFormat]::DontCare)
$png='C:\Users\Name\Desktop\s40\data\shots\eula_btn.png'
$crop.Save($png,[System.Drawing.Imaging.ImageFormat]::Png)
$full.Dispose();$crop.Dispose();$bmp.Dispose()
Write-Host ('crop (origin '+$cx0+','+$cy0+') -> '+$png)
if($Do){
  # same foreground-lock workaround as Confirm-SteamDialog: tap Alt, bring Steam top, focus, then click
  $found=[IntPtr]::Zero
  $wins=New-Object System.Collections.Generic.List[IntPtr]
  [void][EB]::EnumWindows({param($h,$l) [void]$wins.Add($h); return $true},[IntPtr]::Zero)
  foreach($h in $wins){ if([EB]::GetTitle($h) -eq 'Steam'){ $found=$h; break } }
  [EB]::TapAlt()
  if($found -ne [IntPtr]::Zero){ [void][EB]::BringWindowToTop($found); [void][EB]::SetForegroundWindow($found); Write-Host ('focused Steam hwnd='+$found) }
  Start-Sleep -Milliseconds 600
  [EB]::Click($cx,$cy)
  Write-Host ('CLICKED '+$cx+','+$cy)
  Start-Sleep -Seconds 3
  $shot=New-Object System.Drawing.Bitmap(([System.Windows.Forms.SystemInformation]::VirtualScreen).Width,([System.Windows.Forms.SystemInformation]::VirtualScreen).Height)
  $sg=[System.Drawing.Graphics]::FromImage($shot); $sg.CopyFromScreen(0,0,0,0,$shot.Size); $sg.Dispose()
  $after='C:\Users\Name\Desktop\s40\data\shots\eula_after_click.png'
  $shot.Save($after,[System.Drawing.Imaging.ImageFormat]::Png); $shot.Dispose()
  Write-Host ('after-click shot '+$after)
} else {
  Write-Host 'report only (pass -Do to click)'
}
