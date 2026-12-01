# test_install_proof.ps1 (ASCII only) - offline regression for the "did Steam actually take the
# install?" logic added 2026-10-23 after the live failure of 23.10 06:29 (appid=2438150,
# StateFlags=1026): the round measured success ONLY as "a NEW appmanifest appeared", which can never
# happen while resuming a half-finished download, so STEP5 waited 45 s x2, STEP6 waited 1800 s, the
# supervisor killed the child and the same round repeated forever. Meanwhile Steam was quietly
# installing 1507480 ("A Wake Inn Demo") - the game whose page was open - and the cycle never looked
# at the log that said so.
# Section 6 covers the resolution gate wait clock (added the same day after a 5 hour stall where the
# log claimed "proshlo 21 s" on every single heartbeat line).
#
# The functions are harvested out of SteamOnceUI.ps1 through the AST (no copy-paste, so this test can
# never drift from the cycle), exactly like test_install_pick.ps1 does.
$ErrorActionPreference = 'Stop'
$root = 'C:\Users\Name\Desktop\s40'
$srcPath = Join-Path $root 'SteamOnceUI.ps1'
$ok = 0; $bad = 0
$script:logs = ''
function Check([string]$name, [bool]$cond) {
  if ($cond) { $script:ok++; 'PASS ' + $name } else { $script:bad++; 'FAIL ' + $name }
}

# fake pixel/click layer: the harvested code clicks dialog buttons through [NAT]
Add-Type -TypeDefinition @'
public class NAT {
  public static int Clicks = 0;
  public static int LastX = -1; public static int LastY = -1;
  public static System.IntPtr Find(string[] names) { return System.IntPtr.Zero; }
  public static void Click(int x, int y) { Clicks++; LastX = x; LastY = y; }
}
'@

# ---- harvest the real functions ----
$ast = [System.Management.Automation.Language.Parser]::ParseFile($srcPath, [ref]$null, [ref]$null)
$names = @('Get-LogTailSince','Get-QueuedAppids','Wait-InstallStart','Pick-StartedAppid')
$found = 0
foreach ($n in $names) {
  $fn = $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true) | Select-Object -First 1
  if (-not $fn) { Check ('function found in SteamOnceUI.ps1: ' + $n) $false; continue }
  $found++
  Invoke-Expression $fn.Extent.Text
}
Check ('all ' + $names.Count + ' functions harvested') ($found -eq $names.Count)

# ---- environment the harvested functions expect ----
$tmp = Join-Path $env:TEMP ('s40_clog_' + [Guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$logPath = Join-Path $tmp 'content_log.txt'
$script:contentLog = $logPath
$script:sharedIds = @(228980)
$script:DlgMaxSameClicks = 2
$installed = @{}
function Test-Installed([int]$id) { return [bool]$installed[[string]$id] }
function Log($m) { $script:logs += ('' + $m + "`n") }
$script:ManifestIds = @()
function Get-ManifestIds { return @($script:ManifestIds) }
$script:FakeBtn = $null
function Find-DialogBlueButton { return $script:FakeBtn }
function Ensure-OnTop($h, $t) { return $true }
function Test-ScreenCalibrated { return @{ ok = $true; detail = 'test screen' } }
function Wait-ScreenCalibrated([string]$where) { return $true }
function Write-Log([string[]]$lines) {
  [IO.File]::WriteAllText($logPath, (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
}
# real lines copied from the live logs (_diag_steamlogs.txt), so the signatures stay honest
$Q1507480 = '[2026-10-23 06:52:09] AppID 1507480 state changed : Update Required,Update Queued,'
$Q1507480b = '[2026-10-23 06:52:15] AppID 1507480 App update changed : Running Update,Reconfiguring,'
$RESUME = '[2026-10-22 17:30:28] AppID 2438150 state changed : Update Required,Update Queued,Update Running,Update Started,'
$BARE = '[2026-10-22 17:30:20] AppID 2438150 state changed : Update Required,'
$SHARED = '[2026-10-23 06:52:09] AppID 228980 update started : download 0/100, store 0/0'
$QLINE_DONE = '[2026-10-23 06:52:09] AppID 3943630 state changed : Update Required,Update Queued,'
$NOISE = '[2026-10-23 06:51:00] Got HTTP 200 response for tag 4516298687851357573'
# this appid is fully installed on the fake disk: its queue line is a client auto-update, not us
$installed['3943630'] = $true

# ---- 1) Get-QueuedAppids: what counts as "Steam took the install" ----
Write-Log @($NOISE, $Q1507480)
$len0 = (Get-Item $logPath).Length
$ids = @(Get-QueuedAppids 0)
Check ('queue line "Update Queued" is detected, got [' + ($ids -join ',') + ']') ($ids.Count -eq 1 -and $ids[0] -eq 1507480)

Write-Log @($BARE)
$ids = @(Get-QueuedAppids 0)
Check ('a bare "Update Required," (the leftover on disk) is NOT taken for a start, got [' + ($ids -join ',') + ']') ($ids.Count -eq 0)

Write-Log @($RESUME)
$ids = @(Get-QueuedAppids 0)
Check ('resume line (Queued+Running+Started) is detected, got [' + ($ids -join ',') + ']') ($ids.Count -eq 1 -and $ids[0] -eq 2438150)

Write-Log @($SHARED, $QLINE_DONE, $Q1507480b)
$ids = @(Get-QueuedAppids 0)
Check ('shared depot 228980 is never our game, got [' + ($ids -join ',') + ']') (-not ($ids -contains 228980))
Check ('an already installed appid (client auto-update) is rejected, got [' + ($ids -join ',') + ']') (-not ($ids -contains 3943630))
Check ('"App update changed : Running" counts too, got [' + ($ids -join ',') + ']') ($ids -contains 1507480)

Write-Log @($Q1507480, $RESUME)
$ids = @(Get-QueuedAppids 0 @(2438150))
Check ('expect list filters to the product of the open page, got [' + ($ids -join ',') + ']') ($ids.Count -eq 1 -and $ids[0] -eq 2438150)

# ---- 2) offsets and rotation ----
Write-Log @($BARE, $Q1507480)
$len1 = (Get-Item $logPath).Length
$ids = @(Get-QueuedAppids $len1)
Check 'nothing after the mark means nothing queued' ($ids.Count -eq 0)
Add-Content -LiteralPath $logPath ($RESUME + "`n") -Encoding UTF8
$ids = @(Get-QueuedAppids $len1)
Check ('tail from the mark sees only the new line, got [' + ($ids -join ',') + ']') ($ids.Count -eq 1 -and $ids[0] -eq 2438150)
Write-Log @($Q1507480)
$ids = @(Get-QueuedAppids $len1)
Check ('a ROTATED (shorter) log yields NO data instead of replaying history, got [' + ($ids -join ',') + ']') ($ids.Count -eq 0 -and ([string](Get-LogTailSince $len1)).Length -eq 0)

# ---- 3) Wait-InstallStart: three honest success signals ----
Write-Log @($BARE)
$pos = (Get-Item $logPath).Length
$script:ManifestIds = @(2438150)
$r = Wait-InstallStart @() $pos @(2438150) 6 'test: new manifest'
Check ('a brand new manifest is a start (new=[' + ($r.new -join ',') + '])') ($r.started -and ($r.new -contains 2438150))

$script:ManifestIds = @(2438150)
Add-Content -LiteralPath $logPath ($RESUME + "`n") -Encoding UTF8
$r = Wait-InstallStart @(2438150) $pos @(2438150) 6 'test: resume'
Check ('resume without a new manifest is proven by the log (fromLog=[' + ($r.fromLog -join ',') + '])') ($r.started -and ($r.fromLog -contains 2438150))

Write-Log @($BARE, $NOISE)
$pos = (Get-Item $logPath).Length
$script:ManifestIds = @(2438150)
$t0 = Get-Date
$r = Wait-InstallStart @(2438150) $pos @(2438150) 4 'test: nothing happens'
$spent = [Math]::Round(((Get-Date) - $t0).TotalSeconds)
Check ('no proof, no start (started=' + $r.started + ', spent ' + $spent + ' s of 4)') ((-not $r.started) -and $spent -le 8)

# ---- 4) the dialog click budget (23.10 06:29:13 + 06:29:15 hit @748,668 twice, zero effect) ----
Write-Log @($BARE)
$pos = (Get-Item $logPath).Length
$script:ManifestIds = @()
$script:FakeBtn = @{ x = 748; y = 668; w = 196; h = 32 }
[void](Wait-InstallStart @() $pos @() 6 'test: fake button')
Check ('the same dialog coordinate is clicked at most dialog_max_clicks_same times (clicks=' + [NAT]::Clicks + ')') ([NAT]::Clicks -le $script:DlgMaxSameClicks)
Check ('and it is still the button the scanner reported (@' + [NAT]::LastX + ',' + [NAT]::LastY + ')') ([NAT]::LastX -eq 748 -and [NAT]::LastY -eq 668)
$script:FakeBtn = $null

# ---- 5) Pick-StartedAppid: the round must follow what Steam really queues ----
$script:sharedIds = @(228980)
$p = Pick-StartedAppid @{ fromLog = @(1507480); new = @() } 2438150
Check ('Steam queued another appid than the disk leftover: follow Steam, got ' + $p) ($p -eq 1507480)
$p = Pick-StartedAppid @{ fromLog = @(1507480, 2438150); new = @() } 2438150
Check ('when our appid is queued too, keep it, got ' + $p) ($p -eq 2438150)
$p = Pick-StartedAppid @{ fromLog = @(); new = @(990007) } 2438150
Check ('no log line but a new manifest: adopt the manifest, got ' + $p) ($p -eq 990007)
$p = Pick-StartedAppid @{ fromLog = @(228980); new = @() } 2438150
Check ('a shared depot never becomes the round game, got ' + $p) ($p -eq 0)
$p = Pick-StartedAppid @{ fromLog = @(); new = @() } 0
Check ('nothing named at all yields 0 (second way then refuses to run), got ' + $p) ($p -eq 0)

# ---- 6) the screen-gate wait clock (23.10: the live cycle stood from 12:33 to 17:53 printing
# "proshlo 21 s" on EVERY heartbeat, because the heartbeat reset the START timestamp; from the log
# alone it was impossible to tell "waiting" from "hung", and the operator had to ask) ----
# Every gate line carries an ASCII tag ([SCRGATE ALERT|WAIT|STALE|OK]) followed by "<N> s:", so a
# tool can grep the wait by an ASCII pattern and this test needs no Cyrillic literals at all.
foreach ($n in @('Test-ScreenCalibrated', 'Reset-ScreenWaitState', 'Wait-ScreenCalibrated')) {
  $fn = $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true) | Select-Object -First 1
  Check ('screen gate function harvested: ' + $n) ($null -ne $fn)
  if ($fn) { Invoke-Expression $fn.Extent.Text }
}
# Fake screen AND fake clock: Get-Date is shadowed by a function (PowerShell resolves functions
# before cmdlets), so the harvested loop runs instantly while the wall time it sees jumps 30 s per
# poll. Wrong height for 24 polls, then the operator "changes" the resolution back: that gives ~24
# heartbeats and crosses both heartbeat_sec (1) and escalate_sec (600) for real.
$script:ScrCalls = 0
$script:FakeNow = (Get-Date '2026-10-23 12:33:01')
function Get-Date { return $script:FakeNow }
function Get-ScreenPixels {
  $script:ScrCalls++
  $script:FakeNow = $script:FakeNow.AddSeconds(30)
  if ($script:ScrCalls -ge 25) { return @{ w = 1918; h = 946 } }
  return @{ w = 1918; h = 938 }
}
$scrWantW = 1918; $scrWantH = 946
$ScrPollSec = 0; $ScrBeatSec = 1; $ScrEscalateSec = 2
$stopFile = Join-Path $env:TEMP ('s40_no_stop_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
Reset-ScreenWaitState
$logsBefore = $script:logs
$done = Wait-ScreenCalibrated 'test: wait clock'
$new = @((($script:logs.Substring($logsBefore.Length)) -split "`n") | Where-Object { $_ -ne '' })
$alerts = @($new | Where-Object { $_ -match '\[SCRGATE ALERT\]' })
$beats = @($new | Where-Object { $_ -match '\[SCRGATE WAIT\]' })
$stale = @($new | Where-Object { $_ -match '\[SCRGATE STALE\]' })
$okLine = @($new | Where-Object { $_ -match '\[SCRGATE OK\]' })
$nums = @($beats | ForEach-Object {
    $m = [regex]::Match($_, '\[SCRGATE WAIT\] (\d+) s')
    if ($m.Success) { [int]$m.Groups[1].Value } else { -1 }
  })
Check ('the wait ended as soon as the screen became right (polls=' + $script:ScrCalls + ')') ($done -and $script:ScrCalls -ge 25)
Check ('exactly one ALERT line per episode, not one per click site (got ' + $alerts.Count + ')') ($alerts.Count -eq 1)
Check ('at least 2 heartbeats were logged (got ' + $beats.Count + ')') ($beats.Count -ge 2)
Check ('the heartbeat counter GROWS instead of being reset every beat: [' + ($nums -join ',') + ']') (($nums.Count -ge 2) -and ($nums[-1] -gt $nums[0]) -and (-not ($nums -contains -1)))
$sorted = @($nums | Sort-Object)
Check ('the numbers never go backwards: [' + ($nums -join ',') + ']') ((Compare-Object $nums $sorted -SyncWindow 0).Count -eq 0)
Check ('the stale-reference hint fires exactly once, not on every beat (got ' + $stale.Count + ')') ($stale.Count -eq 1)
Check ('the hint appears only after escalate_sec of waiting, not at the first beat') (([regex]::Match($stale[0], '\[SCRGATE STALE\] (\d+) s').Groups[1].Value -as [int]) -ge 2)
Check ('the hint names the file to edit AND says the live cycle cannot pick it up (needs a restart)') (($stale[0] -match 'steam_config\.json') -and ($stale[0] -match 'screen_size'))
Check ('recovery logs the TOTAL waited time in one [SCRGATE OK] line (got ' + $okLine.Count + ')') ($okLine.Count -eq 1)
$total = [regex]::Match($okLine[0], '\[SCRGATE OK\] (\d+) s').Groups[1].Value -as [int]
Check ('the [SCRGATE OK] line reports the whole episode, not one beat: ' + $total + ' s') ($total -ge ($nums[-1]) -and $total -ge 600)
$logsBefore = $script:logs
[void](Wait-ScreenCalibrated 'test: silent when calibrated')
Check ('a matching screen logs NOTHING at all') (($script:logs.Substring($logsBefore.Length)).Trim().Length -eq 0)

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ('--- ' + $ok + ' PASS, ' + $bad + ' FAIL ---')
if ($bad -gt 0) { exit 1 } else { 'INSTALL START PROOF OK' }
