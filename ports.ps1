# restore library state
Add-Type @"
using System;using System.Runtime.InteropServices;
public class K{ [DllImport("user32.dll")] public static extern void keybd_event(byte k,byte s,uint f,IntPtr e);
 public static void Esc(){ keybd_event(0x1B,0,0,IntPtr.Zero); keybd_event(0x1B,0,2,IntPtr.Zero);} }
"@
[K]::Esc()
# list steam-related pids and their listening ports
$pids = Get-Process steam,steamwebhelper,gameoverlayui,SteamService -ErrorAction SilentlyContinue | Select-Object -Expand Id -Unique
"steam pids: " + ($pids -join ',')
$conns = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue
foreach($p in $pids){
  $lc = $conns | Where-Object { $_.OwningProcess -eq $p }
  foreach($c in $lc){ "pid=$p listen $($c.LocalAddress):$($c.LocalPort)" }
}
"--- probe common local server ports ---"
foreach($port in 27060,27061,27062,8080,8085){
  try{
    $r=Invoke-WebRequest -Uri "http://127.0.0.1:$port/localserver/GetAuthSessionForWeb" -UseBasicParsing -TimeoutSec 3
    "PORT $port STATUS=$($r.StatusCode) LEN=$($r.Content.Length)"
    $b=$r.Content; if($b.Length -gt 300){$b=$b.Substring(0,300)}; "  body=$b"
  }catch{ "PORT $port ERR=" + $_.Exception.Message.Split("`n")[0] }
}
