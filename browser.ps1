Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class W2{
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 public delegate bool EnumWindowsProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Wins=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ if(IsWindowVisible(h)) Wins.Add(h); return true;}
 public static string T(IntPtr h){var s=new StringBuilder(256);GetWindowText(h,s,256);return s.ToString();}
 public static string C(IntPtr h){var s=new StringBuilder(256);GetClassName(h,s,256);return s.ToString();}
 public static uint P(IntPtr h){uint p;GetWindowThreadProcessId(h,out p);return p;}
}
"@
function Shot($path){$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;$bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height);$g=[System.Drawing.Graphics]::FromImage($bmp);$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png);$g.Dispose();$bmp.Dispose();$path}
Start-Process 'steam://open/browser'
Start-Sleep 6
[W2]::Wins.Clear()
[W2]::EnumWindows([W2+EnumWindowsProc]{param($h,$l)[W2]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
foreach($h in [W2]::Wins){ $t=[W2]::T($h);$c=[W2]::C($h); if($t){ "HWND=$h pid=$([W2]::P($h)) class=$c title=$t" } }
Shot 'C:\Users\Public\shot_browser.png' | Out-Null
