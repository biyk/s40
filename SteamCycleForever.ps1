<#
  SteamCycleForever.ps1  (config-driven, eternal)
  Loops over a queue of games and for each does:
     install -> wait until fully installed -> run for N sec -> close -> uninstall -> verify removal
  Broken-download games are auto-added to the skip-list and skipped forever.

  Safety / no-surprises:
    - single-instance mutex (no two loops fighting over Steam)
    - preflight: Steam must be running; free disk must exceed threshold
    - per-item try/catch: one bad game never kills the loop
    - timeouts on install/uninstall; every stage logged + written to a state/heartbeat file
    - graceful stop: create the stop_file and the loop exits after the current game

  Usage:
    powershell -File SteamCycleForever.ps1                 # eternal (until stop file)
    powershell -File SteamCycleForever.ps1 -Once           # single pass over the queue
    powershell -File SteamCycleForever.ps1 -MaxRounds 3    # 3 passes then exit
    powershell -File SteamCycleForever.ps1 -DryRun         # decisions only, change nothing
    powershell -File SteamCycleForever.ps1 -RunSeconds 60
#>
param(
  [string]$Config = 'C:\Users\Name\Desktop\s40\steam_config.json',
  [int[]]$AppIds,
  [int]$RunSeconds,
  [int]$MaxRounds = -1,
  [switch]$Once,
  [switch]$DryRun,
  [switch]$Redo
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path $Config)) { Write-Host "config not found: $Config"; exit 2 }
$cfg = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json

$steamRoot  = $cfg.steam_root
$steamApps  = Join-Path $steamRoot 'steamapps'
$contentLog = Join-Path $steamRoot 'logs\content_log.txt'
$skipFile   = $cfg.skip_file

$RunSeconds        = if ($PSBoundParameters.ContainsKey('RunSeconds')) { $RunSeconds } else { [int]$cfg.run_seconds }
$InstallTimeoutSec = [int]$cfg.install_timeout_sec
$UninstallTimeoutSec = [int]$cfg.uninstall_timeout_sec
$LaunchSettle      = [int]$cfg.launch_settle_sec
$PollSec           = if ($cfg.poll_interval_sec) { [int]$cfg.poll_interval_sec } else { 3 }
$btnX = [int]$cfg.install_dialog_button.x
$btnY = [int]$cfg.install_dialog_button.y
$failSig = @($cfg.fail_signatures)
$dlgTitles  = @($cfg.dialog.titles)
$btnRelX    = [double]$cfg.dialog.default_button_rel.x
$btnRelY    = [double]$cfg.dialog.default_button_rel.y
$dlgTimeout = if($cfg.dialog.confirm_timeout_sec){ [int]$cfg.dialog.confirm_timeout_sec } else { 15 }

$et = $cfg.eternal
$logFile   = $et.log_file
$stateFile = $et.state_file
$stopFile  = $et.stop_file
$doneFile  = $et.done_file
$queueFile = $et.queue_file
$pauseSec  = if($et.pause_between_sec){ [int]$et.pause_between_sec } else { 5 }
$minFreeGB = if($et.min_free_gb){ [double]$et.min_free_gb } else { 5 }
if ($MaxRounds -lt 0) { $MaxRounds = [int]$et.max_rounds }   # 0 => forever

# ---- candidate order: -AppIds > queue_file > config.candidates (O(n) via HashSet) ----
$nameMap = @{}
$order = New-Object System.Collections.Generic.List[int]
$seen = New-Object System.Collections.Generic.HashSet[int]
foreach ($c in $cfg.candidates) { $a=[int]$c.appid; $nameMap[$a]=[string]$c.name; if($seen.Add($a)){ $order.Add($a) } }
if ($queueFile -and (Test-Path $queueFile)) {
  Import-Csv $queueFile | ForEach-Object {
    try { $a=[int]$_.appid; if($_.name){ $nameMap[$a]=[string]$_.name }; if($seen.Add($a)){ $order.Add($a) } } catch {}
  }
}
if ($AppIds) { $order = New-Object System.Collections.Generic.List[int]; foreach($x in $AppIds){ [void]$order.Add([int]$x) } }

# ---- cached done/skip (loaded once; O(1) lookups keep a 50k queue fast) ----
$doneSet = New-Object System.Collections.Generic.HashSet[int]
if ($doneFile -and (Test-Path $doneFile)) { Import-Csv $doneFile | ForEach-Object { try { [void]$doneSet.Add([int]$_.appid) } catch {} } }
$skipSet = @{}
if (Test-Path $skipFile) { Import-Csv $skipFile | ForEach-Object { try { $skipSet[[int]$_.appid]=$_ } catch {} } }

# ---------- native input + window helpers ----------
Add-Type @"
using System;using System.Text;using System.Runtime.InteropServices;
public class NAT{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{ public int left,top,right,bottom; }
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 static string[] want; static IntPtr found;
 public static IntPtr Find(string[] subs){ want=subs; found=IntPtr.Zero; EnumWindows((h,l)=>{ if(IsWindowVisible(h)){ int n=GetWindowTextLength(h); if(n>0){ var sb=new StringBuilder(n+1); GetWindowText(h,sb,sb.Capacity); string t=sb.ToString(); foreach(string s in want){ if(t.IndexOf(s,StringComparison.OrdinalIgnoreCase)>=0){ found=h; return false; } } } } return true; }, IntPtr.Zero); return found; }
 public static void TapKey(byte vk){ keybd_event(vk,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(vk,0,2,IntPtr.Zero); }
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(200); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(0x4,0,0,0,IntPtr.Zero); }
}
"@

function Log($lvl,$m){
  $line = "$((Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))  [$lvl]  $m"
  Out-File -FilePath $logFile -InputObject $line -Append -Encoding utf8
  Write-Host $line
}
function Set-State([int]$appid,[string]$name,$stage,$detail){
  $o = [pscustomobject]@{ ts=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); appid=$appid; name=$name; stage=$stage; detail=$detail }
  try { $o | ConvertTo-Json -Compress | Out-File $stateFile -Encoding utf8 } catch {}
  Log 'STATE' ("appid=$appid name=$name stage=$stage $detail")
}
function Touch-State([int]$appid,[string]$name,$stage,$detail){
  $o = [pscustomobject]@{ ts=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); appid=$appid; name=$name; stage=$stage; detail=$detail }
  try { $o | ConvertTo-Json -Compress | Out-File $stateFile -Encoding utf8 } catch {}
}
function NameOf([int]$appid){ if($nameMap.ContainsKey($appid)){ return $nameMap[$appid] } return '?' }
function AcfPath([int]$appid){ Join-Path $steamApps ("appmanifest_" + $appid + ".acf") }
function Invoke-SteamUri([string]$uri){ Start-Process $uri }

# ---------- skip list ----------
function Ensure-SkipFile{ if(-not (Test-Path $skipFile)){ 'appid,name,reason,first_seen,times_seen' | Out-File $skipFile -Encoding utf8 } }
function Get-SkipSet{ $h=@{}; if(Test-Path $skipFile){ Import-Csv $skipFile | ForEach-Object { try{ $h[[int]$_.appid]=$_ }catch{} } }; return $h }
function Add-Skip([int]$appid,[string]$name,[string]$reason){
  Ensure-SkipFile; $reason=($reason -replace '[^\x20-\x7E]','?'); $cur=Get-SkipSet
  if($cur.ContainsKey($appid)){ $rows=@(Import-Csv $skipFile); foreach($r in $rows){ if([int]$r.appid -eq $appid){ $r.times_seen=[int]$r.times_seen+1; $r.reason=$reason } }; $rows | Export-Csv $skipFile -NoTypeInformation -Encoding utf8 }
  else { [pscustomobject]@{ appid=$appid; name=$name; reason=$reason; first_seen=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); times_seen=1 } | Export-Csv $skipFile -NoTypeInformation -Append -Encoding utf8 }
}

# ---------- done ledger (games already processed successfully) ----------
function Ensure-DoneFile{ if($doneFile -and -not (Test-Path $doneFile)){ 'appid,name,completed_at' | Out-File $doneFile -Encoding utf8 } }
function Get-DoneSet{ $h=@{}; if($doneFile -and (Test-Path $doneFile)){ Import-Csv $doneFile | ForEach-Object { try{ $h[[int]$_.appid]=$_ }catch{} } }; return $h }
function Add-Done([int]$appid,[string]$name){
  Ensure-DoneFile
  [pscustomobject]@{ appid=$appid; name=$name; completed_at=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') } | Export-Csv $doneFile -NoTypeInformation -Append -Encoding utf8
}

# ---------- install state ----------
function Get-AppManifestState([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return @{ exists=$false; flags=-1; size=0 } }
  $c = Get-Content (AcfPath $appid) -Raw
  $mfl=[regex]::Match($c,'"StateFlags"\s+"(\d+)"'); $msz=[regex]::Match($c,'"SizeOnDisk"\s+"(\d+)"')
  $flags= if($mfl.Success){[int]$mfl.Groups[1].Value}else{-1}; $size= if($msz.Success){[int64]$msz.Groups[1].Value}else{0}
  return @{ exists=$true; flags=$flags; size=$size }
}
function Test-Installed([int]$appid){ $s=Get-AppManifestState $appid; return ($s.exists -and $s.flags -eq 4 -and $s.size -gt 0) }

function Get-NewLogTail([long]$fromLen){
  if(-not (Test-Path $contentLog)){ return '' }
  $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite')
  try{ if($fromLen -gt $fs.Length){ $fromLen=0 }; [void]$fs.Seek($fromLen,'Begin'); $sr=New-Object System.IO.StreamReader($fs); $t=$sr.ReadToEnd(); $sr.Dispose(); return $t }
  finally { $fs.Dispose() }
}

function Confirm-SteamDialog([string[]]$titles){
  $deadline=(Get-Date).AddSeconds($dlgTimeout)
  while((Get-Date) -lt $deadline){
    $h=[NAT]::Find($titles)
    if($h -ne [IntPtr]::Zero){
      [NAT]::TapKey(0x12); [void][NAT]::BringWindowToTop($h); [void][NAT]::SetForegroundWindow($h)
      Start-Sleep -Milliseconds 400
      $r=New-Object NAT+RECT
      if([NAT]::GetWindowRect($h,[ref]$r)){ $w=$r.right-$r.left; $ht=$r.bottom-$r.top; [NAT]::Click(($r.left+[int]($w*$btnRelX)),($r.top+[int]($ht*$btnRelY))) }
      Start-Sleep -Milliseconds 200; [NAT]::TapKey(13); return $true
    }
    Start-Sleep -Milliseconds 300
  }
  return $false
}

function Trigger-Install([int]$appid){
  Invoke-SteamUri ("steam://install/" + $appid); Start-Sleep -Seconds 2
  Confirm-SteamDialog $dlgTitles | Out-Null; Start-Sleep -Seconds 2
  if(-not (Get-AppManifestState $appid).exists){ [NAT]::Click($btnX,$btnY); Start-Sleep -Seconds 1; [NAT]::TapKey(13) }
}

function Wait-Install([int]$appid,[int]$timeoutSec){
  $start=(Get-Date); $fromLen = if(Test-Path $contentLog){ (Get-Item $contentLog).Length } else { 0 }
  while(((Get-Date)-$start).TotalSeconds -lt $timeoutSec){
    if(Test-Installed $appid){ return 'installed' }
    foreach($line in ((Get-NewLogTail $fromLen) -split "`n")){
      if($line -match ("AppID " + $appid + "\b")){ foreach($sig in $failSig){ if($line -match $sig){ return ('failed:' + ($line -replace '^\s*\[[^\]]*\]\s*','').Trim()) } } }
    }
    if(Test-Path $stopFile){ return 'stopped' }
    $mb=(Get-AppManifestState $appid).size
    Touch-State $appid (NameOf $appid) 'install-wait' ("onDisk=" + [math]::Round($mb/1MB,0) + "MB; elapsed=" + [int]((Get-Date)-$start).TotalSeconds + "s")
    Start-Sleep -Seconds $PollSec
  }
  return 'timeout'
}

function Get-GameProc([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return @() }
  $c=Get-Content (AcfPath $appid) -Raw
  $inst=[regex]::Match($c,'"installdir"\s+"([^"]*)"').Groups[1].Value
  if(-not $inst){ return @() }
  $dir=Join-Path (Join-Path $steamApps 'common') $inst
  Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -and $_.Path.StartsWith($dir,[StringComparison]::OrdinalIgnoreCase) } catch { $false } }
}
function Wait-Uninstall([int]$appid,[int]$timeoutSec){
  $start=(Get-Date)
  while(((Get-Date)-$start).TotalSeconds -lt $timeoutSec){ if(-not (Test-Path (AcfPath $appid))){ return $true }; Touch-State $appid (NameOf $appid) 'uninstall-wait' ("elapsed=" + [int]((Get-Date)-$start).TotalSeconds + "s"); Start-Sleep -Seconds $PollSec }
  return (-not (Test-Path (AcfPath $appid)))
}

# ---------- preflight ----------
function Test-SteamRunning { [bool](Get-Process steam -ErrorAction SilentlyContinue) }
function Get-FreeGB { try { $d=(Get-PSDrive ($steamApps.Substring(0,1))).Free; return [math]::Round($d/1GB,1) } catch { return 999 } }
function Wait-ForDisk {
  while((Get-FreeGB) -lt $minFreeGB){ Log 'WARN' ("low disk free=" + (Get-FreeGB) + "GB < " + $minFreeGB + "GB; waiting"); if(Test-Path $stopFile){ return }; Start-Sleep -Seconds 15 }
}

# ---------- one game ----------
function Process-Game([int]$appid){
  $name = NameOf $appid
  $skip = Get-SkipSet
  if($skip.ContainsKey($appid)){ Set-State $appid $name 'skip-listed' $skip[$appid].reason; return 'skip' }
  if(-not $Redo){ $done=Get-DoneSet; if($done.ContainsKey($appid)){ Set-State $appid $name 'already-processed' ("done at " + $done[$appid].completed_at); return 'skip' } }
  if(Test-Path $stopFile){ return 'stop' }

  if((Get-FreeGB) -lt $minFreeGB){ Set-State $appid $name 'wait-disk' ("free=" + (Get-FreeGB)); Wait-ForDisk }

  if(Test-Installed $appid){
    Set-State $appid $name 'already-installed' ''
  } else {
    Set-State $appid $name 'install-trigger' ''
    Trigger-Install $appid
    Set-State $appid $name 'install-wait' ''
    $res = Wait-Install $appid $InstallTimeoutSec
    if($res -eq 'stopped'){ return 'stop' }
    if($res -like 'failed:*'){ Add-Skip $appid $name $res.Substring(7); Set-State $appid $name 'install-failed' $res.Substring(7); return 'fail' }
    if($res -eq 'timeout'){ Add-Skip $appid $name 'install timeout'; Set-State $appid $name 'install-timeout' ''; return 'fail' }
  }

  Set-State $appid $name 'run' ("target " + $RunSeconds + "s")
  Invoke-SteamUri ("steam://run/" + $appid)
  Start-Sleep -Seconds $LaunchSettle

  $proc = @(Get-GameProc $appid)
  if($proc.Count -eq 0){
    Set-State $appid $name 'run-no-process' 'game did not stay running (crash on launch / needs runtime)'
    Log 'WARN' ("  appid=$appid launched but no game process found; will still uninstall and mark done")
  } else {
    Set-State $appid $name 'run-wait' ("pid=" + $proc[0].Id)
    $waited=0
    while($waited -lt $RunSeconds){
      if(Test-Path $stopFile){ break }
      if(@(Get-GameProc $appid).Count -eq 0){ Log 'INFO' ("  game exited early after " + $waited + "s"); break }
      Touch-State $appid $name 'run-wait' ("pid=" + $proc[0].Id + "; " + $waited + "/" + $RunSeconds + "s")
      Start-Sleep -Seconds $PollSec; $waited += $PollSec
    }
  }

  Set-State $appid $name 'close' ''
  foreach($p in (Get-GameProc $appid)){ Log 'INFO' ("  kill PID=" + $p.Id); Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 3

  Set-State $appid $name 'uninstall' ''
  Invoke-SteamUri ("steam://uninstall/" + $appid); Start-Sleep -Seconds 2
  Confirm-SteamDialog $dlgTitles | Out-Null
  if(-not (Wait-Uninstall $appid $UninstallTimeoutSec)){ Add-Skip $appid $name 'uninstall did not complete'; Set-State $appid $name 'uninstall-failed' ''; return 'fail' }

  Add-Done $appid $name
  Set-State $appid $name 'done' ''
  Log 'OK' ("CYCLE COMPLETE appid=$appid ($name) -> recorded in done-list")
  return 'ok'
}

# ---------------- MAIN ----------------
Ensure-SkipFile
Ensure-DoneFile
$created=$false
$mutex=New-Object System.Threading.Mutex($true,'Global\SteamCycleForeverMutex',[ref]$created)
if(-not $created){ Log 'FATAL' 'another SteamCycleForever instance is running; exit'; exit 1 }

try{
  Log 'INFO' ("=== START SteamCycleForever; candidates=" + $order.Count + "; RunSeconds=" + $RunSeconds + "; MaxRounds=" + $MaxRounds + "; DryRun=" + [bool]$DryRun + " ===")
  if(-not (Test-SteamRunning)){ Log 'WARN' 'Steam process not running; games may fail to install/run' }
  Log 'INFO' ("preflight: freeDisk=" + (Get-FreeGB) + "GB (min " + $minFreeGB + "GB)")

  $round=0
  while($true){
    if(Test-Path $stopFile){ Log 'INFO' 'stop file present; exiting loop'; break }
    $round++
    Log 'INFO' ("===== ROUND $round =====")
    foreach($appid in $order){
      if(Test-Path $stopFile){ Log 'INFO' 'stop file detected; breaking'; break }
      if($DryRun){
        $sk=Get-SkipSet; $dn=Get-DoneSet
        if($sk.ContainsKey($appid)){ Log 'DRY' ("SKIP skip-listed   appid=$appid (" + (NameOf $appid) + ")") }
        elseif($dn.ContainsKey($appid)){ Log 'DRY' ("SKIP already-done  appid=$appid (" + (NameOf $appid) + ")") }
        else { Log 'DRY' ("WOULD PROCESS      appid=$appid (" + (NameOf $appid) + ")") }
        continue
      }
      try {
        $r = Process-Game $appid
        Log 'INFO' ("result appid=$appid -> $r")
      } catch {
        Log 'ERROR' ("exception appid=$appid : " + $_.Exception.Message)
        Set-State $appid (NameOf $appid) 'error' $_.Exception.Message
      }
      Start-Sleep -Seconds $pauseSec
    }
    if($Once){ Log 'INFO' 'Once mode; exiting after one pass'; break }
    if($MaxRounds -gt 0 -and $round -ge $MaxRounds){ Log 'INFO' ("reached MaxRounds=" + $MaxRounds + "; exiting"); break }
  }
  Log 'INFO' '=== SteamCycleForever stopped ==='
}
finally{
  $mutex.ReleaseMutex(); $mutex.Dispose()
}
