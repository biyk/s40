Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Runtime.InteropServices;
public class M{
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 public const uint LD=0x2,LU=0x4;
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(150); mouse_event(LD,0,0,0,IntPtr.Zero); mouse_event(LU,0,0,0,IntPtr.Zero); }
}
"@
$b=[System.Windows.Forms.SystemInformation]::VirtualScreen
"screen=$($b.Width)x$($b.Height) loc=$($b.Location)"
if($args.Count -ge 2){ [M]::Click([int]$args[0],[int]$args[1]); "clicked $($args[0]),$($args[1])"; Start-Sleep 2 }
