# test_nat_txt.ps1 (ASCII only) - offline regression for the SILENT MULTI-MINUTE HANG.
#
# Runs against the REAL code of the cycle (the NAT block is harvested from SteamOnceUI.ps1, so this
# test can never drift from what the cycle actually executes) and proves:
#  1. the block still compiles, and Txt() reads titles through SendMessageTimeout(SMTO_ABORTIFHUNG)
#     instead of GetWindowText, never frees its buffer and cannot write past it;
#  2. Txt() on a window whose thread is stuck INSIDE the WM_GETTEXT handler (q_hung_window.ps1 -
#     the faithful model of a loading/crashing game window) costs milliseconds;
#  3. a full visible-window enumeration (what Get-ForeignWindows / Handle-LaunchBlockers do on every
#     tick) stays bounded while such a window is on screen;
#  4. how much the OLD API costs on the same model - the number that decides whether GetWindowText
#     really was the 422 s trap or whether the stall came from Process.Path (now cached);
#  5. a normal live window still yields its real title, i.e. the fix does not blind the cycle.
#
# Why this exists: 2026-10-09 12:02:59 -> 12:10:01 a 90 s "wait for the game process" took 422 s and
# printed NOTHING in between - the loop was stuck inside one blocking cross-process call.
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$ok=0; $bad=0
function Check([string]$name,[bool]$cond){
  if($cond){ $script:ok++; Write-Output ('PASS '+$name) } else { $script:bad++; Write-Output ('FAIL '+$name) }
}
function Info([string]$t){ Write-Output ('info '+$t) }
$rawPs=@'
param($h,$toutMs)
Add-Type -Namespace RAW -Name G -MemberDefinition '[DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h,System.Text.StringBuilder s,int n);'
$sw=[Diagnostics.Stopwatch]::StartNew()
$sb=New-Object System.Text.StringBuilder 512
[void][RAW.G]::GetWindowText($h,$sb,512)
$sw.Stop()
[pscustomobject]@{ ms=[Math]::Round($sw.Elapsed.TotalMilliseconds); txt=$sb.ToString() }
'@

# ---------- 1. harvest + compile the exact NAT block of the cycle ----------
$src=Get-Content (Join-Path $root 'SteamOnceUI.ps1') -Raw -Encoding UTF8
$nat=$null
foreach($m in [regex]::Matches($src,'(?s)Add-Type @"(.*?)"@')){ if($m.Groups[1].Value -match 'class NAT'){ $nat=$m.Groups[1].Value; break } }
if($null -eq $nat){ Write-Output 'FAIL: NAT block not found in SteamOnceUI.ps1'; exit 1 }
Check 'NAT block found' $true
$txtBody=[regex]::Match($nat,'public static string Txt\(.*?(?=public static)','Singleline').Value
Check 'Txt body found' ($txtBody.Length -gt 0)
Check 'Txt uses SendMessageTimeout' ($txtBody -match 'SendMessageTimeout\(h,0x000D')
Check 'Txt guards with IsHungAppWindow' ($nat -match 'IsHungAppWindow')
Check 'Txt does NOT use blocking GetWindowText' (-not ($txtBody -match 'GetWindowText\('))
Check 'Txt never frees its buffer (use-after-free guard)' (-not ($nat -match 'FreeHGlobal\('))
Check 'Txt is guarded by a lock (static buffer)' ($nat -match 'lock\(TXT_LOCK\)')
Check 'title buffer is zeroed with 2-byte steps (no overshoot)' (-not ($nat -match 'for\(int i=0;i<[A-Za-z_0-9]+\*2;i\+=8\)'))
Check 'Find() reads titles via non-blocking Txt' ([regex]::Match($nat,'public static IntPtr Find\(.*?return found; \}','Singleline').Value -match 'Txt\(h\)')
try{ Invoke-Expression ('Add-Type -TypeDefinition @"'+$nat+'"@'); Check 'NAT compiles' $true }
catch{ Check ('NAT compiles -> '+$_.Exception.Message) $false; exit 1 }

# ---------- probe lifecycle ----------
function Start-Hung([int]$blockSec,[switch]$pump){
  $tag=[Guid]::NewGuid().ToString('N').Substring(0,8)
  $hf=Join-Path $env:TEMP ('s40_hung_'+$tag+'.txt')
  if(Test-Path $hf){ Remove-Item $hf -Force }
  $a=@('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $root 'q_hung_window.ps1'),'-BlockSec',$blockSec,'-HwndFile',$hf)
  if($pump){ $a+='-Pump' }
  $p=Start-Process -FilePath (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') `
       -ArgumentList $a -PassThru
  $hwnd=[IntPtr]::Zero; $dl=(Get-Date).AddSeconds(25)
  while((Get-Date) -lt $dl){
    if(Test-Path $hf){
      $v=([IO.File]::ReadAllText($hf)).Trim()
      if($v -match '^\d+$'){ $hwnd=[IntPtr]([long]::Parse($v)); break }
    }
    if(-not (Get-Process -Id $p.Id -ErrorAction SilentlyContinue)){ break }
    Start-Sleep -Milliseconds 200
  }
  try{ Remove-Item $hf -Force -ErrorAction Stop }catch{}
  return @{ pid=$p.Id; hwnd=$hwnd }
}
function Stop-Hung($g){
  if($null -eq $g){ return }
  try{ (Get-Process -Id $g.pid -ErrorAction Stop).Kill() | Out-Null }catch{}
  try{ [void](Wait-Process -Id $g.pid -Timeout 10) }catch{}
}

# ---------- 2. how much does the OLD API cost on a hung window (side runspace, main thread free) ----------
$gA=Start-Hung 12 -pump
if($gA.hwnd -eq [IntPtr]::Zero){ Write-Output 'FAIL: hung probe A published no HWND (q_hung_window.ps1 broken?)'; exit 1 }
Check 'hung probe A published its HWND' $true
$ps=[PowerShell]::Create()
[void]$ps.AddScript($rawPs).AddArgument($gA.hwnd).AddArgument(20000)
$ar=$ps.BeginInvoke()
$dlA=(Get-Date).AddMilliseconds(20000)
while(-not $ar.IsCompleted -and (Get-Date) -lt $dlA){ Start-Sleep -Milliseconds 100 }
if(-not $ar.IsCompleted){
  Check 'OLD API (raw GetWindowText) really blocks: still stuck after 20 s' $true
} else {
  $r=$ps.EndInvoke($ar)
  if($r.Count -eq 0){ Info 'raw GetWindowText measurement produced nothing' }
  else{
    $rawMs=[int]$r[0].ms
    if($rawMs -ge 2000){ Check ('OLD API (raw GetWindowText) blocked '+$rawMs+' ms on a hung window') $true }
    else{ Info ('OLD API returned in '+$rawMs+' ms on this model - GetWindowText is NOT the whole trap here; the other blocking call in that loop is Process.Path (now cached by Get-ProcPath), title="'+$r[0].txt+'"') }
  }
}
$ps.Dispose()
Stop-Hung $gA

# ---------- 3. the NEW Txt() on the same model: must be bounded ----------
$gB=Start-Hung 12 -pump
if($gB.hwnd -ne [IntPtr]::Zero){
  Check 'hung probe B published its HWND' $true
  $tmo0=[NAT]::TxtTimeouts
  $sw=[Diagnostics.Stopwatch]::StartNew()
  $t1=[NAT]::Txt($gB.hwnd)
  $sw.Stop()
  $msTxt=[Math]::Round($sw.Elapsed.TotalMilliseconds)
  Check ('NEW Txt on a hung window is bounded: '+$msTxt+' ms') ($msTxt -lt 1500)
  Check ('NEW Txt admits it failed instead of lying: "'+$t1+'"') ($t1.Length -eq 0)
  Check ('NEW Txt counted the timeout (TxtTimeouts '+$tmo0.' -> '+[NAT]::TxtTimeouts+')') ([NAT]::TxtTimeouts -gt $tmo0)
  # whole enumeration, i.e. what one tick of the stray/blocker gate costs with a hung window present
  $all=[NAT]::Tops()
  $sw2=[Diagnostics.Stopwatch]::StartNew()
  foreach($h in $all){ [void][NAT]::Txt($h); [void][NAT]::Cls($h); [void][NAT]::Cloaked($h) }
  $sw2.Stop()
  $msEnum=[Math]::Round($sw2.Elapsed.TotalMilliseconds)
  Check ('full scan of '+$all.Count+' visible windows (title+class+cloak) with a hung one inside: '+$msEnum+' ms') ($msEnum -lt 15000)
  Stop-Hung $gB
} else { Write-Output 'FAIL: hung probe B published no HWND' }

# ---------- 4. a normal window must still be readable ----------
$hSteam=[NAT]::Find(@('Steam'))
if($hSteam -ne [IntPtr]::Zero){
  $t=[NAT]::Txt($hSteam)
  Check ('live window still yields its title: "'+$t+'"') ($t.Length -gt 0)
} else { Info 'no window containing "Steam" on screen here - live-title check skipped' }
$hDesk=[NAT]::Find(@('Program Manager'))
if($hDesk -ne [IntPtr]::Zero){ Check ('shell window title read: "'+([NAT]::Txt($hDesk))+'"') (([NAT]::Txt($hDesk)).Length -gt 0) }
Check ('no leftover S40HUNGP window after the probes: '+([NAT]::Find(@('S40HUNGP')).ToString())) ([NAT]::Find(@('S40HUNGP')) -eq [IntPtr]::Zero)

Write-Output ('--- '+$ok+' PASS, '+$bad+' FAIL ---')
if($bad -gt 0){ exit 1 } else { Write-Output 'NAT TITLE READER OK' }
