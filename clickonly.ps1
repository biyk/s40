param([int]$cx,[int]$cy,[string]$out='shot.png',[int]$wait=5)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Runtime.InteropServices;
public class CC{
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(300); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(0x4,0,0,0,IntPtr.Zero); }
}
"@
function Shot($path){$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;$bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height);$g=[System.Drawing.Graphics]::FromImage($bmp);$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png);$g.Dispose();$bmp.Dispose()}
[CC]::Click($cx,$cy)
"clicked $cx,$cy (no focus change)"
Start-Sleep $wait
$full='C:\Users\Public\'+$out
Shot $full
"shot $full"
