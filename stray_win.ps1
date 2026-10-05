# stray_win.ps1 (ASCII only) - standalone view of the FOREIGN-window gate used by SteamOnceUI.ps1.
# Lists every visible top-level window that is NOT Steam / NOT the IDE+console / NOT the Windows
# shell, and with -Do closes them the same way the cycle does (WM_CLOSE -> Enter -> Esc).
# Every case is appended to data\foreign_windows.csv so a new kind of window leaves evidence.
#   powershell -File stray_win.ps1          # report only
#   powershell -File stray_win.ps1 -Do      # close them
param(
  [string]$Config='C:\Users\Name\Desktop\s40\steam_config.json',
  [switch]$Do
)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class SW{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{public int left,top,right,bottom;}
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint msg,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
 [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a,uint b,bool join);
 [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h,int attr,out int val,int size);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Tops=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ if(IsWindowVisible(h)) Tops.Add(h); return true; }
 public static string T(IntPtr h){var s=new StringBuilder(1024);GetWindowText(h,s,s.Capacity);return s.ToString();}
 public static string C(IntPtr h){var s=new StringBuilder(512);GetClassName(h,s,s.Capacity);return s.ToString();}
 public static uint P(IntPtr h){uint p;GetWindowThreadProcessId(h,out p);return p;}
 public static string R(IntPtr h){RECT r;GetWindowRect(h,out r);return r.left+","+r.top+","+r.right+","+r.bottom;}
 public static bool Cloaked(IntPtr h){int v;try{return DwmGetWindowAttribute(h,14,out v,4)==0 && v!=0;}catch{return false;}}
 public static void TapKey(byte vk){ keybd_event(vk,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(vk,0,2,IntPtr.Zero); }
 public static bool ForceForeground(IntPtr h){
   IntPtr fg=GetForegroundWindow(); if(fg==h) return true;
   uint pid; uint tT=GetWindowThreadProcessId(h,out pid); uint tF=GetWindowThreadProcessId(fg,out pid); uint tM=GetCurrentThreadId();
   AttachThreadInput(tM,tF,true); AttachThreadInput(tM,tT,true);
   bool r=SetForegroundWindow(h); BringWindowToTop(h);
   AttachThreadInput(tM,tF,false); AttachThreadInput(tM,tT,false);
   return GetForegroundWindow()==h || r;
 }
}
"@
$cfg=Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json
$steamRoot=[string]$cfg.steam_root
$sw=$cfg.ui.stray_windows
$allowProc=@('steam','steamwebhelper','gameoverlayui','phpstorm','phpstorm64','idea64','webstorm64','explorer','conhost','openconsole','windowsterminal','windowsconsolehost','powershell','pwsh','cmd')
$allowClass=@('Progman','WorkerW','Shell_TrayWnd','XamlExplorerHostIslandWindow','NotifyIconOverflowWindow','TopLevelWindowForOverflowXamlIsland','Windows.UI.Core.CoreWindow','CiceroUIWndFrame','Default IME','MSCTFIME UI')
$waitSec=5
if($sw){
  if(@($sw.allow_processes).Count -gt 0){ $allowProc=@($sw.allow_processes) }
  if(@($sw.allow_classes).Count -gt 0){ $allowClass=@($sw.allow_classes) }
  if($sw.close_wait_sec){ $waitSec=[int]$sw.close_wait_sec }
}
$allowProc=@($allowProc | ForEach-Object { ([string]$_).ToLower() })
$csv=Join-Path (Split-Path $Config -Parent) $(if($sw -and $sw.csv){[string]$sw.csv}else{'data\foreign_windows.csv'})

$steamPids=@()
foreach($p in (Get-Process -ErrorAction SilentlyContinue)){
  try{ if($p.Path -and $p.Path.StartsWith($steamRoot,[StringComparison]::OrdinalIgnoreCase)){ $steamPids+=$p.Id } }catch{}
}
Write-Host ('steam_root='+$steamRoot+'  steam pids='+($steamPids -join ','))
[SW]::Tops.Clear()
[void][SW]::EnumWindows([SW+EnumProc]{param($h,$l)[SW]::Cb($h,$l)},[IntPtr]::Zero)
$foreign=@()
foreach($h in [SW]::Tops){
  $cls=[SW]::C($h); $t=([SW]::T($h)).Trim(); $pid_=[SW]::P($h)
  if($allowClass -contains $cls){ continue }
  if($t.Length -eq 0){ continue }
  if([SW]::Cloaked($h)){ continue }
  if($steamPids -contains $pid_){ continue }
  $pn='(exited)'; try{ $pn=(Get-Process -Id $pid_ -ErrorAction Stop).ProcessName }catch{}
  if($allowProc -contains $pn.ToLower()){ continue }
  $foreign+=,[pscustomobject]@{ hwnd=$h; pid=$pid_; proc=$pn; class=$cls; title=$t; rect=[SW]::R($h) }
}
if($foreign.Count -eq 0){ Write-Host 'FOREIGN WINDOWS: none - screen is clean, cycle may run'; exit 0 }
Write-Host ('FOREIGN WINDOWS: '+$foreign.Count)
foreach($w in $foreign){ Write-Host ('  hwnd='+$w.hwnd+' pid='+$w.pid+' proc='+$w.proc+' class='+$w.class+' rect='+$w.rect+' title='+$w.title) }
if(-not $Do){ Write-Host 'report only (add -Do to close them)'; exit 3 }
$b=[System.Windows.Forms.SystemInformation]::VirtualScreen
$bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height)
$g=[System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size)
$png=Join-Path (Split-Path $csv -Parent) ('shots\{0}_STRAY_manual.png' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$bmp.Save($png,[System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
Write-Host ('evidence shot: '+$png)
if(-not (Test-Path $csv)){ Add-Content $csv 'ts,round,appid,class,title,proc,pid,hwnd,action' -Encoding UTF8 }
function Rec($w,$action){
  $f=@((Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),'-','-',[string]$w.class,[string]$w.title,[string]$w.proc,[string]$w.pid,[string]$w.hwnd,$action)
  Add-Content $csv ((($f | ForEach-Object { '"'+([string]$_ -replace '"','""')+'"' }) -join ',')) -Encoding UTF8
}
function Gone($hwnd){
  $dl=(Get-Date).AddSeconds($waitSec)
  while((Get-Date) -lt $dl){ if(-not [SW]::IsWindow($hwnd)){ return $true }; Start-Sleep -Milliseconds 300 }
  return (-not [SW]::IsWindow($hwnd))
}
foreach($w in $foreign){
  Write-Host ('  closing class='+$w.class+' title='+$w.title+' ...')
  Rec $w 'seen'
  [void][SW]::PostMessage($w.hwnd,0x0010,[IntPtr]::Zero,[IntPtr]::Zero)
  $ok=Gone $w.hwnd
  if(-not $ok){ [SW]::TapKey(0x12); [void][SW]::ForceForeground($w.hwnd); Start-Sleep -Milliseconds 300; [SW]::TapKey(0x0D); $ok=Gone $w.hwnd }
  if(-not $ok){ [SW]::TapKey(0x1B); $ok=Gone $w.hwnd }
  if($ok){ Write-Host '    CLOSED'; Rec $w 'closed' } else { Write-Host '    STILL THERE - needs a human'; Rec $w 'stuck' }
}
$left=@($foreign | Where-Object { [SW]::IsWindow($_.hwnd) }).Count
Write-Host ('remaining foreign: '+$left)
if($left -gt 0){ exit 4 }
exit 0
