Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class CS{
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 public delegate bool EnumWindowsProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Wins=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ if(IsWindowVisible(h)) Wins.Add(h); return true;}
 public static string T(IntPtr h){var s=new StringBuilder(512);GetWindowText(h,s,512);return s.ToString();}
}
"@
function Shot($path){$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;$bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height);$g=[System.Drawing.Graphics]::FromImage($bmp);$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png);$g.Dispose();$bmp.Dispose()}
[CS]::Wins.Clear(); [CS]::EnumWindows([CS+EnumWindowsProc]{param($h,$l)[CS]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
$st=[CS]::Wins | Where-Object { [CS]::T($_) -eq 'Steam' } | Select-Object -First 1
if($st){ [CS]::SetForegroundWindow($st)|Out-Null; Start-Sleep 1 }
Shot 'C:\Users\Public\shot_now.png'
"captured shot_now.png; steam_hwnd=$st"
