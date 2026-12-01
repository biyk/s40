# probe_steamdlg.ps1 (ASCII only) - study a NEW window that appears after pressing PLAY:
# enumerate every window of the given pids with class/rect/style, and grab its pixels by HWND
# (PrintWindow) so occlusion by the IDE does not matter.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File probe_steamdlg.ps1 [-Pids 5388,3392] [-Out data\shots\dlg_probe.png]
param(
  # NOTE: with -File, "-Pids 5388,3392" arrives as ONE string, so take a string and split it here.
  # 'auto' (default) = every pid of the Steam processes + every pid under steamapps\common (games).
  [string]$Pids = 'auto',
  [string]$Out = 'steamdlg_probe.png'
)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$steamRoot='C:\Program Files (x86)\Steam'
$pidList=@()
if($Pids -ieq 'auto'){
  foreach($p in (Get-Process -ErrorAction SilentlyContinue)){
    $in=($p.Name -match '^(steam|steamwebhelper|GameOverlayUI)$')
    if(-not $in){ try { if($p.Path -and $p.Path.StartsWith($steamRoot+'\steamapps\common',[StringComparison]::OrdinalIgnoreCase)){ $in=$true } } catch {} }
    if($in){ $pidList+=$p.Id }
  }
  $pidList=@($pidList | Sort-Object -Unique)
  'auto pids ('+$pidList.Count+'): '+($pidList -join ', ')
  foreach($p in (Get-Process -Id $pidList -ErrorAction SilentlyContinue)){ '  pid='+$p.Id+' name='+$p.Name }
}else{
  $pidList=@($Pids -split ',' | ForEach-Object { [int]$_.Trim() } | Where-Object { $_ -gt 0 })
}
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class DLG{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{ public int left,top,right,bottom; }
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p,EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern uint GetWindowLong(IntPtr h,int i);
 [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h,IntPtr hdc,uint flags);
 public static System.Collections.Generic.List<string> Top(uint[] want){
   var r=new System.Collections.Generic.List<string>();
   EnumWindows((h,l)=>{ uint pid; GetWindowThreadProcessId(h,out pid);
     bool mine=false; foreach(int w in want){ if((uint)w==pid){ mine=true; break; } }
     if(mine){ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity);
       var cn=new StringBuilder(256); GetClassName(h,cn,cn.Capacity);
       RECT rc; GetWindowRect(h,out rc);
       r.Add(string.Format("HWND={0}|VIS={1}|CLASS={2}|TITLE={3}|RECT={4},{5},{6},{7} ({8}x{9})|STYLE=0x{10:X}|PARENT={11}",
         h.ToInt64(),IsWindowVisible(h),cn.ToString(),sb.ToString(),rc.left,rc.top,rc.right,rc.bottom,
         rc.right-rc.left,rc.bottom-rc.top,GetWindowLong(h,-16),GetParent(h).ToInt64())); }
     return true; },IntPtr.Zero);
   return r;
 }
 public static System.Collections.Generic.List<string> Children(IntPtr parent){
   var r=new System.Collections.Generic.List<string>();
   EnumChildWindows(parent,(h,l)=>{ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity);
     var cn=new StringBuilder(256); GetClassName(h,cn,cn.Capacity); RECT rc; GetWindowRect(h,out rc);
     r.Add(string.Format("  child HWND={0}|CLASS={1}|TITLE={2}|RECT={3},{4},{5},{6} ({7}x{8})",
       h.ToInt64(),cn.ToString(),sb.ToString(),rc.left,rc.top,rc.right,rc.bottom,rc.right-rc.left,rc.bottom-rc.top));
     return true; },IntPtr.Zero);
   return r;
 }
}
"@
$found=[DLG]::Top([System.UInt32[]]$pidList)
'--- top-level windows of pids '+($pidList -join ',')+' ---'
foreach($f in $found){ Write-Host $f }
$fg=[DLG]::GetForegroundWindow(); Write-Host ('foreground HWND='+$fg.ToInt64())

# capture each visible window by handle
if(-not [IO.Path]::IsPathRooted($Out)){ $Out=Join-Path 'C:\Users\Name\Desktop\s40\data\shots' $Out }
New-Item -ItemType Directory -Force (Split-Path $Out -Parent) | Out-Null
foreach($f in $found){
  $m=[regex]::Match($f,'HWND=(\d+)\|VIS=(\w+).*?RECT=(-?\d+),(-?\d+),(-?\d+),(-?\d+) \((\d+)x(\d+)\)')
  if(-not $m.Success){ continue }
  $h=[IntPtr]([int64]::Parse($m.Groups[1].Value))
  $w=[int]$m.Groups[7].Value; $ht=[int]$m.Groups[8].Value
  if($w -lt 40 -or $ht -lt 40){ continue }
  $cls=[regex]::Match($f,'CLASS=([^|]*)').Groups[1].Value
  $ttl=[regex]::Match($f,'TITLE=([^|]*)').Groups[1].Value
  $bmp=New-Object System.Drawing.Bitmap($w,$ht)
  $g=[System.Drawing.Graphics]::FromImage($bmp)
  $hdc=$g.GetHdc()
  $ok=[DLG]::PrintWindow($h,$hdc,2)
  $g.ReleaseHdc($hdc); $g.Dispose()
  $tag=($ttl -replace '[^\w]','_').Trim('_'); if($tag.Length -gt 30){ $tag=$tag.Substring(0,30) }
  $p=Join-Path (Split-Path $Out -Parent) ((Get-Date -Format 'yyyyMMdd_HHmmss_')+'dlg_'+$tag+'.png')
  if($ok){ $bmp.Save($p,[System.Drawing.Imaging.ImageFormat]::Png) }
  $bmp.Dispose()
  Write-Host ('PRINTWINDOW ok='+$ok+' size='+$w+'x'+$ht+' class='+$cls+' -> '+$p)
  Write-Host '  children:'
  foreach($c in [DLG]::Children($h)){ Write-Host $c }
}
