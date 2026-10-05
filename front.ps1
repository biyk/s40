Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class W3{
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int n);
 public delegate bool EnumWindowsProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Wins=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ if(IsWindowVisible(h)) Wins.Add(h); return true;}
 public static string T(IntPtr h){var s=new StringBuilder(512);GetWindowText(h,s,512);return s.ToString();}
 public static string C(IntPtr h){var s=new StringBuilder(256);GetClassName(h,s,256);return s.ToString();}
 public static uint P(IntPtr h){uint p;GetWindowThreadProcessId(h,out p);return p;}
}
"@
function Shot($path){$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;$bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height);$g=[System.Drawing.Graphics]::FromImage($bmp);$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png);$g.Dispose();$bmp.Dispose()}
# steam main window pid 3248 / SDL_app
[W3]::Wins.Clear()
[W3]::EnumWindows([W3+EnumWindowsProc]{param($h,$l)[W3]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
"--- visible windows BEFORE focus ---"
foreach($h in [W3]::Wins){ $t=[W3]::T($h); if($t){ "HWND=$h pid=$([W3]::P($h)) class=$([W3]::C($h)) title=$t" } }
$steam=[W3]::Wins | Where-Object { [W3]::T($_) -eq 'Steam' } | Select-Object -First 1
if($steam){ [W3]::ShowWindow($steam,9)|Out-Null; [W3]::SetForegroundWindow($steam)|Out-Null; "focused steam hwnd=$steam" }
Start-Sleep 3
Shot 'C:\Users\Public\shot_steamfront.png'
