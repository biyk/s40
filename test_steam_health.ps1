# test_steam_health.ps1 -- offline harness for the Steam-client-health helpers: pulls
# Test-SteamUriAccepted verbatim out of SteamOnceUI.ps1 (AST, no copy-paste drift) and runs it
# against the REAL console_log.txt. This is what tells the operator apart:
#   "client did not take the command" vs "client took it but its UI shows nothing".
# Read-only, never touches windows or Steam. ASCII only.
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$src='C:\Users\Name\Desktop\s40\SteamOnceUI.ps1'
$consoleLog='C:\Program Files (x86)\Steam\logs\console_log.txt'
function Log($m){ Write-Host ('LOG: '+$m) }

$ast=[System.Management.Automation.Language.Parser]::ParseFile($src,[ref]$null,[ref]$null)
foreach($n in @('Test-SteamUriAccepted','Test-SteamProcess')){
  $fn=$ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n },$true) | Select-Object -First 1
  if(-not $fn){ throw ('function not found in '+$src+': '+$n) }
  Invoke-Expression $fn.Extent.Text
}
('extracted: Test-SteamUriAccepted, Test-SteamProcess')

$fails=0
function Check($name,$got,$exp){
  $ok = ("$got" -eq "$exp")
  if(-not $ok){ $script:fails++ }
  Write-Host ($(if($ok){'PASS'}else{'FAIL'}).PadRight(6)+$name+'  got=['+$got+'] expected=['+$exp+']')
}

# --- process probe against the live machine (steam.exe is running now) ---
Check 'Test-SteamProcess sees steam.exe' (Test-SteamProcess) $true

if(-not (Test-Path $consoleLog)){ throw ('no console_log to test on: '+$consoleLog) }
$len=(Get-Item $consoleLog).Length
('console_log size: '+$len)

# --- today's real evidence, TAKEN FROM THE LOG (Steam rotates console_log on every client
# restart, so hardcoding an appid from some past session fails the day Steam restarts: that is
# noise, not a regression - it happened on 2026-10-09 when the 06.10 uninstall line was gone) ---
$txt=''
$fs=[System.IO.File]::Open($consoleLog,'Open','Read','ReadWrite')
try{ $sr=New-Object System.IO.StreamReader($fs); $txt=$sr.ReadToEnd(); $sr.Dispose() } finally { $fs.Dispose() }
$present=$null
foreach($l in ($txt -split "`n")){ if($l -match 'ExecuteSteamURL:\s*"([^"]+)"'){ $present=$matches[1] } }
if(-not $present){
  Write-Host ('SKIP  no ExecuteSteamURL line in console_log - URI assertions impossible today')
}else{
  Write-Host ('evidence URI taken from the log: '+$present)
  Check 'accepted URI from full log' (Test-SteamUriAccepted $present 0) $true
  Check 'nothing after current EOF'  (Test-SteamUriAccepted $present $len) $false
  # a $fromLen beyond EOF is clamped to 0 (rotated/truncated log must not hide the answer)
  Check 'fromLen beyond EOF clamps'  (Test-SteamUriAccepted $present ($len+5000)) $true
}
Check 'URI never issued'           (Test-SteamUriAccepted 'steam://uninstall/9999999' 0) $false
# unreadable log => $null (unknown), NOT a false 'not accepted'
$consoleLog='C:\does\not\exist\console_log.txt'
Check 'missing log returns null'   (Test-SteamUriAccepted 'steam://uninstall/1' 0) $null

Write-Host ('--- cases: 6, failures: '+$fails+' ---')
if($fails -gt 0){ Write-Host 'STEAM HEALTH TEST: FAIL'; exit 1 }
Write-Host 'STEAM HEALTH TEST: PASS'
