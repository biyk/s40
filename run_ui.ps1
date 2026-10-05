# run_ui.ps1 - launcher for the UI-driven Steam40k pass (run it in YOUR OWN terminal window).
# Usage:
#   .\run_ui.ps1                 full one pass: install -> run(60s) -> kill -> delete
#   .\run_ui.ps1 -NavOnly        stop after navigation (steps 1-4)
#   .\run_ui.ps1 -InstallProbe   stop after install-dialog/appid discovery, then clean up
#   .\run_ui.ps1 -RunSeconds 30  custom run time
# Everything is printed live to this console AND saved to data\steam_ui_once_log.txt.
param(
  [int]$RunSeconds = 0,
  [string]$TestPhase,
  [string]$Capture,
  [string]$ShowColor,
  [switch]$NavOnly,
  [switch]$InstallProbe,
  [switch]$ConfirmNow,
  [switch]$SkipFilter,
  [switch]$Shot
)
$ErrorActionPreference='Stop'
$host.UI.RawUI.WindowTitle='Steam40k UI pass'
$main=Join-Path $PSScriptRoot 'SteamOnceUI.ps1'
Write-Host '=== Steam40k: UI-прогон ===' -ForegroundColor Cyan
Write-Host 'Steam перехватит фокус. Во время прогона НЕ кликай по другим окнам.'
Write-Host ('лог: '+ (Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'))
Write-Host ('скриншоты ошибок: '+ (Join-Path $PSScriptRoot 'data\shots'))
Write-Host '--------------------------------'
# NAMED (hashtable) splatting: array splatting would pass values positionally and bind them wrong.
$splat=@{}
if($PSBoundParameters.ContainsKey('RunSeconds')){ $splat['RunSeconds']=$RunSeconds }
if($PSBoundParameters.ContainsKey('TestPhase')){  $splat['TestPhase']=$TestPhase }
if($PSBoundParameters.ContainsKey('Capture')){    $splat['Capture']=$Capture }
if($PSBoundParameters.ContainsKey('ShowColor')){  $splat['ShowColor']=$ShowColor }
if($NavOnly){        $splat['NavOnly']=$true }
if($InstallProbe){   $splat['InstallProbe']=$true }
if($ConfirmNow){     $splat['ConfirmNow']=$true }
if($SkipFilter){     $splat['SkipFilter']=$true }
if($Shot){           $splat['Shot']=$true }
& $main @splat
exit $LASTEXITCODE
