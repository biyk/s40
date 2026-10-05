param([int]$cx=797,[int]$cy=538)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Runtime.InteropServices;
public class CO{
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
}
"@
[CO]::SetCursorPos($cx,$cy); Start-Sleep -Milliseconds 400
[CO]::SetCursorPos($cx,$cy); Start-Sleep -Milliseconds 200
[CO]::mouse_event(0x2,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 80; [CO]::mouse_event(0x4,0,0,0,[IntPtr]::Zero)
Write-Host ('clicked '+$cx+','+$cy)
