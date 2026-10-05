# probe_uninst.ps1 (ASCII only) - raise a Steam dialog window by title, prove it is REALLY
# foreground, run the SAME blue-button algorithm as SteamOnceUI.ps1 on it, save a crop and
# optionally click the found button.
#   powershell -File probe_uninst.ps1              # report only
#   powershell -File probe_uninst.ps1 -Do          # click it
param(
  [string]$Title='Uninstall',
  [switch]$Do,
  [int]$MinW=60,[int]$MaxW=300,
  [string]$out='C:\Users\Name\Desktop\s40\data\shots\uninst_probe.png'
)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class UP{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{public int left,top,right,bottom;}
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
 [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a,uint b,bool join);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Wins=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ Wins.Add(h); return true; }
 public static string T(IntPtr h){var s=new StringBuilder(512);GetWindowText(h,s,512);return s.ToString();}
 public static string C(IntPtr h){var s=new StringBuilder(256);GetClassName(h,s,256);return s.ToString();}
 public static string R(IntPtr h){RECT r;GetWindowRect(h,out r);return r.left+","+r.top+","+r.right+","+r.bottom;}
 public static void TapAlt(){ keybd_event(0x12,0,0,IntPtr.Zero); keybd_event(0x12,0,2,IntPtr.Zero); }
 public static bool ForceForeground(IntPtr h){
   IntPtr fg=GetForegroundWindow(); if(fg==h) return true;
   uint pid; uint tidTarget=GetWindowThreadProcessId(h,out pid); uint tidFg=GetWindowThreadProcessId(fg,out pid); uint tidMe=GetCurrentThreadId();
   AttachThreadInput(tidMe,tidFg,true); AttachThreadInput(tidMe,tidTarget,true);
   bool r=SetForegroundWindow(h); BringWindowToTop(h);
   AttachThreadInput(tidMe,tidFg,false); AttachThreadInput(tidMe,tidTarget,false);
   return GetForegroundWindow()==h || r;
 }
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(250); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(0x4,0,0,0,IntPtr.Zero); }
}
"@
# THE SAME scanner the cycle uses (compiled C#, shared file) - no duplicated algorithm here.
. (Join-Path $PSScriptRoot 'blue_btn.ps1')
# Cyrillic dialog titles are built from char codes so this file stays pure ASCII (PS 5.1 rule).
$UDAL=[string]([char]0x0423+[char]0x0434+[char]0x0430+[char]0x043B)
$patterns=@($Title,$UDAL) | Where-Object { $_ }

[UP]::Wins.Clear()
[void][UP]::EnumWindows([UP+EnumProc]{param($h,$l)[UP]::Cb($h,$l)},[IntPtr]::Zero)
$h=[IntPtr]::Zero
foreach($w in [UP]::Wins){
  if(-not [UP]::IsWindowVisible($w)){ continue }
  $t=[UP]::T($w)
  foreach($p in $patterns){ if($t -like ('*'+$p+'*')){ $h=$w; break } }
  if($h -ne [IntPtr]::Zero){ break }
}
if($h -eq [IntPtr]::Zero){ Write-Host ('window with title like *'+$Title+'* NOT found'); exit 1 }
Write-Host ('found hwnd='+$h+' title='+[UP]::T($h)+' class='+[UP]::C($h)+' rect='+[UP]::R($h))
[UP]::TapAlt()
for($i=1;$i -le 6;$i++){ [void][UP]::ForceForeground($h); Start-Sleep -Milliseconds 300; if([UP]::GetForegroundWindow() -eq $h){ break } }
$fg=[UP]::GetForegroundWindow()
Write-Host ('foreground now hwnd='+$fg+' title='+[UP]::T($fg)+'  dialog-is-on-top='+($fg -eq $h))
Start-Sleep -Milliseconds 800
$r=New-Object UP+RECT; [void][UP]::GetWindowRect($h,[ref]$r)
$w=$r.right-$r.left; $ht=$r.bottom-$r.top
Write-Host ('rect after focus '+$r.left+','+$r.top+','+$r.right+','+$r.bottom+'  '+$w+'x'+$ht)

$bmp=New-Object System.Drawing.Bitmap($w,$ht)
$g=[System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.left,$r.top,0,0,(New-Object System.Drawing.Size($w,$ht))); $g.Dispose()
$bmp.Save($out,[System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Host ('dialog crop -> '+$out)
Write-Host 'scan (lowest dense blue block, same code as the cycle):'
$a=[BLUE]::FindOnScreen($r.left,$r.top,$w,$ht,$MinW,$MaxW)
if($a){ $b=@{ x=[int]$a[0]; y=[int]$a[1]; w=[int]$a[2]; h=[int]$a[3] } } else { $b=$null }
if($b){ Write-Host ('BUTTON FOUND @'+$b.x+','+$b.y+' size='+$b.w+'x'+$b.h) } else { Write-Host 'BUTTON NOT FOUND' }
if($Do -and $b){ [UP]::Click($b.x,$b.y); Write-Host ('CLICKED '+$b.x+','+$b.y) }
elseif($Do){ Write-Host 'no click: nothing found' }
