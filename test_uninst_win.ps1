# Trigger steam://uninstall/<appid> then enumerate ALL visible top-level windows
# (title+rect+pid) to find out whether the uninstall dialog is a separate window.
param([int]$Appid=952950)
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class EN{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{ public int left,top,right,bottom; }
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 public static System.Collections.ArrayList List=new System.Collections.ArrayList();
 public static void Run(){ EnumWindows((h,l)=>{ if(!IsWindowVisible(h))return true; int n=GetWindowTextLength(h); string t=""; if(n>0){var sb=new StringBuilder(n+1);GetWindowText(h,sb,sb.Capacity);t=sb.ToString();} var cs=new StringBuilder(256); GetClassName(h,cs,cs.Capacity); RECT r; GetWindowRect(h,out r); uint pid; GetWindowThreadProcessId(h,out pid); if(t.Length>0 || r.right-r.left>50){ List.Add("hwnd="+h+" pid="+pid+" class="+cs+" title=["+t+"] rect="+r.left+","+r.top+","+r.right+","+r.bottom); } return true; }, IntPtr.Zero); }
}
"@
Start-Process ("steam://uninstall/"+$Appid)
Start-Sleep -Seconds 5
[EN]::Run()
foreach($s in [EN]::List){ Write-Host $s }
