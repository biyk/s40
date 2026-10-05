param([int]$appid=952950,[int]$cx=797,[int]$cy=538)
$acf=Join-Path 'C:\Program Files (x86)\Steam\steamapps' ("appmanifest_"+$appid+".acf")
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class DU{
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
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(200); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(0x4,0,0,0,IntPtr.Zero); }
}
"@
Write-Host ('before: exists=' + (Test-Path $acf))
$h=[DU]::Find(@('Steam')); if($h -ne [IntPtr]::Zero){ [void][DU]::BringWindowToTop($h); [void][DU]::SetForegroundWindow($h); Start-Sleep -Milliseconds 500 }
Start-Process ("steam://uninstall/"+$appid)
Start-Sleep -Seconds 4
for($i=1;$i -le 8;$i++){
  [DU]::Click($cx,$cy)
  Write-Host ('  click try '+$i+' @'+$cx+','+$cy)
  Start-Sleep -Milliseconds 1500
  if(-not (Test-Path $acf)){ Write-Host ('REMOVED after try '+$i); break }
}
Start-Sleep -Seconds 6
Write-Host ('final: exists=' + (Test-Path $acf))
