Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class W {
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  public delegate bool EnumWindowsProc(IntPtr h, IntPtr l);
  public static List<IntPtr> Wins = new List<IntPtr>();
  public static bool Cb(IntPtr h, IntPtr l){ if(IsWindowVisible(h)){ Wins.Add(h);} return true; }
  public static string Title(IntPtr h){ var sb=new StringBuilder(256); GetWindowText(h,sb,256); return sb.ToString(); }
  public static string Class(IntPtr h){ var sb=new StringBuilder(256); GetClassName(h,sb,256); return sb.ToString(); }
  public static uint Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h,out p); return p; }
}
"@
# bring Steam to front
Start-Process 'steam://open/main'
Start-Sleep -Seconds 3
[W]::Wins.Clear()
[W]::EnumWindows([W+EnumWindowsProc]{param($h,$l) [W]::Cb($h,$l)}, [IntPtr]::Zero) | Out-Null
foreach($h in [W]::Wins){
  $t=[W]::Title($h); $c=[W]::Class($h); $p=[W]::Pid($h)
  if($t -match 'Steam' -or $c -match 'Steam' -or $p -eq 3248){
    "HWND=$h pid=$p class=$c title=$t"
  }
}
