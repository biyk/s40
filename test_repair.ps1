# test_repair.ps1 -- offline harness: pull the NEW functions verbatim out of SteamOnceUI.ps1 (AST,
# no copy-paste drift) and exercise the path-parsing / exe-finding logic on the real stuck game.
# Read-only unless -Do, which performs the actual repair (links/copies into the launch folder).
# Works for both broken-launch cases: mangled exe NAME (3071220) and game unpacked one folder
# DEEPER than Steam expects (2238290). ASCII only.
param([switch]$Do,[int]$AppId=3071220)
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$ErrorActionPreference='Stop'
$src='C:\Users\Name\Desktop\s40\SteamOnceUI.ps1'

# --- stubs the extracted functions rely on (same definitions the cycle uses) ---
$steamApps='C:\Program Files (x86)\Steam\steamapps'
$contentLog=Join-Path 'C:\Program Files (x86)\Steam\logs' 'content_log.txt'
$lrNoise='(?i)^(UnityCrashHandler|CrashHandler|Gaijin|redist|setup|install|dxsetup|vcredist|VSInformationWriter|unins)'
$lrSkipDir='(?i)(_Data|_BurstDebugInformation_DoNotShip|MonoBleedingEdge|Steamworks|redist|dotless|_WindowsInstallers)$'
$lrDepth=4; $lrMaxFiles=300
function Log($m){ Write-Host ('LOG: '+$m) }
function AcfPath([int]$appid){ Join-Path $steamApps ("appmanifest_"+$appid+".acf") }
function Get-NewLogTail([long]$fromLen){ if(-not(Test-Path $contentLog)){ return '' }; $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite'); try{ if($fromLen -gt $fs.Length){$fromLen=0}; [void]$fs.Seek($fromLen,'Begin'); $sr=New-Object System.IO.StreamReader($fs);$t=$sr.ReadToEnd();$sr.Dispose();return $t } finally { $fs.Dispose() } }

# --- extract the repair functions from the real script text ---
$ast=[System.Management.Automation.Language.Parser]::ParseFile($src,[ref]$null,[ref]$null)
$names=@('Read-AcfText','Find-WantedExeFromLog','Get-AppInstallRoot','Collect-ExeList','Find-GameExeUnder','Materialize-LaunchDir','Repair-BrokenExePath')
foreach($n in $names){
  $fn=$ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n },$true) | Select-Object -First 1
  if(-not $fn){ throw ('function not found in '+$src+': '+$n) }
  Invoke-Expression $fn.Extent.Text
}
('extracted: '+($names -join ', '))

# --- 1) wanted exe path must come out of the log with correct Unicode ---
$wanted=Find-WantedExeFromLog $AppId 0
if(-not $wanted){ throw 'FAIL: no "Failed running app" line found for appid '+$AppId }
('wanted:            '+$wanted)
('wanted exists now: '+[bool](Test-Path -LiteralPath $wanted))
$wdir=[IO.Path]::GetDirectoryName($wanted)
('launch dir exists: '+[bool](Test-Path -LiteralPath $wdir))

# --- 2) the real exe must be found RECURSIVELY under the install folder ---
$root=Get-AppInstallRoot $AppId
if(-not $root){ throw 'FAIL: no installdir in the manifest of '+$AppId }
('install root:      '+$root+'  exists='+[bool](Test-Path -LiteralPath $root))
$real=Find-GameExeUnder $root ([IO.Path]::GetFileName($wanted))
if(-not $real){ throw 'FAIL: Find-GameExeUnder found nothing under '+$root }
('found real exe:    '+$real.FullName+' size='+$real.Length)
$rdir=[IO.Path]::GetDirectoryName($real.FullName)
('same folder as launch dir: '+[bool]($rdir -ieq $wdir)+'   (False = game unpacked deeper, needs materializing)')

# --- 3) what the repair would place next to the launch exe (plan, nothing written) ---
if($rdir -ine $wdir){
  foreach($it in @(Get-ChildItem -LiteralPath $rdir -Force -ErrorAction SilentlyContinue)){
    $t=Join-Path $wdir $it.Name
    $act='skip (already there)'
    if(-not (Test-Path -LiteralPath $t)){ if($it.PSIsContainer){ $act='JUNCTION' } else { $act='HARDLINK' } }
    ('  plan: '+$act.PadRight(20)+$it.Name)
  }
}

# --- 4) Get-GameProc's installdir must be readable (the UTF8 ACF fix) ---
$dir=Join-Path (Join-Path $steamApps 'common') ([regex]::Match((Get-Content (AcfPath $AppId) -Raw -Encoding UTF8),'"installdir"\s+"([^"]*)"').Groups[1].Value)
('installdir from ACF exists: '+[bool](Test-Path -LiteralPath $dir))

# --- 5) the repair itself (only with -Do: it links/copies) ---
if($Do){
  $r=Repair-BrokenExePath $AppId $wanted
  ('Repair-BrokenExePath returned: '+$r)
  ('after repair, wanted exists: '+[bool](Test-Path -LiteralPath $wanted))
}else{
  Write-Host 'PREVIEW ONLY: pass -Do to run Repair-BrokenExePath (creates links/copies in the launch folder).'
}
