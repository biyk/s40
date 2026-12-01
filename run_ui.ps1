# run_ui.ps1 - launcher for the UI-driven Steam40k pass (run it in YOUR OWN terminal window).
#
# THIS FILE IS ASCII ON PURPOSE (13.10). The IDE strips the UTF-8 BOM from every .ps1 it re-saves,
# and a Cyrillic script without a BOM does not even PARSE (AGENTS.md item 1) - the operator's very
# first run today died on "Unexpected token )" in this launcher. An entry point must survive that,
# so: (1) no Cyrillic literals here, the banner strings come from steam_config.json -> ui.launcher
# (read with -Encoding UTF8), and (2) add_bom.ps1 is run FIRST and re-adds the BOM to every script
# that needs one, including SteamOnceUI.ps1 that we are about to launch.
#
# Usage:
#   .\run_ui.ps1                 default: rounds loop (ui.rounds, 50 now), 1 round = 1 game
#   .\run_ui.ps1 -Rounds 50      run exactly 50 rounds (install -> run -> kill -> delete), pause between
#   .\run_ui.ps1 -Rounds 1       exactly one game
#   .\run_ui.ps1 -NavOnly        stop after navigation (steps 1-4)
#   .\run_ui.ps1 -InstallProbe   stop after install-dialog/appid discovery, then clean up
#   .\run_ui.ps1 -RunSeconds 30  custom run time
#   .\run_ui.ps1 -FixLaunch 3071220  repair a broken exe path (Steam: "missing executable") and relaunch
#   .\run_ui.ps1 -ShotDlg            show the separate Steam dialog windows + where it would click (no clicks)
#   .\run_ui.ps1 -SteamDlg           press the affirmative button of every separate Steam dialog window
#   .\run_ui.ps1 -DiskNow            report free space + what the cycle could clean (NO deletion)
#   .\run_ui.ps1 -TrimNow [-Deep]    clean Steam caches while Steam is alive (part of it stays locked;
#                                    the full effect is disk_trim.ps1 -Do -StopSteam with Steam closed)
# Everything is printed live to this console AND saved to data\steam_ui_once_log.txt.
# NOTE: SteamOnceUI.ps1 needs ADMINISTRATOR rights (clicks into the elevated "Windows Components"
# dialog are dropped by Windows otherwise) - it silently re-launches itself elevated, so the live
# output moves to that new console window; data\steam_ui_once_log.txt stays the source of truth.
param(
  [int]$RunSeconds = 0,
  [int]$Rounds = 0,
  [string]$TestPhase,
  [string]$Capture,
  [string]$ShowColor,
  [switch]$NavOnly,
  [switch]$InstallProbe,
  [switch]$ConfirmNow,
  [switch]$FindInstall,
  [switch]$StrayNow,
  [switch]$FixStray,
  [switch]$SkipPrereq,
  [switch]$SteamDlg,
  [switch]$ShotDlg,
  [switch]$SkipFilter,
  [int]$FixLaunch = 0,
  [switch]$DiskNow,
  [switch]$TrimNow,
  [switch]$Deep,
  [switch]$Shot
)
$ErrorActionPreference='Stop'
$host.UI.RawUI.WindowTitle='Steam40k UI pass'
$root=$PSScriptRoot
# ---- 1) heal the BOM before anything can fail on it (AGENTS.md item 1) ----
$heal=Join-Path $root 'add_bom.ps1'
if(Test-Path -LiteralPath $heal){
  try{ & $heal | Out-Null } catch { Write-Host ('add_bom.ps1 failed: '+$_.Exception.Message) }
}
$main=Join-Path $root 'SteamOnceUI.ps1'
if(-not(Test-Path -LiteralPath $main)){ Write-Host ('MAIN SCRIPT NOT FOUND: '+$main); exit 1 }
# refuse to start a script the parser cannot even read - better here than a cryptic child crash
$errs=$null
[void][System.Management.Automation.Language.Parser]::ParseFile($main,[ref]$null,[ref]$errs)
if(@($errs).Count -gt 0){
  Write-Host ('STEAMONCEUI.PS1 DOES NOT PARSE ('+[string]@($errs).Count+' errors), first: line '+$errs[0].Extent.StartLineNumber+' - '+$errs[0].Message)
  Write-Host 'run add_bom.ps1 and _check.ps1, then start again'
  exit 1
}
# ---- 2) banner (Russian strings live in steam_config.json, this file stays ASCII) ----
$msg=@{ title='=== Steam40k: UI pass ==='; focus='Steam takes the focus. Do NOT click other windows during the pass.'; log='log: '; shots='error shots: ' }
try{
  $j=Get-Content (Join-Path $root 'steam_config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
  if($j.ui.launcher){
    foreach($k in @('title','focus','log_label','shots_label')){
      $v=[string]$j.ui.launcher.$k
      if($v){ $msg[$k.Replace('_label','')]=$v }
    }
  }
} catch { Write-Host ('steam_config.json not read for the banner: '+$_.Exception.Message) }
Write-Host $msg.title -ForegroundColor Cyan
Write-Host $msg.focus
Write-Host ($msg.log+(Join-Path $root 'data\steam_ui_once_log.txt'))
Write-Host ($msg.shots+(Join-Path $root 'data\shots'))
Write-Host '--------------------------------'
# NAMED (hashtable) splatting: array splatting would pass values positionally and bind them wrong.
$splat=@{}
if($PSBoundParameters.ContainsKey('RunSeconds')){ $splat['RunSeconds']=$RunSeconds }
if($PSBoundParameters.ContainsKey('Rounds')){    $splat['Rounds']=$Rounds }
if($PSBoundParameters.ContainsKey('TestPhase')){  $splat['TestPhase']=$TestPhase }
if($PSBoundParameters.ContainsKey('Capture')){    $splat['Capture']=$Capture }
if($PSBoundParameters.ContainsKey('ShowColor')){  $splat['ShowColor']=$ShowColor }
if($NavOnly){        $splat['NavOnly']=$true }
if($InstallProbe){   $splat['InstallProbe']=$true }
if($ConfirmNow){     $splat['ConfirmNow']=$true }
if($FindInstall){    $splat['FindInstall']=$true }
if($StrayNow){       $splat['StrayNow']=$true }
if($FixStray){       $splat['FixStray']=$true }
if($SkipPrereq){     $splat['SkipPrereq']=$true }
if($SteamDlg){       $splat['SteamDlg']=$true }
if($ShotDlg){        $splat['ShotDlg']=$true }
if($SkipFilter){     $splat['SkipFilter']=$true }
if($PSBoundParameters.ContainsKey('FixLaunch')){ $splat['FixLaunch']=$FixLaunch }
if($DiskNow){        $splat['DiskNow']=$true }
if($TrimNow){        $splat['TrimNow']=$true }
if($Deep){           $splat['Deep']=$true }
if($Shot){           $splat['Shot']=$true }
& $main @splat
exit $LASTEXITCODE
