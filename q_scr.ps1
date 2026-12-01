param([string]$Out = '_diag_scr.txt')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public class SCR {
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int idx);
}
'@
$rows = New-Object System.Collections.Generic.List[string]
$rows.Add('SM_CXSCREEN=' + [SCR]::GetSystemMetrics(0) + ' SM_CYSCREEN=' + [SCR]::GetSystemMetrics(1))
$rows.Add('SM_CXVIRTUALSCREEN=' + [SCR]::GetSystemMetrics(8) + ' SM_CYVIRTUALSCREEN=' + [SCR]::GetSystemMetrics(9))
$rows.Add('SM_CXFULLSCREEN(62)=' + [SCR]::GetSystemMetrics(62) + ' SM_CYFULLSCREEN(63)=' + [SCR]::GetSystemMetrics(63))
$rows.Add('SM_CXMAXTRACK(61)=' + [SCR]::GetSystemMetrics(61) + ' SM_CYMAXTRACK(62)=' + [SCR]::GetSystemMetrics(62))
foreach ($s in [Windows.Forms.Screen]::AllScreens) { $rows.Add('Screen ' + $s.DeviceName + ' bounds=' + $s.Bounds + ' work=' + $s.WorkingArea + ' primary=' + $s.Primary) }
[IO.File]::WriteAllLines((Join-Path $PSScriptRoot $Out), $rows, (New-Object Text.UTF8Encoding($true)))
Get-Content (Join-Path $PSScriptRoot $Out)
