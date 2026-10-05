param([int]$cx=797,[int]$cy=538,[int]$appid=952950)
$acf=Join-Path 'C:\Program Files (x86)\Steam\steamapps' ("appmanifest_"+$appid+".acf")
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System;using System.Runtime.InteropServices;
public class PC{
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 public static void Move(int x,int y){ SetCursorPos(x,y); }
 public static void Down(){ mouse_event(0x2,0,0,0,IntPtr.Zero); }
 public static void Up(){ mouse_event(0x4,0,0,0,IntPtr.Zero); }
}
"@
Write-Host ('before: manifest exists = ' + (Test-Path $acf))
Start-Process ("steam://uninstall/"+$appid)
Start-Sleep -Seconds 4
# pure click: move, small hover, down, up - NO window focus manipulation
[PC]::Move($cx,$cy); Start-Sleep -Milliseconds 400
[PC]::Move($cx,$cy); Start-Sleep -Milliseconds 200
[PC]::Down(); Start-Sleep -Milliseconds 80; [PC]::Up()
Write-Host ('pure clicked '+$cx+','+$cy)
Start-Sleep -Seconds 6
if(-not (Test-Path $acf)){ Write-Host 'REMOVED OK' } else { Write-Host 'still present after click' }
