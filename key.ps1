param([int]$vk=27)
Add-Type @"
using System;using System.Runtime.InteropServices;
public class KK{ [DllImport("user32.dll")] public static extern void keybd_event(byte k,byte s,uint f,IntPtr e);
 public static void Tap(int vk){ keybd_event((byte)vk,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event((byte)vk,0,2,IntPtr.Zero);} }
"@
[KK]::Tap($vk)
"pressed vk=$vk"
