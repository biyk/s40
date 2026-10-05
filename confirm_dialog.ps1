param([int]$tries=8,[switch]$noClick)
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class NAT{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{ public int left,top,right,bottom; }
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 static string[] want; static IntPtr found;
 public static IntPtr Find(string[] subs){ want=subs; found=IntPtr.Zero; EnumWindows((h,l)=>{ if(IsWindowVisible(h)){ int n=GetWindowTextLength(h); if(n>0){ var sb=new StringBuilder(n+1); GetWindowText(h,sb,sb.Capacity); string t=sb.ToString(); foreach(string s in want){ if(t.IndexOf(s,StringComparison.OrdinalIgnoreCase)>=0){ found=h; return false; } } } } return true; }, IntPtr.Zero); return found; }
 public static void TapKey(byte vk){ keybd_event(vk,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(vk,0,2,IntPtr.Zero); }
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(200); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(0x4,0,0,0,IntPtr.Zero); }
}
"@
# localized dialog titles built from code points (source stays ASCII)
$del='' + [char]0x0423 + [char]0x0434 + [char]0x0430 + [char]0x043B                 # "Udal"
$inst='' + [char]0x0423 + [char]0x0441 + [char]0x0442 + [char]0x0430 + [char]0x043D # "Ustan"
$titles=@($del,$inst,'Uninstall','Install')
for($i=0;$i -lt $tries;$i++){
  $h=[NAT]::Find($titles)
  if($h -ne [IntPtr]::Zero){
    [NAT]::TapKey(0x12)                       # Alt tap releases the foreground lock
    [void][NAT]::BringWindowToTop($h)
    [void][NAT]::SetForegroundWindow($h)
    Start-Sleep -Milliseconds 400
    $r=New-Object NAT+RECT
    if((-not $noClick) -and [NAT]::GetWindowRect($h,[ref]$r)){
      $w=$r.right-$r.left; $ht=$r.bottom-$r.top
      $bx=$r.left + [int]($w*0.24); $by=$r.top + [int]($ht*0.86)   # default (left) button
      [NAT]::Click($bx,$by)
    }
    Start-Sleep -Milliseconds 200
    [NAT]::TapKey(13)
    Write-Host ('CONFIRMED hwnd=' + $h + ' rect=' + $r.left + ',' + $r.top + ',' + $r.right + ',' + $r.bottom)
    return
  }
  Start-Sleep -Milliseconds 300
}
Write-Host 'NO DIALOG FOUND'
