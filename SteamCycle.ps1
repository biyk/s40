<#
  SteamCycle.ps1  (config-driven)
  Cycle: install -> run for N sec -> close -> UNINSTALL (verify removal).
  Automatically SKIPS games with a download error and remembers them in the skip-list CSV.
  All settings/candidates live in an external JSON "DB" (steam_config.json), not in this script.

  Usage:
    powershell -File SteamCycle.ps1                      # run cycle over candidate list
    powershell -File SteamCycle.ps1 -DryRun              # show decisions only, change nothing
    powershell -File SteamCycle.ps1 -Cleanup             # uninstall ALL currently installed apps, then exit
    powershell -File SteamCycle.ps1 -AppIds 2930280      # process a specific appid
    powershell -File SteamCycle.ps1 -RunSeconds 60
#>
param(
  [string]$Config = 'C:\Users\Name\Desktop\s40\steam_config.json',
  [int[]]$AppIds,
  [int]$RunSeconds,
  [switch]$DryRun,
  [switch]$Cleanup
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path $Config)) { throw "config not found: $Config" }
$cfg = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json

$steamRoot  = $cfg.steam_root
$steamApps  = Join-Path $steamRoot 'steamapps'
$contentLog = Join-Path $steamRoot 'logs\content_log.txt'
$skipFile   = $cfg.skip_file
$runLog     = $cfg.cycle_log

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

$nameMap = @{}
$candOrder = @()
foreach ($c in $cfg.candidates) { $nameMap[[int]$c.appid] = [string]$c.name; $candOrder += [int]$c.appid }
if ($AppIds) { $candOrder = $AppIds }

function Log($m){ "$((Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))  $m" | Out-File $runLog -Append -Encoding utf8; Write-Host $m }
function NameOf([int]$appid){ if($nameMap.ContainsKey($appid)){ return $nameMap[$appid] } return '?' }
function AcfPath([int]$appid){ Join-Path $steamApps ("appmanifest_" + $appid + ".acf") }

function Ensure-SkipFile{ if(-not (Test-Path $skipFile)){ 'appid,name,reason,first_seen,times_seen' | Out-File $skipFile -Encoding utf8 } }
function Get-SkipSet{ $h=@{}; if(Test-Path $skipFile){ Import-Csv $skipFile | ForEach-Object { try{ $h[[int]$_.appid]=$_ }catch{} } }; return $h }
function Add-Skip([int]$appid,[string]$name,[string]$reason){
  Ensure-SkipFile
  $reason = ($reason -replace '[^\x20-\x7E]','?')
  $cur = Get-SkipSet
  if($cur.ContainsKey($appid)){
    $rows = @(Import-Csv $skipFile)
    foreach($r in $rows){ if([int]$r.appid -eq $appid){ $r.times_seen=[int]$r.times_seen+1; $r.reason=$reason } }
    $rows | Export-Csv $skipFile -NoTypeInformation -Encoding utf8
  } else {
    [pscustomobject]@{ appid=$appid; name=$name; reason=$reason; first_seen=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); times_seen=1 } |
      Export-Csv $skipFile -NoTypeInformation -Append -Encoding utf8
  }
}

function Get-AppManifestState([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return @{ exists=$false; flags=-1; size=0 } }
  # ACF is UTF-8 without BOM - read it as UTF8 or a non-ASCII installdir becomes mojibake
  $c = Get-Content (AcfPath $appid) -Raw -Encoding UTF8
  $mfl = [regex]::Match($c,'"StateFlags"\s+"(\d+)"')
  $msz = [regex]::Match($c,'"SizeOnDisk"\s+"(\d+)"')
  $flags = if($mfl.Success){ [int]$mfl.Groups[1].Value } else { -1 }
  $size  = if($msz.Success){ [int64]$msz.Groups[1].Value } else { 0 }
  return @{ exists=$true; flags=$flags; size=$size }
}
# fully installed == StateFlags 4 AND some bytes on disk
function Test-Installed([int]$appid){ $s=Get-AppManifestState $appid; return ($s.exists -and $s.flags -eq 4 -and $s.size -gt 0) }

function Get-NewLogTail([long]$fromLen){
  if(-not (Test-Path $contentLog)){ return '' }
  $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite')
  try{ if($fromLen -gt $fs.Length){ $fromLen=0 }; [void]$fs.Seek($fromLen,'Begin'); $sr=New-Object System.IO.StreamReader($fs); $t=$sr.ReadToEnd(); $sr.Dispose(); return $t }
  finally { $fs.Dispose() }
}

function Invoke-SteamUri([string]$uri){ Start-Process $uri }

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

# Raise a Steam modal dialog (bypassing the foreground lock) and activate its default button.
function Confirm-SteamDialog([string[]]$titles){
  $deadline=(Get-Date).AddSeconds($dlgTimeout)
  while((Get-Date) -lt $deadline){
    $h=[NAT]::Find($titles)
    if($h -ne [IntPtr]::Zero){
      [NAT]::TapKey(0x12)                       # Alt tap releases the foreground lock
      [void][NAT]::BringWindowToTop($h)
      [void][NAT]::SetForegroundWindow($h)
      Start-Sleep -Milliseconds 400
      $r=New-Object NAT+RECT
      if([NAT]::GetWindowRect($h,[ref]$r)){
        $w=$r.right-$r.left; $ht=$r.bottom-$r.top
        [NAT]::Click(($r.left + [int]($w*$btnRelX)),($r.top + [int]($ht*$btnRelY)))
      }
      Start-Sleep -Milliseconds 200
      [NAT]::TapKey(13)
      return $true
    }
    Start-Sleep -Milliseconds 300
  }
  return $false
}

function Trigger-Install([int]$appid){
  Invoke-SteamUri ("steam://install/" + $appid)
  Start-Sleep -Seconds 2
  Confirm-SteamDialog $dlgTitles | Out-Null
  Start-Sleep -Seconds 2
  if(-not (Get-AppManifestState $appid).exists){ [NAT]::Click($btnX,$btnY); Start-Sleep -Seconds 1; [NAT]::TapKey(13) }
}

# returns 'installed' | 'failed:<reason>' | 'timeout'
function Wait-Install([int]$appid,[int]$timeoutSec){
  $start=(Get-Date)
  $fromLen = if(Test-Path $contentLog){ (Get-Item $contentLog).Length } else { 0 }
  while(((Get-Date)-$start).TotalSeconds -lt $timeoutSec){
    if(Test-Installed $appid){ return 'installed' }
    foreach($line in ((Get-NewLogTail $fromLen) -split "`n")){
      if($line -match ("AppID " + $appid + "\b")){
        foreach($sig in $failSig){ if($line -match $sig){ return ('failed:' + ($line -replace '^\s*\[[^\]]*\]\s*','').Trim()) } }
      }
    }
    Start-Sleep -Seconds $PollSec
  }
  return 'timeout'
}

function Get-GameProc([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return @() }
  $c = Get-Content (AcfPath $appid) -Raw -Encoding UTF8
  $inst = [regex]::Match($c,'"installdir"\s+"([^"]*)"').Groups[1].Value
  if(-not $inst){ return @() }
  $dir = Join-Path (Join-Path $steamApps 'common') $inst
  Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -and $_.Path.StartsWith($dir,[StringComparison]::OrdinalIgnoreCase) } catch { $false } }
}

# confirm an uninstall actually removed the manifest
function Wait-Uninstall([int]$appid,[int]$timeoutSec){
  $start=(Get-Date)
  while(((Get-Date)-$start).TotalSeconds -lt $timeoutSec){
    if(-not (Test-Path (AcfPath $appid))){ return $true }
    Start-Sleep -Seconds $PollSec
  }
  return (-not (Test-Path (AcfPath $appid)))
}

function Do-Uninstall([int]$appid){
  Log ("  uninstall appid=" + $appid)
  Invoke-SteamUri ("steam://uninstall/" + $appid)
  Start-Sleep -Seconds 2
  Confirm-SteamDialog $dlgTitles | Out-Null   # Steam shows an uninstall confirm dialog
  if(Wait-Uninstall $appid $UninstallTimeoutSec){ Log ("  REMOVED ok: appid=" + $appid) ; return $true }
  Log ("  WARN: appid=" + $appid + " still present after uninstall timeout")
  return $false
}

function Run-Close-Uninstall([int]$appid,[int]$seconds){
  Log ("  run appid=" + $appid + " for " + $seconds + " sec")
  Invoke-SteamUri ("steam://run/" + $appid)
  Start-Sleep -Seconds $LaunchSettle
  if(-not (Get-GameProc $appid)){ Log '  warning: game process not found; waiting anyway' }
  Start-Sleep -Seconds $seconds
  foreach($p in (Get-GameProc $appid)){ Log ("  closing PID=" + $p.Id + " " + $p.ProcessName); Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 3
  Do-Uninstall $appid | Out-Null
}

function Get-InstalledAppIds{
  $ids=@()
  Get-ChildItem $steamApps -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | ForEach-Object {
    $m=[regex]::Match($_.Name,'appmanifest_(\d+)\.acf'); if($m.Success){ $ids += [int]$m.Groups[1].Value }
  }
  return $ids
}

# ---------------- MAIN ----------------
Ensure-SkipFile

if ($Cleanup) {
  Log '=== CLEANUP: uninstalling all installed apps ==='
  foreach ($appid in (Get-InstalledAppIds)) {
    Log ("cleanup appid=" + $appid + " (" + (NameOf $appid) + ")")
    if (-not $DryRun) { foreach($p in (Get-GameProc $appid)){ Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }; Do-Uninstall $appid | Out-Null }
  }
  Log '=== CLEANUP DONE ==='
  return
}

$skip = Get-SkipSet
Log ("=== START SteamCycle; candidates=" + $candOrder.Count + "; DryRun=" + [bool]$DryRun + " ===")
foreach ($appid in $candOrder) {
  $name = NameOf $appid
  if ($skip.ContainsKey($appid)) { Log ("SKIP appid=" + $appid + " (" + $name + "): in skip-list -> " + $skip[$appid].reason); continue }
  Log ("TRY appid=" + $appid + " (" + $name + ")")
  if ($DryRun) { Log '  (DryRun: nothing started)'; continue }

  if (Test-Installed $appid) {
    Log '  already installed -> go straight to run/close/uninstall'
  } else {
    Trigger-Install $appid
    $res = Wait-Install $appid $InstallTimeoutSec
    if ($res -like 'failed:*') { Log ('  DOWNLOAD ERROR: ' + $res.Substring(7) + ' -> skip-list'); Add-Skip $appid $name $res.Substring(7); continue }
    if ($res -eq 'timeout')    { Log '  install timeout -> skip-list'; Add-Skip $appid $name 'install timeout'; continue }
  }

  Run-Close-Uninstall $appid $RunSeconds
  Log ("  CYCLE DONE for appid=" + $appid + " (" + $name + ").")
  break
}
Log '=== DONE ==='
