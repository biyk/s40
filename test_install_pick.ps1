# test_install_pick.ps1 (ASCII only) - offline regression for the INSTALL-target rework of 2026-10-10.
# It harvests the REAL functions out of SteamOnceUI.ps1 through the AST (no copy-paste, so the test can
# never drift from the cycle) and runs them against a synthetic steamapps tree that reproduces the
# "7 Wonders" case exactly.
#
# What went wrong live (09-10.10, 17 rounds overnight, ~30 minutes each):
#   STEP4 opened the page of the first "Never launched" game = the DEMO 16032. Clicking INSTALL made
#   Steam create TWO manifests: 16032 (StateFlags 4, SizeOnDisk 0, empty InstalledDepots,
#   SharedDepots { 16031 -> owner 16030 }) and 16030 (StateFlags 68 = 4 | 64 "Shared Only", 147 MB,
#   the app that really owns the depot). Get-ManifestIds enumerates files by name, so 16030 came
#   FIRST, the round adopted appid=16030, and the old Test-Installed demanded "StateFlags -eq 4" -
#   a shared-only parent never reaches plain 4, so STEP5 re-issued steam://install/16030. That URI
#   names ONE appid, so Steam installed the ORIGINAL game instead of the demo the page was about,
#   STEP6 burned the whole 1800 s, and the round failed again. Nothing was ever written to
#   steam_skip_list.csv because Steam never reported an error - it was fully installed all along.
#
# The fix has four parts, all checked here:
#   1) StateFlags is treated as a BITMASK (bit 0x04 = Fully Installed, 0x01 = Invalid), not as 4/36.
#   2) the round is driven by the real product, never by a shared-depot shell (bit 0x40 Shared Only).
#   3) install is (re)started by clicking the blue INSTALL button on the open page, so Steam itself
#      chooses which apps/depots are needed. steam://install/<appid> may only come back as the SECOND
#      way, and only where the appid is certain (its own manifest is already on disk, or Steam itself
#      named it in content_log) - see Start-InstallByUri; the fresh-page path must never call it blind.
#   4) STEP8 also removes the same-product apps (SharedDepots owners / shared-only twins), otherwise
#      the original game and all its bytes stay on disk after the demo is "deleted".
$ErrorActionPreference = 'Stop'
$root = 'C:\Users\Name\Desktop\s40'
$srcPath = Join-Path $root 'SteamOnceUI.ps1'
$src = Get-Content -LiteralPath $srcPath -Raw -Encoding UTF8
$ok = 0; $bad = 0
function Check([string]$name, [bool]$cond) {
  if ($cond) { $script:ok++; 'PASS ' + $name } else { $script:bad++; 'FAIL ' + $name }
}

# ---- 1) static: steam://install must exist ONLY inside the audited second-way helper ----
$codeOnly = ($src -split "`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
# the build tag legitimately MENTIONS steam://install in prose, so look for the CALL, not the word
$uriCalls = @([regex]::Matches($codeOnly,'Invoke-SteamUri .{0,3}steam://[a-z]+') | ForEach-Object { $_.Value } | Select-Object -Unique)
$instCalls = @([regex]::Matches($codeOnly,'Invoke-SteamUri .{0,3}steam://install'))
Check ('steam://install is called exactly once (second way), call sites: [' + ($uriCalls -join ' | ') + ']') ($instCalls.Count -eq 1)
$astPre = [System.Management.Automation.Language.Parser]::ParseFile($srcPath, [ref]$null, [ref]$null)
$uriFn = $astPre.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Start-InstallByUri' }, $true) | Select-Object -First 1
Check 'the single steam://install call lives inside function Start-InstallByUri' (($null -ne $uriFn) -and ($uriFn.Extent.Text -match 'steam://install') -and ($uriFn.Extent.Text -match 'function Start-InstallByUri\(\[int\]\$appid'))
Check 'second way refuses to run without a real appid' (($null -ne $uriFn) -and ($uriFn.Extent.Text -match '\$appid -le 0'))
Check 'InstallByClick helper exists' ($src -match 'function Start-InstallByClick')
Check 'STEP5 resume path clicks the page button first' ($codeOnly -match 'Start-InstallByClick \$beforeAll \$false \$appid')
Check 'STEP5 resume path falls back to the second way only after a failed click' ($codeOnly -match 'if\(-not \$ic\.started\)\{')
Check 'STEP5 fresh path uses the same helper and stays appid-blind' ($codeOnly -match 'Start-InstallByClick \$beforeAll \$true 0')
Check 'round appid is chosen, not taken as the first manifest' ($codeOnly -match 'Select-TargetAppid')
Check 'no "$new[0]" / "$inst[0]" adoption left' (-not ($codeOnly -match '\$new\[0\]|\$inst\[0\]'))
Check 'STEP8 cleans same-product apps' ($codeOnly -match 'Get-ProductAppids \$appid')
Check 'StateFlags equality checks are gone from Test-Installed' (-not ($codeOnly -match 'flags -eq 4 -or \$s\.flags -eq 36'))

# ---- 2) synthetic steamapps tree reproducing the live manifests ----
$tmp = Join-Path $env:TEMP ('s40_manifest_' + [Guid]::NewGuid().ToString('N').Substring(0,8))
$apps = Join-Path $tmp 'steamapps'
New-Item -ItemType Directory -Force -Path $apps | Out-Null
$common = Join-Path $apps 'common'
function Write-Manifest([int]$id, [string]$name, [int]$flags, [int64]$size, [string]$instDir, [string]$depotsBlock, [string]$sharedBlock) {
  $txt = "`"AppState`"`r`n{`r`n" +
    "`t`"appid`"`t`t`"$id`"`r`n" +
    "`t`"name`"`t`t`"$name`"`r`n" +
    "`t`"StateFlags`"`t`t`"$flags`"`r`n" +
    "`t`"installdir`"`t`t`"$instDir`"`r`n" +
    "`t`"SizeOnDisk`"`t`t`"$size`"`r`n" +
    $depotsBlock + $sharedBlock +
    '}' + "`r`n"
  # real ACF files are UTF-8 WITHOUT a BOM - the test must use the same encoding
  [IO.File]::WriteAllText((Join-Path $apps ('appmanifest_' + $id + '.acf')), $txt, (New-Object Text.UTF8Encoding($false)))
}
$dir7 = '7 Wonders - The Treasures of Seven'
Write-Manifest 16030 '7 Wonders: The Treasures of Seven' 68 146926858 $dir7 "`"InstalledDepots`"`r`n{`r`n`t`"16031`"`r`n`t{`r`n`t`t`"manifest`"`t`t`"256132308418807755`"`r`n`t}`r`n}`r`n" ''
Write-Manifest 16032 '7 Wonders - The Treasures of Seven Demo' 4 0 $dir7 "`"InstalledDepots`"`r`n{`r`n}`r`n" "`"SharedDepots`"`r`n{`r`n`t`"16031`"`t`t`"16030`"`r`n}`r`n"
Write-Manifest 990001 'Partial Download' 2 0 'Partial Download' '' ''
Write-Manifest 990002 'Broken Depot' 514 0 'Broken Depot' '' ''
Write-Manifest 990003 'Launch Failed Game' 36 12345 'Launch Failed Game' "`"InstalledDepots`"`r`n{`r`n}`r`n" ''
Write-Manifest 990004 'Invalid App' 5 12345 'Invalid App' '' ''
Write-Manifest 990005 'Plain Installed Game' 4 12345 'Plain Installed Game' '' ''
Write-Manifest 990006 'Standalone Shared Shell' 68 12345 'Standalone Shared Shell' '' ''
# the game folder of the demo must actually contain bytes (that is the shared-depot evidence)
$g7 = Join-Path $common $dir7
New-Item -ItemType Directory -Force -Path $g7 | Out-Null
[IO.File]::WriteAllText((Join-Path $g7 'game.exe'), 'stub')
New-Item -ItemType Directory -Force -Path (Join-Path $common 'Plain Installed Game') | Out-Null

# ---- 3) harvest the real functions and point them at the fake tree ----
$steamApps = $apps
$steamRoot = $tmp
function Log($m) { Write-Host ('LOG: ' + $m) }
$ast = [System.Management.Automation.Language.Parser]::ParseFile($srcPath, [ref]$null, [ref]$null)
$names = @('AcfPath','Read-AcfText','Get-AppManifestState','Get-ManifestIds','Get-AppInstallRoot','Test-SharedDepotInstalled','Test-Installed','Test-SharedOnlyApp','Select-TargetAppid','Get-ProductAppids')
$found = 0
foreach ($n in $names) {
  $fn = $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true) | Select-Object -First 1
  if (-not $fn) { Check ('function found in SteamOnceUI.ps1: ' + $n) $false; continue }
  $found++
  Invoke-Expression $fn.Extent.Text
}
Check ('all ' + $names.Count + ' functions harvested') ($found -eq $names.Count)

# ---- 4) Test-Installed as a bitmask ----
Check 'shared-only parent 68 = 4|64 counts as installed' (Test-Installed 16030)
Check 'demo 4 with SizeOnDisk=0 and shared depot counts as installed' (Test-Installed 16032)
Check 'partial download StateFlags=2 is NOT installed' (-not (Test-Installed 990001))
Check 'broken depot StateFlags=514 is NOT installed' (-not (Test-Installed 990002))
Check 'failed-launch StateFlags=36 (4|32) is installed' (Test-Installed 990003)
Check 'StateFlags=5 (Invalid bit set) is NOT installed' (-not (Test-Installed 990004))
Check 'plain StateFlags=4 is installed' (Test-Installed 990005)
Check 'unknown appid is NOT installed' (-not (Test-Installed 999999))

# ---- 5) shared-only detection and target selection ----
Check '16030 is a shared-depot shell' (Test-SharedOnlyApp 16030)
Check '16032 is a real product' (-not (Test-SharedOnlyApp 16032))
$ids = @(Get-ManifestIds)
Check ('manifest list is sorted by name so the shell comes first: ' + (($ids | Where-Object { $_ -ge 16030 -and $_ -le 16032 }) -join ',')) (($ids.IndexOf(16030)) -lt $ids.IndexOf(16032))
$sel = Select-TargetAppid $ids
Check ('from ALL manifests the round must take the DEMO 16032, got ' + $sel.appid) ($sel.appid -eq 16032)
Check ('the shell 16030 is reported as a shell, got ' + ($sel.shells -join ',')) ($sel.shells -contains 16030)
$sel2 = Select-TargetAppid @(16030, 16032)
Check 'order of the list does not matter (shell second)' ($sel2.appid -eq 16032)
$sel3 = Select-TargetAppid @(990006)
Check ('only shells present: still returns one appid to work with, got ' + $sel3.appid) ($sel3.appid -eq 990006)
Check 'empty list yields appid 0' ((Select-TargetAppid @()).appid -eq 0)

# ---- 6) same-product lookup used by STEP8 ----
$prod = @(Get-ProductAppids 16032)
Check ('Get-ProductAppids(16032) finds the depot owner 16030, got [' + ($prod -join ',') + ']') ($prod -contains 16030)
Check 'Get-ProductAppids never returns the app itself' (-not ($prod -contains 16032))
$prod2 = @(Get-ProductAppids 990005)
Check ('Get-ProductAppids of a standalone game is empty, got [' + ($prod2 -join ',') + ']') ($prod2.Count -eq 0)
$prod3 = @(Get-ProductAppids 16030)
Check ('asked about the OWNER the list stays empty (got [' + ($prod3 -join ',') + ']) - we must never sweep sibling demos that merely share the depot') ($prod3.Count -eq 0)
Check 'and that is safe because Select-TargetAppid always tracks the child, not the owner' ($sel.appid -ne 16030)

# ---- 7) the real Steam tree, if reachable, must give the same verdict ----
$cfg = Get-Content -LiteralPath (Join-Path $root 'steam_config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$realApps = Join-Path ([string]$cfg.steam_root) 'steamapps'
if (Test-Path (Join-Path $realApps 'appmanifest_16030.acf')) {
  $steamApps = $realApps
  $realIds = @(Get-ManifestIds | Where-Object { $_ -eq 16030 -or $_ -eq 16032 })
  $rsel = Select-TargetAppid $realIds
  Check ('live disk: the round takes ' + $rsel.appid + ', not the shared-only 16030') ($rsel.appid -eq 16032)
  Check 'live disk: both apps count as installed (nothing to download)' ((Test-Installed 16030) -and (Test-Installed 16032))
  $steamApps = $apps
} else {
  'info: the 7 Wonders pair is no longer on disk - live assertions skipped'
}

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Output ('--- ' + $ok + ' PASS, ' + $bad + ' FAIL ---')
if ($bad -gt 0) { exit 1 } else { 'INSTALL TARGET SELECTION OK' }
