# run_ui.ps1 - elevated, one-shot launcher for SteamOnceUI.ps1.
# Startup goal: machine/user session starts -> this script starts -> SteamOnceUI.ps1 starts.
# No PhpStorm. No infinite supervisor restart. Default rounds: 5000.
param(
  [int]$RunSeconds = 0,
  [int]$Rounds = 5000,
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
  [switch]$Shot,
  [switch]$StartupRelaunched
)

$ErrorActionPreference='Stop'
$root=$PSScriptRoot
if(-not $root){ $root=Split-Path -Parent $MyInvocation.MyCommand.Path }
try { $host.UI.RawUI.WindowTitle='Steam40k UI pass' } catch { }

function Test-IsAdmin {
  $idCur=[Security.Principal.WindowsIdentity]::GetCurrent()
  return (New-Object Security.Principal.WindowsPrincipal($idCur)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# If started non-elevated (including ordinary PowerShell for an admin user),
# re-launch THIS script once elevated. Do not let SteamOnceUI.ps1 start its
# restart supervisor from a non-elevated parent. -StartupRelaunched prevents loops.
if(-not (Test-IsAdmin)){
  if($StartupRelaunched){
    throw 'run_ui.ps1: elevation failed; refusing to re-launch again. Start PowerShell as Administrator or use scheduled task with highest privileges.'
  }
  $elArgs=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$PSCommandPath,'-StartupRelaunched')
  foreach($k in $PSBoundParameters.Keys){
    if($k -eq 'StartupRelaunched'){ continue }
    $v=$PSBoundParameters[$k]
    if($v -is [switch]){ if($v.IsPresent){ $elArgs+=('-'+$k) } }
    else { $val=[string]$v; if($val -match '\s'){ $val='"'+$val+'"' }; $elArgs+=('-'+$k); $elArgs+=$val }
  }
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -WorkingDirectory $root -ArgumentList $elArgs
  exit 0
}

# heal BOM first, as before
$heal=Join-Path $root 'add_bom.ps1'
if(Test-Path -LiteralPath $heal){
  try { & $heal | Out-Null } catch { Write-Host ('add_bom.ps1 failed: '+$_.Exception.Message) }
}

$main=Join-Path $root 'SteamOnceUI.ps1'
if(-not (Test-Path -LiteralPath $main)){ Write-Host ('MAIN SCRIPT NOT FOUND: '+$main); exit 1 }

# refuse to start a script the parser cannot read
$errs=$null
[void][System.Management.Automation.Language.Parser]::ParseFile($main,[ref]$null,[ref]$errs)
if(@($errs).Count -gt 0){
  Write-Host ('STEAMONCEUI.PS1 DOES NOT PARSE ('+[string]@($errs).Count+' errors), first: line '+$errs[0].Extent.StartLineNumber+' - '+$errs[0].Message)
  Write-Host 'run add_bom.ps1 and _check.ps1, then start again'
  exit 1
}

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

$splat=@{}
if($PSBoundParameters.ContainsKey('RunSeconds')){ $splat['RunSeconds']=$RunSeconds }
if($PSBoundParameters.ContainsKey('Rounds')){    $splat['Rounds']=$Rounds } else { $splat['Rounds']=5000 }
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

# We are elevated here, so SteamOnceUI.ps1 skips its non-elevated
# re-launch/supervisor block. That block would normally remove a stale stop
# file; since we bypass it, clear data\steam_cycle.stop ourselves.
$stopFile=Join-Path $root 'data\steam_cycle.stop'
if(Test-Path -LiteralPath $stopFile){ Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue }

# Default is 5000 rounds; elevated mode still prevents [SUPERVISOR] restart-loop.
& $main @splat
exit $LASTEXITCODE
