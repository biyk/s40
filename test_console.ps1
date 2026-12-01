# test_console.ps1 (ASCII only) - offline check of the S40CON console helper inside SteamOnceUI.ps1.
# It EXTRACTS the exact Add-Type -TypeDefinition block that declares class S40CON (no copy-paste, so
# the test can never drift from the cycle), compiles it and calls KillQuickEdit().
# Why this exists: with QuickEdit on, one mouse-drag in the cycle's console window freezes every
# Write-Host for minutes - the cycle keeps working but neither the window NOR the log file shows it
# (2026-10-08 16:49: a 60 s run-wait took 15 minutes of silence).
$ErrorActionPreference = 'Stop'
$src = Get-Content (Join-Path $PSScriptRoot 'SteamOnceUI.ps1') -Raw -Encoding UTF8
$found = $null
foreach($m in [regex]::Matches($src, '(?s)Add-Type -TypeDefinition @"(.*?)"@')) {
  if ($m.Groups[1].Value -match 'class S40CON') { $found = $m.Groups[1].Value; break }
}
if ($null -eq $found) { 'FAIL: S40CON block not found in SteamOnceUI.ps1'; exit 1 }
$ok = 0; $bad = 0
function Check([string]$name, [bool]$cond) {
  if ($cond) { $script:ok++; 'PASS ' + $name } else { $script:bad++; 'FAIL ' + $name }
}
try {
  Invoke-Expression ('Add-Type -TypeDefinition @"' + $found + '"@')
  Check 'S40CON compiles' $true
} catch {
  Check ('S40CON compiles -> ' + $_.Exception.Message) $false
  exit 1
}
$r = [S40CON]::KillQuickEdit()
Check ('KillQuickEdit returned a verdict: "' + $r + '"') ($r.Length -gt 0)
Check 'no CLR exception leaked' (-not ($r -match 'exception|Exception'))
'note: in a non-interactive/redirected shell "no console"/"GetConsoleMode failed" is the CORRECT answer;'
'note: on the live cycle window it must report quickedit_off=true (mode without 0x0040).'
if ($r -match 'quickedit_off=true') { Check 'quickedit really cleared' $true }
else { 'info: quickedit flag not confirmed here (' + $r + ')' }
Write-Output ('--- ' + $ok + ' PASS, ' + $bad + ' FAIL ---')
if ($bad -gt 0) { exit 1 } else { 'CONSOLE HELPER OK' }
