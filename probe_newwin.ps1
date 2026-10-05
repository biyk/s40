# probe_newwin.ps1 (ASCII only, READ-ONLY except the focus/shot at the end)
# Dump every visible top-level window (also untitled ones) + child windows of Steam pids,
# then bring the Steam/dialog window to the front and take a full screenshot.
param([switch]$NoFocus)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class PW{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{public int left,top,right,bottom;}
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll",EntryPoint="EnumChildWindows")] public static extern bool EnumChildren(EnumProc cb,IntPtr parent,IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h,int idx);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Top=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ Top.Add(h); return true; }
 public static string T(IntPtr h){var s=new StringBuilder(1024);GetWindowText(h,s,1024);return s.ToString();}
 public static string C(IntPtr h){var s=new StringBuilder(512);GetClassName(h,s,512);return s.ToString();}
 public static uint P(IntPtr h){uint p;GetWindowThreadProcessId(h,out p);return p;}
 public static string R(IntPtr h){RECT r;GetWindowRect(h,out r);return r.left+","+r.top+","+r.right+","+r.bottom+" "+(r.right-r.left)+"x"+(r.bottom-r.top);}
 public static void TapAlt(){ keybd_event(0x12,0,0,IntPtr.Zero); keybd_event(0x12,0,2,IntPtr.Zero); }
}
"@
$out='C:\Users\Name\Desktop\s40\data\newwin.txt'
if(Test-Path $out){ Remove-Item $out -Force }
function Say($s){ Add-Content $out $s -Encoding UTF8; Write-Host $s }

Say('=== screen: '+([System.Windows.Forms.SystemInformation]::VirtualScreen).Width+'x'+([System.Windows.Forms.SystemInformation]::VirtualScreen).Height+' ===')
Say('=== powershell processes (who is still running) ===')
foreach($p in (Get-Process powershell,pwsh -ErrorAction SilentlyContinue)){
  $cl=(Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)" -ErrorAction SilentlyContinue).CommandLine
  Say('  pid='+$p.Id+' start='+$p.StartTime.ToString('HH:mm:ss')+' cmd='+$cl)
}
Say('=== steam processes ===')
foreach($p in (Get-Process steam -ErrorAction SilentlyContinue)){ Say('  pid='+$p.Id+' path='+$p.Path) }

$steamPids=@(Get-Process steam -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
Say('=== ALL visible top-level windows ===')
[PW]::Top.Clear()
[PW]::EnumWindows([PW+EnumProc]{param($h,$l)[PW]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
foreach($h in [PW]::Top){
  if(-not [PW]::IsWindowVisible($h)){ continue }
  $pid_=[PW]::P($h); $t=[PW]::T($h); $c=[PW]::C($h)
  $mark=''
  if($steamPids -contains $pid_){ $mark='  <<< STEAM' }
  if($t.Trim().Length -eq 0 -and -not ($steamPids -contains $pid_)){ continue }
  Say(('  hwnd={0,-10} pid={1,-7} class={2,-28} rect={3,-28} title={4}{5}' -f $h,$pid_,$c,[PW]::R($h),$t,$mark))
}
Say('=== child windows of every STEAM top-level window ===')
[PW]::Top.Clear()
[PW]::EnumWindows([PW+EnumProc]{param($h,$l)[PW]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
$parents=@([PW]::Top | Where-Object { ($steamPids -contains [PW]::P($_)) -and [PW]::IsWindowVisible($_) })
foreach($h in $parents){
  Say('  parent hwnd='+$h+' class='+[PW]::C($h)+' title='+[PW]::T($h)+' rect='+[PW]::R($h))
  $kids=New-Object System.Collections.Generic.List[IntPtr]
  [void][PW]::EnumChildren([PW+EnumProc]{param($k,$l)[PW]::Cb($k,$l)},$h,[IntPtr]::Zero)
  foreach($k in @([PW]::Top)){
    $kt=[PW]::T($k); $kc=[PW]::C($k)
    if([PW]::IsWindowVisible($k) -and ($kt.Trim().Length -gt 0 -or $kc -match 'Button|Static|Edit')){
      Say('      child hwnd='+$k+' class='+$kc+' rect='+[PW]::R($k)+' text='+$kt)
    }
  }
  [PW]::Top.Clear()
}

if(-not $NoFocus){
  Say('=== bringing Steam to front and shooting ===')
  [PW]::Top.Clear()
  [PW]::EnumWindows([PW+EnumProc]{param($h,$l)[PW]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
  $target=[PW]::Top | Where-Object { ([PW]::T($_) -eq 'Steam' -or [PW]::C($_) -match 'SDL_app|Steam') -and [PW]::IsWindowVisible($_) } | Select-Object -First 1
  [PW]::TapAlt()
  if($target){ [void][PW]::BringWindowToTop($target); [void][PW]::SetForegroundWindow($target); Say('  focus hwnd='+$target+' title='+[PW]::T($target)) }
  Start-Sleep -Milliseconds 1200
  Say('  foreground now hwnd='+[PW]::GetForegroundWindow()+' title='+[PW]::T([PW]::GetForegroundWindow()))
  $b=[System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height)
  $g=[System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size)
  $png='C:\Users\Name\Desktop\s40\data\shots\newwin_front.png'
  $bmp.Save($png,[System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
  Say('  shot '+$png)
}
Say('=== done. report saved to '+$out+' ===')
