# q_hung_window.ps1 (ASCII only) - a FAITHFUL offline model of what a game window does to the cycle.
#
# It creates one real top-level window whose WndProc blocks for -BlockSec seconds INSIDE the handling
# of WM_GETTEXT (0x000D) - exactly the situation that stalls the cycle: it walks every visible window
# reading titles, and a game that is loading / dying answers WM_GETTEXT late or never.
#
# The HWND is written to -HwndFile so the caller never has to search by title (searching would itself
# send WM_GETTEXT and consume the one-shot block).
#
# -Pump keeps the message loop running, so WM_GETTEXT is actually DISPATCHED into the blocking
# handler (a thread stuck inside a handler is what a real hung game window is). Without -Pump the
# thread stops pumping entirely and Windows answers title reads for such a window from the CACHED
# caption - measured 09.10: raw GetWindowText returned in 8 ms on the non-pumping model, so only the
# pumping model reproduces the real trap.
#
# Usage: q_hung_window.ps1 -BlockSec 20 -HwndFile C:\path\hwnd.txt [-Pump]
param([int]$BlockSec=20,[string]$HwndFile,[switch]$Pump)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies 'System','System.Drawing','System.Windows.Forms' -TypeDefinition @"
using System;
using System.Windows.Forms;
public class S40HangForm : Form{
  public int BlockSec=20;
  public bool Arm=false;
  protected override void WndProc(ref Message m){
    // first WM_GETTEXT (0x000D) AFTER Arm=true freezes this thread inside the handler - the window
    // stays on screen, the caption is still drawn by the system, but any title read from another
    // process must wait. Arming is done by the caller so nothing blocks while the HWND is published.
    if(Arm && m.Msg==0x000D){ Arm=false; System.Threading.Thread.Sleep(BlockSec*1000); }
    base.WndProc(ref m);
  }
}
"@
$f=New-Object S40HangForm
$f.Text='S40HUNGP'
$f.BlockSec=$BlockSec
$f.StartPosition='Manual'
$f.Location=New-Object System.Drawing.Point(-2000,-2000)
$f.Size=New-Object System.Drawing.Size(160,90)
$f.ShowInTaskbar=$false
[void]$f.Show()
[System.Windows.Forms.Application]::DoEvents()
if($HwndFile){ [IO.File]::WriteAllText($HwndFile,[string]$f.Handle.ToInt64()) }
$f.Arm=$true
# stay alive (and keep the window) until the test kills us
if($Pump){ [System.Windows.Forms.Application]::Run($f) } else { Start-Sleep -Seconds ($BlockSec+120) }
