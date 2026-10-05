Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class W4{
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 public delegate bool EnumWindowsProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Wins=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ if(IsWindowVisible(h)) Wins.Add(h); return true;}
 public static string T(IntPtr h){var s=new StringBuilder(512);GetWindowText(h,s,512);return s.ToString();}
 public static string C(IntPtr h){var s=new StringBuilder(256);GetClassName(h,s,256);return s.ToString();}
 public static uint P(IntPtr h){uint p;GetWindowThreadProcessId(h,out p);return p;}
}
"@
function Shot($path){$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;$bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height);$g=[System.Drawing.Graphics]::FromImage($bmp);$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png);$g.Dispose();$bmp.Dispose()}
Start-Process 'steam://open/browser'
Start-Sleep 6
[W4]::Wins.Clear()
[W4]::EnumWindows([W4+EnumWindowsProc]{param($h,$l)[W4]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
foreach($h in [W4]::Wins){ $t=[W4]::T($h); "HWND=$h pid=$([W4]::P($h)) class=$([W4]::C($h)) title=$t" }
$st=[W4]::Wins | Where-Object { [W4]::T($_) -eq 'Steam' } | Select-Object -First 1
if($st){ [W4]::SetForegroundWindow($st)|Out-Null }
Start-Sleep 2
Shot 'C:\Users\Public\shot_browser2.png'
