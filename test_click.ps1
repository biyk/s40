param([int]$cx=890,[int]$cy=631)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class CK{
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 static string[] want; static IntPtr found;
 public static IntPtr Find(string[] subs){ want=subs; found=IntPtr.Zero; EnumWindows((h,l)=>{ if(IsWindowVisible(h)){ int n=GetWindowTextLength(h); if(n>0){ var sb=new StringBuilder(n+1); GetWindowText(h,sb,sb.Capacity); string t=sb.ToString(); foreach(string s in want){ if(t.IndexOf(s,StringComparison.OrdinalIgnoreCase)>=0){ found=h; return false; } } } } return true; }, IntPtr.Zero); return found; }
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(250); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(0x4,0,0,0,IntPtr.Zero); }
}
"@
$h=[CK]::Find(@('Steam'))
[void][CK]::BringWindowToTop($h)
[void][CK]::SetForegroundWindow($h)
Start-Sleep -Milliseconds 400
Write-Host ('clicking '+$cx+','+$cy)
[CK]::Click($cx,$cy)
Start-Sleep -Seconds 5
$mf=@(Get-ChildItem 'C:\Program Files (x86)\Steam\steamapps' -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)
Write-Host ('manifest count after click: ' + $mf.Count)
foreach($m in $mf){ Write-Host ('  '+$m.Name) }
