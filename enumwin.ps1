Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class EW{
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowRect(IntPtr h,out RECT r);
 [StructLayout(LayoutKind.Sequential)] public struct RECT{public int left,top,right,bottom;}
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 public static List<IntPtr> Wins=new List<IntPtr>();
 public static bool Cb(IntPtr h,IntPtr l){ if(IsWindowVisible(h)){ Wins.Add(h);} return true;}
 public static string T(IntPtr h){var s=new StringBuilder(512);GetWindowText(h,s,512);return s.ToString();}
}
"@
[EW]::Wins.Clear()
[EW]::EnumWindows([EW+EnumProc]{param($h,$l)[EW]::Cb($h,$l)},[IntPtr]::Zero)|Out-Null
foreach($h in [EW]::Wins){
  $t=[EW]::T($h)
  if($t.Trim().Length -gt 0){
    $r=New-Object EW+RECT; [void][EW]::GetWindowRect($h,[ref]$r)
    Write-Host ('{0,-8} {1,-40} rect={2},{3},{4},{5}' -f $h,$t,$r.left,$r.top,$r.right,$r.bottom)
  }
}
