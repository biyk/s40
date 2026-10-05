Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class ES{
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 static string want; static IntPtr found;
 public static IntPtr Find(string sub){ want=sub; found=IntPtr.Zero; EnumWindows((h,l)=>{ if(IsWindowVisible(h)){ int n=GetWindowTextLength(h); if(n>0){ var sb=new StringBuilder(n+1); GetWindowText(h,sb,sb.Capacity); if(sb.ToString().IndexOf(want,System.StringComparison.OrdinalIgnoreCase)>=0){ found=h; return false; } } } return true; }, IntPtr.Zero); return found; }
 public static void Esc(){ keybd_event(0x1B,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(60); keybd_event(0x1B,0,2,IntPtr.Zero); }
}
"@
$want=(-join ([char]0x0423,[char]0x0434,[char]0x0430,[char]0x043B))  # 'Udal' from codepoints (no-BOM safety)
$h=[ES]::Find($want)
if($h -eq [IntPtr]::Zero){ Write-Host 'no uninstall dialog window open'; exit }
Write-Host ('found dialog hwnd='+$h+' -> focusing + Escape')
[void][ES]::BringWindowToTop($h); [void][ES]::SetForegroundWindow($h)
Start-Sleep -Milliseconds 400
[ES]::Esc(); Start-Sleep -Seconds 1
$h2=[ES]::Find($want)
Write-Host ('after ESC hwnd='+$h2+$(if($h2 -eq [IntPtr]::Zero){' (CLOSED OK)'}else{' (STILL OPEN)'}))
