# grabdlg.ps1 (ASCII only) - bring the Steam dialog window (separate top-level SDL_app, NOT the main
# 'Steam' window and not a 'Menu') to the front and capture its screen region to a PNG, so it can be
# studied even while the IDE covers it. PrintWindow does not work on CEF windows (returns False),
# hence the real screen grab.
param(
  [string]$TitleLike = '',   # matched case-insensitively against the window title; '' = any SDL_app dialog
  [switch]$NoFocus,
  [int]$W = 700, [int]$H = 480
)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class GD{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{ public int left,top,right,bottom; }
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h,int a,out int v,int s);
 public static void TapAlt(){ keybd_event(0x12,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(0x12,0,2,IntPtr.Zero); }
 public static System.Collections.Generic.List<string> Cands(int w,int h){
   var r=new System.Collections.Generic.List<string>();
   EnumWindows((hwnd,l)=>{
     if(!IsWindowVisible(hwnd)) return true;
     var cn=new StringBuilder(256); GetClassName(hwnd,cn,cn.Capacity);
     if(cn.ToString()!="SDL_app") return true;
     var sb=new StringBuilder(512); GetWindowText(hwnd,sb,sb.Capacity);
     string t=sb.ToString();
     if(t=="Steam"||t=="Menu"||t=="") return true;
     RECT rc; GetWindowRect(hwnd,out rc);
     int cw=rc.right-rc.left, chh=rc.bottom-rc.top;
     if(cw<200||chh<150) return true;
     int cloak=0; try{ DwmGetWindowAttribute(hwnd,14,out cloak,4); }catch{}
     uint pid; GetWindowThreadProcessId(hwnd,out pid);
     r.Add(string.Format("HWND={0}|TITLE={1}|RECT={2},{3},{4},{5}|{6}x{7}|PID={8}|CLOAK={9}",
       hwnd.ToInt64(),t,rc.left,rc.top,rc.right,rc.bottom,cw,chh,pid,cloak));
     return true; },IntPtr.Zero);
   return r;
 }
}
"@
$c=[GD]::Cands($W,$H)
'--- candidate SDL_app dialog windows ---'
foreach($x in $c){ Write-Host $x }
if($TitleLike){ $c=@($c | Where-Object { $_ -match ('TITLE=.*'+[regex]::Escape($TitleLike)) }) }
if($c.Count -eq 0){ Write-Host 'no dialog window found'; exit 2 }
$m=[regex]::Match($c[0],'HWND=(\d+)\|TITLE=([^|]*)\|RECT=(-?\d+),(-?\d+),(-?\d+),(-?\d+)\|(\d+)x(\d+)')
$h=[IntPtr]([int64]::Parse($m.Groups[1].Value))
$l=[int]$m.Groups[3].Value; $t=[int]$m.Groups[4].Value; $w=[int]$m.Groups[7].Value; $ht=[int]$m.Groups[8].Value
'target: hwnd='+$m.Groups[1].Value+' rect='+$l+','+$t+' size='+$w+'x'+$ht
if(-not $NoFocus){
  [GD]::TapAlt()
  [void][GD]::BringWindowToTop($h); [void][GD]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 900
  Write-Host ('foreground now = '+[GD]::GetForegroundWindow().ToInt64())
}
$b=New-Object System.Drawing.Bitmap($w,$ht)
$g=[System.Drawing.Graphics]::FromImage($b)
$g.CopyFromScreen($l,$t,0,0,(New-Object System.Drawing.Size($w,$ht)))
$g.Dispose()
$p='C:\Users\Name\Desktop\s40\data\shots\'+(Get-Date -Format 'yyyyMMdd_HHmmss_')+'steamdlg.png'
$b.Save($p,[System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
Write-Host ('saved '+$p)
