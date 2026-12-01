# test_proc_snap.ps1 (ASCII only) - offline regression for the PROCESS-SNAPSHOT rework of 2026-10-09.
# It pulls the real functions out of SteamOnceUI.ps1 with the AST (no copy-paste, so the test can
# never drift from the cycle), then proves two things with numbers:
#   1) nobody in the hot path reads Process.Path per pid any more. That cost 10 932 ms warm /
#      50 008 ms cold per sweep, single reads up to 21 114 ms (svchost), and turned "wait up to
#      90 s" into 422 s: round 32, appid 4185120 - Steam logged the launch at 12:03:00, the cycle
#      only saw the process at 12:10:01, and the following "play 60 s" wait then sat silent for
#      another 75 minutes with the game still running.
#   2) the launch is now confirmed by the cheap console_log line "Game process added : AppID ..,
#      ProcID ..", and every pid question is answered by ONE non-blocking WMI snapshot.
$ErrorActionPreference = 'Stop'
$root = 'C:\Users\Name\Desktop\s40'
$srcPath = Join-Path $root 'SteamOnceUI.ps1'
$src = Get-Content -LiteralPath $srcPath -Raw -Encoding UTF8
$ok = 0; $bad = 0
function Check([string]$name, [bool]$cond) {
  if ($cond) { $script:ok++; 'PASS ' + $name } else { $script:bad++; 'FAIL ' + $name }
}

# ---- stubs the extracted functions rely on (same values the cycle computes from steam_config) ----
$cfg = Get-Content -LiteralPath (Join-Path $root 'steam_config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$steamRoot = [string]$cfg.steam_root
$steamApps = Join-Path $steamRoot 'steamapps'
$consoleLog = Join-Path $steamRoot 'logs\console_log.txt'
function Log($m) { Write-Host ('LOG: ' + $m) }
$script:ProcSnap = @{}
$script:ProcSnapAt = $null
$script:ProcSnapMs = 0
$script:ProcSnapReads = 0
$script:ProcSnapForceAt = $null
$script:InstDirCache = @{}
$ProcSnapTtlMs = 1500
$ProcSnapMinForceMs = 1000
if ($cfg.ui.proc_snapshot) {
  if ($cfg.ui.proc_snapshot.ttl_ms) { $ProcSnapTtlMs = [int]$cfg.ui.proc_snapshot.ttl_ms }
  if ($cfg.ui.proc_snapshot.min_force_ms) { $ProcSnapMinForceMs = [int]$cfg.ui.proc_snapshot.min_force_ms }
}

# ---- 1) static: the per-pid Path sweep must be gone from the whole script ----
Check 'old per-pid reader Get-ProcPath is gone' ($src -notmatch 'Get-ProcPath')
Check 'old ProcPathCache/ProcPathReads are gone' (-not ($src -match 'ProcPathCache|ProcPathReads'))
$codeOnly = ($src -split "`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
# case-SENSITIVE check: snapshot fields are spelled ".path" (lowercase) and are exactly what we
# want to keep; the forbidden thing is reading ".Path" off a System.Diagnostics.Process object.
Check 'no Process.Path read left in executable code' (-not ($codeOnly -cmatch '\$\w+\.Path'))
Check 'config has ui.proc_snapshot' ($null -ne $cfg.ui.proc_snapshot)

# ---- 2) harvest the real functions ----
$ast = [System.Management.Automation.Language.Parser]::ParseFile($srcPath, [ref]$null, [ref]$null)
$names = @('Update-ProcSnap','Test-PidFromSteamRoot','Get-SteamPids','Get-SteamClientPids','AcfPath','Read-AcfText','Resolve-GameInstallDirRaw','Get-GameInstallDir','Get-GameProc','Get-LaunchProcId')
$bodies = @{}
foreach ($n in $names) {
  $fn = $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true) | Select-Object -First 1
  if (-not $fn) { Check ('function found in SteamOnceUI.ps1: ' + $n) $false; continue }
  $bodies[$n] = $fn.Extent.Text
  Invoke-Expression $fn.Extent.Text
}
Check ('all ' + $names.Count + ' functions harvested') ($bodies.Count -eq $names.Count)
foreach ($n in @('Get-SteamPids','Get-SteamClientPids','Get-GameProc')) {
  $b = $bodies[$n]
  if ($b) {
    Check ($n + ' answers from the snapshot') ($b -match 'ProcSnap')
    Check ($n + ' no longer enumerates all processes') (-not ($b -match 'Get-Process -ErrorAction'))
  }
}
$b = $bodies['Get-LaunchProcId']
Check 'Get-LaunchProcId reads the Game-process-added line' ($b -match 'Game process added')
Check 'Get-LaunchProcId parses ProcID' ($b -match 'ProcID')
Check 'Get-LaunchProcId opens console_log shared ReadWrite' ($b -match "Open.*Read.*ReadWrite")
Check 'Get-LaunchProcId seeks from the pre-launch offset' ($b -match 'Seek')
Check 'Run-Pass invalidates the snapshot' ($src -match 'ProcSnapAt=\$null')
# the "never taken yet" sentinel must stay $null: comparing against [DateTime]::MinValue made the
# age -Infinity, which is smaller than the TTL, so Update-ProcSnap returned at once with an EMPTY
# snapshot - Get-SteamPids would have found no Steam pid and the stray gate would have declared
# every Steam window foreign.
Check 'no MinValue sentinel left in the snapshot code' (-not ($src -match 'ProcSnap(At|ForceAt)=\[DateTime\]::MinValue'))
# STEP7 must ask the log BEFORE the process list (order inside the wait loop)
$iRun = $src.IndexOf('Invoke-SteamUri ("steam://run/"+$appid)')
$iLog = $src.IndexOf('Get-LaunchProcId $appid $launchConsolePos')
$iProc = $src.IndexOf('$gp=@(Get-GameProc $appid)')
Check ('STEP7 asks console_log first: run=' + $iRun + ' log=' + $iLog + ' proclist=' + $iProc) ($iRun -ge 0 -and $iLog -gt $iRun -and $iProc -gt $iLog)

# ---- 3) runtime: the snapshot itself must be fast and bounded ----
$sw = [Diagnostics.Stopwatch]::StartNew()
[void](Update-ProcSnap $true)
$sw.Stop()
$snapMs = [Math]::Round($sw.Elapsed.TotalMilliseconds)
Check ('one WMI snapshot of the whole system is bounded: ' + $snapMs + ' ms (< 8000)') ($snapMs -lt 8000)
Check ('snapshot has real processes: ' + $script:ProcSnap.Count) ($script:ProcSnap.Count -ge 20)
Check ('snapshot counters filled: reads=' + $script:ProcSnapReads + ' last=' + $script:ProcSnapMs + ' ms') ($script:ProcSnapReads -ge 1)
$withPath = @($script:ProcSnap.Values | Where-Object { $_.path }).Count
'info: ' + $withPath + ' of ' + $script:ProcSnap.Count + ' processes have a readable path from this IL'

$sw.Restart(); [void](Get-SteamPids); [void](Get-SteamClientPids); [void](Get-GameProc 4185120); $sw.Stop()
$cheapMs = [Math]::Round($sw.Elapsed.TotalMilliseconds)
Check ('three snapshot questions inside the TTL cost almost nothing: ' + $cheapMs + ' ms (< 300)') ($cheapMs -lt 300)

$steamPids = @(Get-SteamPids)
$clientPids = @(Get-SteamClientPids)
if ($steamPids.Count -eq 0) { 'info: Steam is not running right now - pid assertions skipped' }
else {
  Check ('Get-SteamPids found the Steam tree: ' + $steamPids.Count + ' pids') ($steamPids.Count -gt 0)
  $all = $true; $common = Join-Path $steamApps 'common'
  foreach ($id in $steamPids) { $p = [string]$script:ProcSnap[$id].path; if (-not $p.StartsWith($steamRoot)) { $all = $false } }
  Check 'every pid Get-SteamPids returned really lives under steam_root' $all
  $noGame = $true
  foreach ($id in $clientPids) { $p = [string]$script:ProcSnap[$id].path; if ($p.StartsWith($common)) { $noGame = $false } }
  Check ('Get-SteamClientPids (' + $clientPids.Count + ' pids) excludes installed games') ($clientPids.Count -gt 0 -and $noGame)
}

# fresh-pid safety net: a pid missing from the snapshot must not be reported as Steam, and must not
# trigger an unbounded WMI storm either (min_force_ms throttles the forced re-snapshot)
$sw.Restart(); $bogus = Test-PidFromSteamRoot 2000999; $sw.Stop()
Check ('unknown pid answered without hanging: ' + [Math]::Round($sw.Elapsed.TotalMilliseconds) + ' ms') ($sw.Elapsed.TotalMilliseconds -lt 8000)
Check 'unknown pid is NOT from the Steam root' (-not $bogus)
Check 'this powershell pid is correctly NOT a Steam process' (-not (Test-PidFromSteamRoot ([int]$PID)))
if ($clientPids.Count -gt 0) { Check 'a real Steam pid IS recognised as legal' (Test-PidFromSteamRoot ([int]$clientPids[0])) }

# ---- 4) runtime: console_log really confirms the launch ----
if (-not (Test-Path $consoleLog)) { 'info: no console_log.txt - launch-confirmation assertions skipped' }
else {
  $len = (Get-Item $consoleLog).Length
  $sw.Restart(); $foundPid = Get-LaunchProcId 4185120 0; $sw.Stop()
  $readMs = [Math]::Round($sw.Elapsed.TotalMilliseconds)
  Check ('reading console_log is cheap: ' + $readMs + ' ms (< 500)') ($readMs -lt 500)
  if ($foundPid -eq 0) { 'info: console_log no longer holds the 12:03 launch line (Steam rotated it) - value check skipped' }
  else { Check ('console_log confirms the launch by pid: appid 4185120 -> ProcID ' + $foundPid) ($foundPid -gt 0) }
  Check 'nothing after the pre-launch offset is confirmed (no stale yes)' ((Get-LaunchProcId 4185120 $len) -eq 0)
  Check 'an appid that never launched is not confirmed' ((Get-LaunchProcId 999999999 0) -eq 0)
}

# ---- 5) runtime: the game process is found through the snapshot ----
if (-not (Test-Path (AcfPath 4185120))) { 'info: appid 4185120 is not installed now - Get-GameProc value check skipped' }
else {
  $dir = Get-GameInstallDir 4185120
  Check ('installdir from the UTF-8 manifest resolves: ' + $dir) ($dir -and (Test-Path -LiteralPath $dir))
  $gp = @(Get-GameProc 4185120)
  'info: Get-GameProc 4185120 -> [' + (($gp | ForEach-Object { [string]$_.Id }) -join ',') + '] (a running game must appear here)'
  $shape = ($gp.Count -eq 0) -or ($gp[0].PSObject.Properties.Name -contains 'Id')
  Check 'Get-GameProc returns objects with an Id property' $shape
}

Write-Output ('--- ' + $ok + ' PASS, ' + $bad + ' FAIL ---')
if ($bad -gt 0) { exit 1 } else { 'PROCESS SNAPSHOT OK' }
