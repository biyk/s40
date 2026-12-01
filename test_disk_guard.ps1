# test_disk_guard.ps1 -- offline harness for the DISK GUARD block (AGENTS.md item 18).
#
# It pulls the real functions out of SteamOnceUI.ps1 by AST (no copy-paste drift, same idea as
# test_repair.ps1) and runs them against a SYNTHETIC Steam tree in $env:TEMP, because these
# functions delete gigabytes: the only honest way to test them is to let them delete a fake tree
# and then verify what survived. Nothing here touches the real Steam folder.
#
# What must NEVER be deleted (a single regression here is a data-loss bug in the cycle):
#   steamapps\downloading\*, appmanifest_*.acf, appcache\stats\*, appcache\librarycache\assetcache.vdf,
#   appinfo.vdf / packageinfo.vdf themselves, librarycache dirs of LIVE appids or younger than the
#   age limit, common dirs named by a live manifest's installdir, dirs with a process running inside,
#   and - the classic - the TARGET of a junction found inside a purged tree (reparse points must be
#   unlinked, never walked into; Materialize-LaunchDir puts exactly those junctions in launch dirs).
#
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File test_disk_guard.ps1
# The assertions on Cyrillic log text use markers BUILT FROM CODE POINTS (the file is saved as
# UTF-8 with BOM by add_bom.ps1, but code points keep the expectations readable in any console
# encoding - AGENTS.md item 1).
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$src='C:\Users\Name\Desktop\s40\SteamOnceUI.ps1'
$root=Join-Path $env:TEMP ('s40_disk_guard_'+(Get-Date -Format 'HHmmss'))
$ac=Join-Path $root 'appcache'; $lc=Join-Path $ac 'librarycache'
$sa=Join-Path $root 'steamapps'; $common=Join-Path $sa 'common'
$outside=Join-Path $root 'outside_target'
$script:logs=@(); $script:bad=@()
function Log($m){ $script:logs += [string]$m }
function Chk($name,$ok){ if($ok){ ('  PASS  '+$name) } else { ('  FAIL  '+$name); $script:bad += $name } }
function New-File($p,$len){
  $d=Split-Path $p -Parent; if(-not(Test-Path -LiteralPath $d)){ New-Item -ItemType Directory -Force -Path $d | Out-Null }
  $b=New-Object byte[] $len; (New-Object Random).NextBytes($b); [IO.File]::WriteAllBytes($p,$b); return (Get-Item -LiteralPath $p)
}

# ---------- 1) build the fake tree ----------
New-Item -ItemType Directory -Force -Path $lc,$sa,$common,$outside | Out-Null
$old=(Get-Date).AddDays(-10); $fresh=Get-Date
# metadata cache: live db + its fragments
$appinfo=New-File (Join-Path $ac 'appinfo.vdf') 500
$frag=New-File (Join-Path $ac 'appinfo.vdf.temp123') 400
$rf=New-File (Join-Path $ac 'librarycache~RF1a.TMP') 300
$pkg=New-File (Join-Path $ac 'packageinfo.vdf') 200
# sacred: appcache\stats and assetcache.vdf (build_queue.ps1 reads them)
$statsF=New-File (Join-Path $ac 'stats\stats.bin') 250
$asset=New-File (Join-Path $lc 'assetcache.vdf') 260
# librarycache per-appid dirs: old orphan / fresh / live-appid / non-numeric
$libOld=New-File (Join-Path $lc '111\111_logo.jpg') 1200
$libFresh=New-File (Join-Path $lc '222\222_logo.jpg') 1100
$libLive=New-File (Join-Path $lc '333\333_logo.jpg') 1000
$libOther=New-File (Join-Path $lc 'notes.txt') 900
$flatOld=New-File (Join-Path $lc '444_logo.jpg') 800
$flatFresh=New-File (Join-Path $lc '555_logo.jpg') 700
foreach($n in @('111','222','333')){ (Get-Item -LiteralPath (Join-Path $lc $n)).LastWriteTime=$old }
(Get-Item -LiteralPath (Join-Path $lc '222')).LastWriteTime=$fresh
(Get-Item -LiteralPath (Join-Path $lc '333')).LastWriteTime=$old
(Get-Item -LiteralPath $flatOld).LastWriteTime=$old; (Get-Item -LiteralPath $flatFresh).LastWriteTime=$fresh
# one live install: manifest + its common folder + a download in flight
$acf=Join-Path $sa 'appmanifest_333.acf'
[IO.File]::WriteAllText($acf,('"appmanifest_333'+"`n{`n`t`"appid`"`t`t`"333`"`n`t`"installdir`"`t`"GameLive`"`n`t`"StateFlags`"`t`t`"4`"`n}`n"),(New-Object Text.UTF8Encoding($false)))
$liveGame=New-File (Join-Path $common 'GameLive\game.exe') 1500
$chunk=New-File (Join-Path $sa 'downloading\666\chunk_0.bin') 1600
$rfSa=New-File (Join-Path $sa 'appmanifest_666.acf~RF9.TMP') 100
# orphan #1: plain leftover folder that contains a JUNCTION to a folder outside (hard-link style
# repair leftovers) - the junction must be unlinked, its target must stay intact
$orphan=Join-Path $common 'OrphanGame'
$orphanF=New-File (Join-Path $orphan 'old.exe') 1300
New-Item -ItemType Directory -Force -Path (Join-Path $outside 'RealData') | Out-Null
$outF=New-File (Join-Path $outside 'RealData\keep.dat') 1400
[void](New-Item -ItemType Junction -Path (Join-Path $orphan 'DataLink') -Target (Join-Path $outside 'RealData') -ErrorAction SilentlyContinue)
$hasJunction=Test-Path -LiteralPath (Join-Path $orphan 'DataLink')
# orphan #2: has a "running process" under it -> must NOT be deleted
$orphan2=Join-Path $common 'BusyGame'
$orphan2F=New-File (Join-Path $orphan2 'still_running.exe') 1200

# ---------- 2) harvest the real disk functions ----------
$ast=[System.Management.Automation.Language.Parser]::ParseFile($src,[ref]$null,[ref]$null)
$names=@('AcfPath','Get-ManifestIds','Read-AcfText','Get-AppInstallRoot','Get-SteamDriveLetter','Get-FreeGB',
         'Gather-PurgeLists','Purge-DirTree','Get-LiveInstallInfo','Test-DirHasRunningProc',
         'Remove-OrphanInstallDirs','Invoke-CacheTrim','Test-DiskRoom','Report-DiskState',
         'Get-VolumeHealth','Test-VolumeHealthy','Get-NtfsDamageEvidence')
foreach($n in $names){
  $fn=$ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n },$true) | Select-Object -First 1
  if(-not $fn){ throw ('function not found in '+$src+': '+$n) }
  Invoke-Expression $fn.Extent.Text
}
('extracted: '+($names -join ', '))
# stub of the WMI process snapshot: Test-DirHasRunningProc asks Update-ProcSnap + $script:ProcSnap,
# so a fake snapshot lets us prove the "process inside the folder" guard without a real process.
function Update-ProcSnap([bool]$force){ return $true }
$script:ProcSnap=@{ 4242 = @{ path=(Join-Path $orphan2 'still_running.exe').ToLowerInvariant() } }
# config knobs exactly as the cycle reads them from steam_config.json -> ui.disk_guard
$steamRoot=$root; $steamApps=$sa
$dgEnabled=$true; $dgMinFreeGB=8; $dgTrimEvery=10; $dgTrimLibCache=$true; $dgLibCacheAgeDays=3; $dgPurgeOrphans=$true
$dgVolumeHealth=$true; $dgNtfsHours=24; $script:EnvStopNote=''
# the marker the rounds loop matches on ('MALO MESTA' built from code points, AGENTS.md item 1)
$MK=-join @(0x041C,0x0410,0x041B,0x041E,0x0020,0x041C,0x0415,0x0421,0x0422,0x0410 | ForEach-Object { [char]$_ })

# ---------- 3) scheduled trim first: the age gate is its whole point ----------
('--- Invoke-CacheTrim (scheduled, age from config = '+$dgLibCacheAgeDays+' d, NO -Force) ---')
$r0=Invoke-CacheTrim 'sched'
('   returned: mb='+$r0.mb+' tmp='+$r0.tmp+' lib='+$r0.lib)
Chk 'scheduled: old appid dir 111 gone'                 (-not(Test-Path -LiteralPath (Join-Path $lc '111')))
Chk 'scheduled: old flat 444_logo.jpg gone'             (-not(Test-Path -LiteralPath $flatOld.FullName))
Chk 'scheduled: FRESH appid dir 222 survives'           (Test-Path -LiteralPath (Join-Path $lc '222\222_logo.jpg'))
Chk 'scheduled: FRESH flat 555_logo.jpg survives'       (Test-Path -LiteralPath $flatFresh.FullName)
Chk 'scheduled: live appid 333 survives (even if old)'  (Test-Path -LiteralPath (Join-Path $lc '333\333_logo.jpg'))
Chk 'scheduled: temp fragments gone'        (-not(Test-Path -LiteralPath $frag.FullName) -and -not(Test-Path -LiteralPath $rf.FullName) -and -not(Test-Path -LiteralPath $rfSa.FullName))
Chk 'scheduled: assetcache.vdf survives'                (Test-Path -LiteralPath $asset.FullName)

# ---------- 3b) emergency trim: -Force drops the AGE limit, but the config ban must win ----------
('--- Invoke-CacheTrim (emergency: age 0, -Force) ---')
$r=Invoke-CacheTrim 'emerg' 0 -Force
('   returned: mb='+$r.mb+' tmp='+$r.tmp+' lib='+$r.lib)
Chk 'emergency: fresh dir 222 now gone'        (-not(Test-Path -LiteralPath (Join-Path $lc '222')))
Chk 'emergency: fresh flat 555 now gone'       (-not(Test-Path -LiteralPath $flatFresh.FullName))
Chk 'emergency: live appid 333 STILL survives' (Test-Path -LiteralPath (Join-Path $lc '333\333_logo.jpg'))
# ui.disk_guard.trim_librarycache=false has to mean "never", otherwise an operator who set it
# would get the artwork cache deleted by an emergency he never agreed to.
$banned=New-File (Join-Path $lc '888\888_logo.jpg') 600
(Get-Item -LiteralPath (Join-Path $lc '888')).LastWriteTime=(Get-Date).AddDays(-9)
$dgTrimLibCache=$false
[void](Invoke-CacheTrim 'banned' 0 -Force)
$dgTrimLibCache=$true
Chk 'trim_librarycache=false beats -Force'     (Test-Path -LiteralPath $banned.FullName)

# ---------- 3c) what STEP8 calls after every uninstall ----------
('--- Remove-OrphanInstallDirs ---')
$o=Remove-OrphanInstallDirs 'test'
('   returned: dirs='+$o.dirs+' mb='+$o.mb)

# ---------- 4) assert what survived and what did not ----------
'--- assertions ---'
Chk 'appinfo.vdf survives'               (Test-Path -LiteralPath $appinfo.FullName)
Chk 'packageinfo.vdf survives'           (Test-Path -LiteralPath $pkg.FullName)
Chk 'appcache\stats survives'            (Test-Path -LiteralPath $statsF.FullName)
Chk 'librarycache\notes.txt survives'    (Test-Path -LiteralPath $libOther.FullName)
Chk 'appmanifest_333.acf survives'       (Test-Path -LiteralPath $acf)
Chk 'steamapps\downloading survives'     (Test-Path -LiteralPath $chunk.FullName)
Chk 'common\GameLive (live installdir) survives' (Test-Path -LiteralPath $liveGame.FullName)
Chk 'common\OrphanGame deleted'          (-not(Test-Path -LiteralPath $orphan))
Chk 'common\BusyGame survives (proc inside)' (Test-Path -LiteralPath $orphan2F.FullName)
if($hasJunction){
  Chk 'junction TARGET folder survived the orphan purge' (Test-Path -LiteralPath $outF.FullName)
  Chk 'junction itself was unlinked'                     (-not(Test-Path -LiteralPath (Join-Path $orphan 'DataLink')))
} else { '  SKIP  junction checks (junction could not be created here - run on NTFS, non-admin is enough)' }

# ---------- 5) guards that must switch the behaviour off ----------
('--- purge_orphan_dirs = false ---')
$again=New-File (Join-Path $common 'SecondOrphan\x.dat') 500
$dgPurgeOrphans=$false
$o2=Remove-OrphanInstallDirs 'test'
Chk 'disabled by config: nothing removed' ($o2.dirs -eq 0 -and (Test-Path -LiteralPath $again.FullName))
$dgPurgeOrphans=$true

('--- unreadable manifest blocks the orphan purge ---')
# a DIRECTORY named appmanifest_777.acf: Get-ManifestIds counts it, Read-AcfText can never open it
New-Item -ItemType Directory -Force -Path (Join-Path $sa 'appmanifest_777.acf') | Out-Null
$third=New-File (Join-Path $common 'ThirdOrphan\x.dat') 500
$o3=Remove-OrphanInstallDirs 'test'
Chk 'unreadable acf -> orphan purge bails' ($o3.dirs -eq 0 -and (Test-Path -LiteralPath $third.FullName) -and ($script:logs -join "`n") -match 'orphan')
Chk 'ThirdOrphan survives'                 (Test-Path -LiteralPath $third.FullName)

('--- disk gate ---')
$dgMinFreeGB=1
Chk 'Test-DiskRoom true when threshold is tiny' [bool](Test-DiskRoom 'test-low')
$dgMinFreeGB=99999
Chk 'Test-DiskRoom false when threshold is huge' (-not [bool](Test-DiskRoom 'test-high'))
Chk 'refusal message carries the disk-full marker' ((($script:logs -join "`n")).Contains($MK))
# ui.disk_guard.enabled=false is the operator's 'I watch the disk myself' switch (15.10, and it is
# the CURRENT value in steam_config.json): the space gate must then never stop an install, however
# impossible the threshold - while the VOLUME HEALTH gate next to it stays independent.
$dgEnabled=$false
Chk 'enabled=false: space gate never stops the round' [bool](Test-DiskRoom 'test-off')
$dgEnabled=$true; $dgMinFreeGB=8

# ---------- 5b) volume health gate (23.10: NTFS damage -> every commit dies 'Corrupt disk') ----------
# Report-DiskState already had to call the real Get-VolumeHealth above without exploding, which is
# the honest proof the function survives a machine where Get-Volume answers nothing at all. Here the
# MEASUREMENT is faked, because we cannot manufacture a damaged NTFS - and must not depend on the
# operator's disk state: a broken disk during the test would otherwise fail the 'healthy' cases.
function Get-VolumeHealth([string]$driveLetter){ return $script:FakeVol }
('--- Test-VolumeHealthy with a faked Get-Volume ---')
$script:FakeVol=@{ health='Healthy'; op='OK' }
Chk 'healthy volume: gate lets the round run' [bool](Test-VolumeHealthy 't-healthy')
$script:FakeVol=@{ health=''; op='' }
Chk 'empty answer counts as healthy (no measurement != crash)' [bool](Test-VolumeHealthy 't-empty')
$script:FakeVol=$null
[void](Test-VolumeHealthy 't-null')
Chk 'unmeasurable volume does NOT stop the run' [bool](Test-VolumeHealthy 't-null2')
Chk 'and says so in the log' ((($script:logs -join "`n") -match 'Get-Volume') -or (($script:logs -join "`n") -match 'not'))
$script:FakeVol=@{ health='Warning'; op='Full Repair Needed' }
$script:EnvStopNote=''
$okDamaged=[bool](Test-VolumeHealthy 't-damaged')
Chk 'Warning / Full Repair Needed stops the run' (-not $okDamaged)
Chk 'the damage is described for the operator' ($script:EnvStopNote -match 'Warning' -and $script:EnvStopNote -match 'Repair')
$dgVolumeHealth=$false
Chk 'disk_guard.volume_health=false disables the gate' [bool](Test-VolumeHealthy 't-off')
$dgVolumeHealth=$true
$script:FakeVol=@{ health='Healthy'; op='Repair Needed' }
Chk 'an OperationalStatus asking for repair is enough to stop' (-not [bool](Test-VolumeHealthy 't-repair-op'))

# ---------- 5c) NTFS evidence line: REPORT ONLY, must never be a gate (23.10) ----------
# Get-Volume says Healthy again after NTFS repaired itself online, while the System log still holds
# the OS admitting the damage and asking for an offline CHKDSK /F. The cycle must SHOW that to the
# operator and must NOT stop on it - otherwise a healthy-after-repair volume blocks every round.
# ADVANCED function: the cycle calls Get-WinEvent with -FilterHashtable AND -ErrorAction, so the fake
# must bind both (a simple function has no common parameters and the call would throw, the catch in
# the code under test would swallow it and the test would pass on an empty result - a lie).
function Get-WinEvent{ [CmdletBinding()] param($FilterHashtable)
  if($null -eq $script:FakeEv){ return @() }
  return @($script:FakeEv | Where-Object { $_.ProviderName -eq $FilterHashtable.ProviderName -and $_.Id -in @(55,98,132) })
}
$now=Get-Date
$script:FakeEv=@(
  [pscustomobject]@{ ProviderName='Ntfs'; Id=132; TimeCreated=$now.AddMinutes(-3); Message=("Too many recovery events." + [char]10 + "second line that must not be printed") },
  [pscustomobject]@{ ProviderName='Ntfs'; Id=55; TimeCreated=$now.AddHours(-19); Message='File system corruption on volume C:.' },
  [pscustomobject]@{ ProviderName='Microsoft-Windows-Ntfs'; Id=98; TimeCreated=$now.AddHours(-12); Message='Volume C: needs to be taken offline for a full check. Run CHKDSK /F.' },
  [pscustomobject]@{ ProviderName='Ntfs'; Id=55; TimeCreated=$now.AddHours(-18); Message='File system corruption on volume C:.' }
)
$e1=Get-NtfsDamageEvidence 24
('   line: '+$e1)
Chk 'the evidence line names the ids it found' ($e1 -match '55 x2' -and $e1 -match '98 x1' -and $e1 -match '132 x1')
Chk 'the evidence line is not empty' ($e1.Length -gt 10)
Chk 'the newest event is quoted, not the oldest' ($e1 -match 'Too many recovery events')
Chk 'only the FIRST line of the message is used' (-not ($e1 -match 'must not be printed'))
# 'НЕ валит' (="does not stop") built from code points, AGENTS.md item 1: the line MUST tell the
# operator it is advice, otherwise somebody will make it a hard stop and a repaired volume will
# block every round forever.
$NOTGATE=-join @(0x041D,0x0415,0x0020,0x0432,0x0430,0x043B,0x0438,0x0442 | ForEach-Object { [char]$_ })
Chk 'the line says out loud that it does NOT stop the round' ($e1.Contains($NOTGATE))
Chk 'hours=0 means do not query the log at all' ((Get-NtfsDamageEvidence 0) -eq '')
$script:FakeEv=@()
Chk 'no events -> empty string (the caller stays silent)' ((Get-NtfsDamageEvidence 24) -eq '')
$script:FakeEv=$null
Chk 'hours<0 also returns empty' ((Get-NtfsDamageEvidence -1) -eq '')
# the gate itself must not consult the log: a round may not stop because of a log line
Chk 'Test-VolumeHealthy never calls Get-NtfsDamageEvidence' (-not ((Get-Command Test-VolumeHealthy).Definition -match 'Get-NtfsDamageEvidence'))

# ---------- 5d) STEP5: a STALE envfail verdict must not block after chkdsk (24.10) ----------
# Production died on this exact branch on 24.10 08:20 with
#   "Cannot convert value "Healthy" to type "System.Int32"" - a hand-written health condition used
#   "-$vh.health" (UNARY MINUS on the string "Healthy" => cast to int) instead of "-not $vh.health".
# _check.ps1 could not see it (the file parses perfectly) and no test executed that branch, so every
# round of the operator died in STEP5. The IF BLOCK IS TAKEN VERBATIM from SteamOnceUI.ps1 by AST and
# executed against fake volumes, so the real boolean expression is what gets proved.
# FindAll also returns the OUTER if statements whose text CONTAINS ours (measured: 3 hits, the
# biggest 9131 chars). The block we want is the SMALLEST match - that is the if(...) itself.
$cand=@($ast.FindAll({ param($x)
  $x -is [System.Management.Automation.Language.IfStatementAst] -and $x.Extent.Text -match 'Test-EnvFailResult \$sr0'
},$true))
$blk=''; $blen=0
foreach($c in $cand){ $l=[string]$c.Extent.Text; if($blen -eq 0 -or $l.Length -lt $blen){ $blk=$l; $blen=$l.Length } }
Chk 'the STEP5 stale-verdict branch is still present in the script' ($blen -gt 0 -and $blen -lt 2000)
Chk 'the branch delegates to the tested Test-VolumeHealthy (no hand-rolled health math)' ($blk -match 'Test-VolumeHealthy')
# the class of bug that actually shipped: unary minus on a STRING member
$d0=[char]0x0024
Chk 'no unary minus applied to a textual volume property in the branch' (-not ($blk -match ('(?<![-\w=!<>])-'+$d0+'[A-Za-z_]\w*\.(health|op|state)\b')))

$script:envFailSig=@('Corrupt disk','Disk write failure')
$appid=2438150
$schedLine='[2026-10-23 19:57:23] AppID 2438150 scheduler finished : removed from schedule (result Corrupt disk, state 0x602)'
function Test-EnvFailResult([string]$result){
  if(-not $result){ return $false }
  foreach($s in $script:envFailSig){ if($result -match $s){ return $true } }
  return $false
}
function Run-StaleBranch($vol){
  $script:FakeVol=$vol
  $sr0=[pscustomobject]@{ result='Corrupt disk'; state='0x602'; ts=(Get-Date).AddHours(-13); line=$schedLine }
  $script:EnvStop=$false; $script:EnvStopNote=''
  $before=$script:logs.Count; $err=''
  try{ Invoke-Expression $blk } catch{ $err=$_.Exception.Message }
  return @{ err=$err; stop=[bool]$script:EnvStop; note=[string]$script:EnvStopNote; log=((@($script:logs) | Select-Object -Skip $before) -join "`n") }
}
('--- STEP5 stale-verdict branch, real text from the script, faked volume ---')
$A=Run-StaleBranch @{ health='Healthy'; op='OK' }
('   healthy volume -> err=['+$A.err+']')
Chk 'healthy volume after chkdsk: the branch does NOT throw' ($A.err -eq '')
Chk 'healthy volume: the run is NOT stopped' (-not $A.stop)
Chk 'healthy volume: the verdict is explained as stale' ($A.log -match 'Corrupt disk')
$B=Run-StaleBranch @{ health='Warning'; op='Full Repair Needed' }
Chk 'damaged volume: the branch DOES throw' ($B.err -ne '')
Chk 'damaged volume: the throw names it a DISK error' ($B.err -match ([string][char]0x041E+[char]0x0428+[char]0x0418+[char]0x0411+[char]0x041A+[char]0x0410))
Chk 'damaged volume: EnvStop is set (supervisor must not relaunch)' $B.stop
Chk 'damaged volume: the note keeps the scheduler line' ($B.note -match 'Corrupt disk')
$C=Run-StaleBranch $null
Chk 'unmeasurable volume: treated as stale, NOT a crash' ($C.err -eq '' -and -not $C.stop)
$dgVolumeHealth=$false
$D=Run-StaleBranch @{ health='Warning'; op='Full Repair Needed' }
Chk 'volume_health=false: the gate cannot hold a stale verdict hostage' ($D.err -eq '' -and -not $D.stop)
$dgVolumeHealth=$true

('--- Report-DiskState runs (numbers only, no deletion) ---')
$dgMinFreeGB=8
Report-DiskState 'test'
Chk 'report mentions the protected list' (($script:logs -join "`n") -match 'appcache')

('')
('LOG lines the functions produced ('+$script:logs.Count+'):')
foreach($l in ($script:logs | Select-Object -Last 8)){ '   '+$l }
('')
if($script:bad.Count -gt 0){ '=== FAILS ('+$script:bad.Count+'): '+($script:bad -join ' | ')+' ==='; exit 1 }
'=== ALL '+$script:logs.Count+' log lines, 0 fails ==='
'Removing fake tree: '+$root
Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
