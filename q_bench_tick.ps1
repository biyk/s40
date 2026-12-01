# q_bench_tick.ps1 (ASCII only) - read-only measurement of ONE tick of the STEP7 run-wait loop:
# how long do Get-GameProc / Get-SteamClientPids / window enumeration actually cost.
# Touches nothing: no clicks, no Steam URIs, no files written outside $env:TEMP.
function T([string]$name,[scriptblock]$b){
  $sw=[Diagnostics.Stopwatch]::StartNew()
  $r=& $b
  $sw.Stop()
  $n='(null)'; if($r -ne $null){ $n=@($r).Count }
  Write-Host ('  '+$name+' = '+[Math]::Round($sw.Elapsed.TotalMilliseconds)+' ms  (result count='+$n+')')
  return $sw.Elapsed.TotalMilliseconds
}
$steamRoot='C:\Program Files (x86)\Steam'
$common=Join-Path $steamRoot 'steamapps\common'
Write-Host '--- one tick of STEP7 run-wait, measured ---'
$t1=T 'Get-Process total count' { (Get-Process).Count }
$t2=T 'Get-SteamClientPids-style sweep (every process .Path)' {
  $ids=@(); foreach($p in (Get-Process -ErrorAction SilentlyContinue)){ try{ if($p.Path -and $p.Path.StartsWith($steamRoot,[StringComparison]::OrdinalIgnoreCase) -and -not $p.Path.StartsWith($common,[StringComparison]::OrdinalIgnoreCase)){ $ids+=$p.Id } }catch{} }
  $ids
}
$t3=T 'Get-GameProc-style sweep (every process .Path vs game dir)' {
  Get-Process -ErrorAction SilentlyContinue | Where-Object { try{ $_.Path -and $_.Path.StartsWith($common,[StringComparison]::OrdinalIgnoreCase) }catch{ $false } }
}
$t4=T 'ACF read once (Read-AcfText style)' {
  $f=@(Get-ChildItem (Join-Path $steamRoot 'steamapps') -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | Select-Object -First 1)
  if($f.Count -eq 0){ return 'no manifest' }
  $fs=[IO.File]::Open($f[0].FullName,'Open','Read','ReadWrite'); $sr=New-Object IO.StreamReader($fs,(New-Object Text.UTF8Encoding($false))); $t=$sr.ReadToEnd(); $sr.Dispose(); $fs.Dispose()
  [regex]::Match($t,'"installdir"\s+"([^"]*)"').Groups[1].Value
}
Add-Type -AssemblyName System.Windows.Forms
$t5=T 'full-screen screenshot (Shot cost, only when a dialog was found)' {
  $b=[System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height)
  $g=[System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size)
  $p=Join-Path $env:TEMP ('bench_shot_'+[Guid]::NewGuid().ToString('N').Substring(0,4)+'.png')
  $bmp.Save($p,[System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose(); Remove-Item $p -Force -ErrorAction SilentlyContinue
  'shot'
}
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class BNAT{
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h,int attr,out int val,int size);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Tops(){ var list=new List<IntPtr>(); EnumWindows((h,l)=>{ if(IsWindowVisible(h)) list.Add(h); return true; }, IntPtr.Zero); return list; }
 public static string Cls(IntPtr h){ var s=new StringBuilder(512); GetClassName(h,s,s.Capacity); return s.ToString(); }
 public static string Txt(IntPtr h){ var s=new StringBuilder(1024); GetWindowText(h,s,s.Capacity); return s.ToString(); }
 public static bool Cloaked(IntPtr h){ int v; try{ return DwmGetWindowAttribute(h,14,out v,4)==0 && v!=0; }catch{ return false; } }
}
"@
$t6=T 'Get-ComponentDialogs-style pass: Tops() + Cls/Txt/Cloaked per window' {
  $res=@()
  foreach($h in [BNAT]::Tops()){
    $cls=[BNAT]::Cls($h)
    $t=([BNAT]::Txt($h)).Trim()
    if($t.Length -eq 0){ continue }
    if([BNAT]::Cloaked($h)){ continue }
    $res+=,$cls
  }
  $res
}
Write-Host '--- summary ---'
$sum=[Math]::Round($t2+$t3+$t4+$t6)
Write-Host ('  silent tick (no dialogs on screen) ~ '+$sum+' ms + Sleep(PollSec=3) 3000 ms')
Write-Host ('  => iterations to burn 60 waited-seconds: 20; real time = 20 * (above) sec')
Write-Host ('  NOTE $waited += $PollSec counts SLEEP only, so every ms of work silently extends the real wait')
