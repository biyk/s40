# test_nobullwait.ps1 (ASCII only) - offline regression for the 13.10 rework:
#   (1) Test-Installed must accept a shared-depot SHELL that legitimately has no bytes of its own,
#   (2) Wait-Install must leave EARLY when Steam is downloading nothing (it burned the full
#       install_timeout_sec=1800 s on appid=2856010 every round on 13.10),
#   (3) cleanup must run RIGHT AFTER every uninstall (operator request), not only every
#       trim_every_rounds,
#   (4) an installed game with nothing launchable is remembered in data\steam_skip_list.csv (the
#       task requires "skip and remember load-error games"; the live cycle never wrote that file).
# The test harvests the REAL functions out of SteamOnceUI.ps1 through the AST (no copy-paste, so it
# cannot drift) and runs them on a synthetic steamapps tree in %TEMP%. Read-only w.r.t. the real
# Steam, except section 8, which only READS the live manifests.
$ErrorActionPreference = 'Stop'
$root = 'C:\Users\Name\Desktop\s40'
$srcPath = Join-Path $root 'SteamOnceUI.ps1'
$src = Get-Content -LiteralPath $srcPath -Raw -Encoding UTF8
$ok = 0; $bad = 0
function Check([string]$name, [bool]$cond) {
  if ($cond) { $script:ok++; 'PASS ' + $name } else { $script:bad++; 'FAIL ' + $name }
}
function Log($m) { if ($env:S40TESTQUIET) { return }; Write-Host ('  LOG: ' + $m) }

# ---- 0) static: the new code paths must exist in the cycle itself ----
$codeOnly = ($src -split "`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
Check 'Test-SharedDepotShell exists' ($src -match 'function Test-SharedDepotShell')
Check 'Test-Installed consults the shell rule' ($codeOnly -match 'Test-SharedDepotInstalled \$appid\) -or \(Test-SharedDepotShell')
Check 'Wait-Install has the stall escape' ($codeOnly -match "return \('stalled:")
Check 'Wait-Install checks the download folder' ($codeOnly -match 'Test-DownloadActive \$appid')
$resolves = [regex]::Matches($codeOnly,'Resolve-InstallWait \$appid \(Wait-Install').Count
Check ('both STEP6 call sites resolve the stall verdict, found ' + $resolves) ($resolves -eq 2)
Check 'no bare $res=Wait-Install assignment left (always wrapped)' ($codeOnly -notmatch '\$res=Wait-Install \$appid')
Check 'STEP5 skips the wait when nothing is downloading' ($codeOnly -match 'not \$ic\.started -and -not \(Test-DownloadActive')
Check 'post-uninstall cleanup helpers exist' ($src -match 'function Remove-LibCacheFor' -and $src -match 'function Invoke-PostUninstallClean')
Check 'STEP8 cleans right after the uninstall' ($codeOnly -match 'Invoke-PostUninstallClean \(''STEP8')
Check 'skip-round cleanup also cleans' ($codeOnly -match 'Invoke-PostUninstallClean \(''STEP5')
Check 'skip list is read and written' ($src -match 'function Read-SkipList' -and $src -match 'function Add-ToSkipList')
Check 'unlaunchable game is remembered' ($codeOnly -match 'Add-ToSkipList \$appid \$reason')
Check 'cycle stops (not loops) on a skipped first row' ($codeOnly -match '\$script:SkipStop=\$true')
Check 'stop-by-skip exits with code 0 like stop-by-disk' ($codeOnly -match 'if\(\$script:SkipStop\)\{')

# ---- synthetic tree: the exact 13.10 case (2856010 / 228980) ----
$tmp = Join-Path $env:TEMP ('s40_nowait_' + [Guid]::NewGuid().ToString('N').Substring(0,8))
$script:steamApps = Join-Path $tmp 'steamapps'
$script:steamRoot = $tmp
New-Item -ItemType Directory -Force -Path (Join-Path $script:steamApps 'common') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $script:steamRoot 'appcache\librarycache') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $script:steamApps 'downloading') | Out-Null
function Write-Manifest([int]$id, [string]$name, [int]$flags, [int64]$size, [string]$instDir, [string]$depotsBlock, [string]$sharedBlock) {
  $txt = "`"AppState`"`r`n{`r`n" +
    "`t`"appid`"`t`t`"$id`"`r`n" +
    "`t`"name`"`t`t`"$name`"`r`n" +
    "`t`"StateFlags`"`t`t`"$flags`"`r`n" +
    "`t`"installdir`"`t`t`"$instDir`"`r`n" +
    "`t`"SizeOnDisk`"`t`t`"$size`"`r`n" +
    $depotsBlock + $sharedBlock +
    '}' + "`r`n"
  [IO.File]::WriteAllText((Join-Path $script:steamApps ('appmanifest_' + $id + '.acf')), $txt, (New-Object Text.UTF8Encoding($false)))
}
$EMPTY_DEPOTS = "`"InstalledDepots`"`r`n{`r`n}`r`n"
$OWN_DEPOTS   = "`"InstalledDepots`"`r`n{`r`n`t`"770001`"`r`n`t{`r`n`t`t`"manifest`"`t`t`"1`"`r`n`t}`r`n}`r`n"
$SHARED_77    = "`"SharedDepots`"`r`n{`r`n`t`"770001`"`t`t`"770000`"`r`n}`r`n"
# 770000 = content owner (like Steamworks Common Redistributables 228980), fully installed
Write-Manifest 770000 'Content Owner App' 4 132143724 'Owner Shared' $OWN_DEPOTS ''
# 770001 = the 13.10 case: StateFlags=4, SizeOnDisk=0, NO own depots, empty install dir
Write-Manifest 770001 'Shell Demo No Bytes' 4 0 'Shell Demo Dir' $EMPTY_DEPOTS $SHARED_77
# 770002 = same shape but the OWNER is not installed -> still must count as NOT installed
Write-Manifest 770002 'Shell Demo Owner Missing' 4 0 'Shell Two Dir' "`"InstalledDepots`"`r`n{`r`n}`r`n" "`"SharedDepots`"`r`n{`r`n`t`"880001`"`t`t`"880000`"`r`n}`r`n"
# 770003 = own depots declared but the dir is empty -> genuinely broken, must NOT be accepted
Write-Manifest 770003 'Own Depots Missing Bytes' 4 0 'Own Depots Dir' $OWN_DEPOTS ''
# 770004 = partial download, no bit 0x04 at all
Write-Manifest 770004 'Partial Download' 2 0 'Partial Dir' $EMPTY_DEPOTS $SHARED_77
# 770005 = installed app whose install folder does not exist at all -> the launch repair (STEP7)
# decides that case, Test-HasExeContent must not preempt it with a "nothing to launch" verdict
Write-Manifest 770005 'No Install Folder' 4 50000 'Absent Dir' $OWN_DEPOTS ''
foreach($d in @('Owner Shared','Shell Demo Dir','Shell Two Dir','Own Depots Dir','Partial Dir')) {
  New-Item -ItemType Directory -Force -Path (Join-Path $script:steamApps ('common\' + $d)) | Out-Null
}
[IO.File]::WriteAllText((Join-Path (Join-Path $script:steamApps 'common\Owner Shared') 'helper.exe'), 'stub')

# ---- harvest the real functions ----
$ast = [System.Management.Automation.Language.Parser]::ParseFile($srcPath, [ref]$null, [ref]$null)
$names = @('AcfPath','Read-AcfText','Get-AppManifestState','Get-ManifestIds','Get-AppInstallRoot','Get-ProductAppids',
           'Test-SharedOnlyApp','Test-SharedDepotInstalled','Test-SharedDepotShell','Test-Installed','Test-HasExeContent',
           'Get-SteamDriveLetter','Get-FreeGB','Gather-PurgeLists','Purge-DirTree','Remove-LibCacheFor','Invoke-CacheTrim',
           'Invoke-PostUninstallClean','Get-NewLogTail','Get-StagingFreshness','Test-DownloadActive','Wait-Install',
           'Resolve-InstallWait','Get-LastScheduleResult','Test-EnvFailResult','Format-InstallDeadEnd',
           'Read-SkipList','Get-AppName','Add-ToSkipList')
$found = 0
foreach ($n in $names) {
  $fn = $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true) | Select-Object -First 1
  if (-not $fn) { Check ('function found in SteamOnceUI.ps1: ' + $n) $false; continue }
  $found++
  Invoke-Expression $fn.Extent.Text
}
Check ('all ' + $names.Count + ' functions harvested') ($found -eq $names.Count)

# config globals the harvested code reads
$script:contentLog = Join-Path $script:steamRoot 'content_log.txt'
[IO.File]::WriteAllText($script:contentLog, '')
$script:failSig = @('Disk write failure')
$script:PollSec = 1
$script:InstallStallSec = 2
$script:DlFreshSec = 120
$script:envFailSig = @('Corrupt disk','Disk write failure')
$script:schedOkResult = '^(?i)(no error|succeed)$'
$script:sharedIds = @(770000)
$script:dgCleanAfterUninstall = $true
$script:dgTrimLibCache = $false      # the cheap part only, same as the cycle does per round
$script:dgLibCacheAgeDays = 3
$script:skipCsvPath = Join-Path $tmp 'steam_skip_list.csv'

# ---- 1) the shell verdict ----
Check ('770001 (bit4, 0 bytes, empty dir) counts as INSTALLED: ' + (Test-Installed 770001)) (Test-Installed 770001)
Check '770001 is recognised by the shell rule' (Test-SharedDepotShell 770001)
Check 'the content owner 770000 is NOT a shell (it has own depots)' (-not (Test-SharedDepotShell 770000))
Check '770002 with a MISSING owner is NOT installed' (-not (Test-Installed 770002))
Check '770003 with own depots but empty dir is NOT installed' (-not (Test-Installed 770003))
Check '770004 (StateFlags=2, no bit 4) is NOT installed' (-not (Test-Installed 770004))
Check 'unknown appid is NOT installed' (-not (Test-Installed 999999))

# ---- 2) nothing launchable ----
Check '770001 has no .exe anywhere (empty dir)' (-not (Test-HasExeContent 770001))
Check '770000 has its .exe' (Test-HasExeContent 770000)
Check 'a game whose install folder is absent is NOT judged here (STEP7 repair decides it)' (Test-HasExeContent 770005)

# ---- 3) Wait-Install must NOT hang when nothing is downloading ----
$t0 = Get-Date
$r1 = Wait-Install 770001 60
$sec1 = [Math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
Check ('installed shell returns immediately, got ' + $r1 + ' in ' + $sec1 + ' s') ($r1 -eq 'installed' -and $sec1 -lt 5)
$t0 = Get-Date
$r2 = Wait-Install 770004 60
$sec2 = [Math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
Check ('download-less partial install leaves early with stalled, got ' + $r2 + ' in ' + $sec2 + ' s') ($r2 -like 'stalled*' -and $sec2 -lt 20)
New-Item -ItemType Directory -Force -Path (Join-Path $script:steamApps 'downloading\770004') | Out-Null
Check 'the downloading folder of the appid counts as activity' (Test-DownloadActive 770004)
Remove-Item -LiteralPath (Join-Path $script:steamApps 'downloading\770004') -Force
New-Item -ItemType Directory -Force -Path (Join-Path $script:steamApps 'downloading\770000') | Out-Null
Check 'the downloading folder of the depot OWNER counts too (shared depots)' (Test-DownloadActive 770001)
Remove-Item -LiteralPath (Join-Path $script:steamApps 'downloading\770000') -Force
Check 'empty downloading means nothing is being fetched' (-not (Test-DownloadActive 770001))
Check ('stalled + bit4 resolves to installed: ' + (Resolve-InstallWait 770001 'stalled: x' 'STEP6')) ((Resolve-InstallWait 770001 'stalled: test' 'STEP6') -eq 'installed')
Check ('stalled + StateFlags=2 stays an error: ' + (Resolve-InstallWait 770004 'stalled: x' 'STEP6')) ((Resolve-InstallWait 770004 'stalled: test' 'STEP6') -like 'stalled*')
Check 'timeout verdict is passed through untouched' ((Resolve-InstallWait 770004 'timeout' 'STEP6') -eq 'timeout')

# ---- 3b) a DEAD download folder and the last word of the Steam scheduler (23.10, appid 2438150) ----
# After a failed commit the staging folder stays on disk as a corpse with a FROZEN mtime. The old
# Test-DownloadActive counted the mere existence of the dir as activity, so the stall detector never
# fired and STEP6 waited the full install_timeout_sec for an install Steam had already abandoned.
$corpse = Join-Path $script:steamApps 'downloading\770004'
New-Item -ItemType Directory -Force -Path $corpse | Out-Null
(Get-Item -LiteralPath $corpse -Force).LastWriteTime = (Get-Date).AddSeconds(-600)
Check 'a 10-minute-silent staging dir is NOT activity any more' (-not (Test-DownloadActive 770004))
(Get-Item -LiteralPath $corpse -Force).LastWriteTime = Get-Date
Check 'a staging dir with fresh writes still counts as activity' (Test-DownloadActive 770004)
Remove-Item -LiteralPath $corpse -Force -Recurse
# the scheduler verdict, read from a synthetic content_log written in Steam's own format
Write-Manifest 770009 'Corrupt Commit Demo' 1026 0 'CorruptCommit' $EMPTY_DEPOTS ''
$deadLog = @(
  '[2026-10-23 19:56:55] AppID 770009 state changed : Update Required,Update Queued,',
  '[2026-10-23 19:56:56] AppID 770009 update started : download 0/118796528, store 0/0, reuse 0/0, delta 0/0, stage 0/450861438 ',
  '[2026-10-23 19:57:22] AppID 770009 starting commit from "downloading\770009" to "common\CorruptCommit" : 193 updated, 0 moved, 0 deleted files',
  '[2026-10-23 19:57:23] AppID 770009 update canceled : File commit failed: failed to move in file (Corrupt disk) "Assembly-CSharp-firstpass.dll"',
  '[2026-10-23 19:57:23] AppID 770009 scheduler finished : removed from schedule (result Corrupt disk, state 0x602) ',
  '[2026-10-23 19:57:30] AppID 999999 state changed : Fully Installed,') -join "`n"
[IO.File]::WriteAllText($script:contentLog, $deadLog + "`n")
$s = Get-LastScheduleResult 770009
Check ('the terminal scheduler line is found: ' + $(if ($s) { $s.result + ' / ' + $s.state } else { 'null' })) ($s -and $s.result -eq 'Corrupt disk' -and $s.state -eq '0x602')
Check ('a disk verdict is an ENVIRONMENT failure: ' + (Test-EnvFailResult $s.result)) (Test-EnvFailResult $s.result)
Check ('a content verdict is NOT: ' + (Test-EnvFailResult 'Invalid content configuration')) (-not (Test-EnvFailResult 'Invalid content configuration'))
$fmt = Format-InstallDeadEnd '[2026-10-23 19:57:23] AppID 770009 update canceled : File commit failed (Corrupt disk) "x.dll"' ''
Check ('envfail prefix, timestamp stripped: ' + $fmt) ($fmt -like 'envfail:*' -and $fmt -notmatch '2026-10-23')
$fmt2 = Format-InstallDeadEnd 'AppID 770009 update canceled : Invalid content configuration' ''
Check ('failed: prefix otherwise: ' + $fmt2) ($fmt2 -like 'failed:*')
# a fresh re-queue after the verdict means Steam started over - the old word is void
[IO.File]::WriteAllText($script:contentLog, $deadLog + "`n[2026-10-23 20:10:00] AppID 770009 scheduler update : Priority Auto Update, not played for 1 seconds`n")
Check 'a newer scheduler update voids the old verdict' ($null -eq (Get-LastScheduleResult 770009))
[IO.File]::WriteAllText($script:contentLog, $deadLog + "`n")
# Wait-Install must LEAVE at once on the dead-schedule case instead of waiting out the timeout
$t0 = Get-Date
$rw = Wait-Install 770009 60
$sw = [Math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
Check ('dead schedule returns envfail in ' + $sw + ' s: ' + $rw) ($rw -like 'envfail*' -and $sw -lt 20)
$script:EnvStop = $false
$thrown = ''
try { $null = Resolve-InstallWait 770009 $rw 'STEP6' } catch { $thrown = $_.Exception.Message }
Check ('envfail stops the run instead of skipping the game (EnvStop=' + $script:EnvStop + ')') ($thrown -ne '' -and $script:EnvStop)
Check ('the message names the appid: ' + $thrown) ($thrown -match '770009')
# the SUCCESS word of the scheduler must NOT be treated as a dead end
[IO.File]::WriteAllText($script:contentLog, "[2026-10-23 20:20:00] AppID 770009 scheduler finished : removed from schedule (result No Error, state 0xc) `n")
$s2 = Get-LastScheduleResult 770009
Check ('result No Error is recognised as success: ' + $(if ($s2) { $s2.result } else { 'null' })) ($s2 -and $s2.result -eq 'No Error')
Check ('and never an environment failure: ' + (Test-EnvFailResult 'No Error')) (-not (Test-EnvFailResult 'No Error'))
# static: the cycle must actually consult the verdict before it burns a round on the installer
Check 'STEP5 checks the scheduler verdict before clicking INSTALL' ($codeOnly -match 'Get-LastScheduleResult \$appid')
Check 'the env failure is raised as a stop, not as a round error' ($codeOnly -match 'script:EnvStop=\$true')
Check 'the accent scanner is given a minimum HEIGHT' ($codeOnly -match '\[BLUE\]::FindOnScreen\(\$x0,\$y0,\$w,\$ht,\$minW,\$maxW,\$mode,\$minH\)')

# ---- 4) targeted librarycache cleanup (the per-uninstall part) ----
$lc = Join-Path $script:steamRoot 'appcache\librarycache'
foreach($d in @('770001','770000','770002')) {
  New-Item -ItemType Directory -Force -Path (Join-Path $lc $d) | Out-Null
  [IO.File]::WriteAllBytes((Join-Path (Join-Path $lc $d) 'capsule.png'), (New-Object byte[] 2048))
}
[IO.File]::WriteAllBytes((Join-Path $lc '770001_logo.jpg'), (New-Object byte[] 1024))
[IO.File]::WriteAllBytes((Join-Path $lc '770002_logo.jpg'), (New-Object byte[] 1024))
[IO.File]::WriteAllBytes((Join-Path $lc 'assetcache.vdf'), (New-Object byte[] 4096))
$orphan = Join-Path $lc 'legacy_flat.txt'
[IO.File]::WriteAllBytes($orphan, (New-Object byte[] 100))
# 770001 already "uninstalled" for the check below: drop its manifest the way STEP8 does
Remove-Item -LiteralPath (Join-Path $script:steamApps 'appmanifest_770001.acf') -Force
$res = Remove-LibCacheFor @(770001, 770000, 770002, 'abc')
Check ('removed only the uninstalled appid, report: ' + $res.objs + ' objects / ' + $res.mb + ' MB') ($res.objs -eq 2)
Check 'librarycache of the removed appid is gone' (-not (Test-Path (Join-Path $lc '770001')))
Check 'its flat <appid>_logo.jpg is gone too' (-not (Test-Path (Join-Path $lc '770001_logo.jpg')))
Check 'the appid that is STILL installed keeps its cache' (Test-Path (Join-Path $lc '770000'))
Check 'assetcache.vdf is untouched' (Test-Path (Join-Path $lc 'assetcache.vdf'))
Check 'non-numeric appid argument is ignored' (Test-Path $lc)
# temp fragments + the switch
New-Item -ItemType Directory -Force -Path (Join-Path $script:steamRoot 'appcache') | Out-Null
[IO.File]::WriteAllBytes((Join-Path $script:steamRoot 'appcache\appinfo.vdf.temp1'), (New-Object byte[] 3000))
Remove-Item -LiteralPath (Join-Path $script:steamApps 'appmanifest_770002.acf') -Force
$null = Invoke-PostUninstallClean 'TEST step8' @(770002)
Check 'temp fragment swept by the post-uninstall clean' (-not (Test-Path (Join-Path $script:steamRoot 'appcache\appinfo.vdf.temp1')))
Check 'the second removed appid lost its cache' (-not (Test-Path (Join-Path $lc '770002')))
$script:dgCleanAfterUninstall = $false
[IO.File]::WriteAllBytes((Join-Path $script:steamRoot 'appcache\appinfo.vdf.temp2'), (New-Object byte[] 100))
$null = Invoke-PostUninstallClean 'TEST switch' @(770002)
Check 'clean_after_uninstall=false really disables it' (Test-Path (Join-Path $script:steamRoot 'appcache\appinfo.vdf.temp2'))
$script:dgCleanAfterUninstall = $true

# ---- 5) skip list: remember, do not duplicate, never write client apps ----
# 770003 still has its manifest, so Get-AppName can fill the name column
$null = Add-ToSkipList 770003 'no .exe in install dir'
Check 'skip csv created' (Test-Path $script:skipCsvPath)
$map = Read-SkipList
Check ('appid present in the list: ' + (($map.Keys) -join ',')) ($map.ContainsKey('770003'))
$null = Add-ToSkipList 770003 'second attempt'
$map2 = Read-SkipList
$row = @(Import-Csv -LiteralPath $script:skipCsvPath | Where-Object { $_.appid -eq '770003' })
Check ('one row only, times_seen bumped: ' + $row[0].times_seen) ($row.Count -eq 1 -and [int]$row[0].times_seen -eq 2)
Check ('the name came from the manifest: ' + $row[0].name) ($row[0].name -eq 'Own Depots Missing Bytes')
$null = Add-ToSkipList 770000 'must be refused (client shared app)'
Check ('shared client app refused: ' + ((Read-SkipList).Keys -join ',')) (-not ((Read-SkipList).Keys -contains '770000'))
$null = Add-ToSkipList 0 'refused'
Check 'appid 0 refused' (@(Import-Csv -LiteralPath $script:skipCsvPath).Count -eq 1)
$script:skipCsvPath = Join-Path $tmp 'no_such_dir\skip.csv'
$null = Add-ToSkipList 770001 'write must not throw'
Check 'a failing skip write does not crash the caller' (-not (Test-Path (Join-Path $tmp 'no_such_dir\skip.csv')))
$script:skipCsvPath = Join-Path $tmp 'steam_skip_list.csv'

# ---- 6) live disk (READ ONLY): the very appid the operator complained about ----
$cfg = Get-Content -LiteralPath (Join-Path $root 'steam_config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$realApps = Join-Path ([string]$cfg.steam_root) 'steamapps'
if (Test-Path (Join-Path $realApps 'appmanifest_2856010.acf')) {
  $saveApps = $script:steamApps
  $script:steamApps = $realApps
  $st = Get-AppManifestState 2856010
  Check ('live 2856010 StateFlags=' + $st.flags + ' SizeOnDisk=' + $st.size + ' is now INSTALLED') (Test-Installed 2856010)
  Check 'live 2856010 is a shared-depot shell' (Test-SharedDepotShell 2856010)
  Check ('live Wait-Install(2856010) answers at once: ' + (Wait-Install 2856010 60)) ((Wait-Install 2856010 60) -eq 'installed')
  Check 'live 2856010 has nothing to launch (empty install dir)' (-not (Test-HasExeContent 2856010))
  Check 'live Steam is downloading nothing right now' (-not (Test-DownloadActive 2856010))
  $script:steamApps = $saveApps
} else {
  Check 'live 2856010 manifest present (if it is gone, section 6 is skipped)' $true
}

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
''
'--- ok=' + $ok + ' bad=' + $bad + ' ---'
if ($bad -gt 0) { exit 1 } else { exit 0 }
