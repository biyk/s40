# killcycle.ps1 (ASCII only) - force-stop the Steam40k cycles (old and UI ones).
# IMPORTANT: SteamOnceUI.ps1 now re-launches itself ELEVATED (High integrity), because clicking
# the system dialog "Windows Components" (process Fondue/OptionalFeatures, High IL) is impossible
# from a Medium IL process - Windows drops synthetic input across the integrity boundary.
# A Medium IL console therefore CANNOT Stop-Process the elevated cycle, so this helper elevates too.
# Graceful stop (no kill) stays: create the stop file data\steam_cycle.stop and the cycle finishes
# the current round and exits by itself.
$ErrorActionPreference='SilentlyContinue'
$me=[Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin=(New-Object Security.Principal.WindowsPrincipal($me)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not $isAdmin){
  Write-Host 'not elevated -> relaunching this helper elevated (otherwise the elevated cycle survives)'
  try{
    Start-Process powershell -Verb RunAs -Wait -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',$PSCommandPath)
    Write-Host 'done'
    exit
  }catch{ Write-Host ('elevation failed: '+$_.Exception.Message+' - continuing unprivileged') }
}
$pat='SteamCycle.ps1|SteamCycleForever.ps1|SteamOnceUI.ps1|run_ui.ps1'
$found=0
# Create the graceful stop file FIRST: the non-elevated supervisor relaunches the elevated child
# whenever it dies with a nonzero/vanished code. With this file present the supervisor stops instead
# of resurrecting, and the child also finishes its current round cleanly. The next real run deletes
# it automatically (start = intent to work).
$stop=Join-Path $PSScriptRoot 'data\steam_cycle.stop'
try{ New-Item -ItemType Directory -Force (Split-Path $stop) | Out-Null; Set-Content -Path $stop -Value 'killcycle' -Encoding ASCII; Write-Host ('created stop file: '+$stop) }catch{ Write-Host ('could not create stop file: '+$_.Exception.Message) }
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match $pat -and $_.ProcessId -ne $PID } | ForEach-Object {
  $found++
  Write-Host ('Stopping PID ' + $_.ProcessId + ' :: ' + $_.CommandLine)
  Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 300
  if(Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue){
    Write-Host ('  STILL ALIVE PID '+$_.ProcessId+' (access denied) - use the graceful stop file: data\steam_cycle.stop')
  }
}
if($found -eq 0){ Write-Host 'no cycle processes found' }
# Clean the supervisor bookkeeping so the NEXT start begins from scratch: the supervisor refuses
# to relaunch while a live parent holds data\steam_ui_parent.lock, and a stale done-sentinel
# (data\steam_ui_once.done) would be misread as the fresh child's exit code.
foreach($f in @('data\steam_ui_parent.lock','data\steam_ui_once.done')){
  $fp=Join-Path $PSScriptRoot $f
  if(Test-Path $fp){ Remove-Item $fp -Force -ErrorAction SilentlyContinue; Write-Host ('removed '+$f) }
}
Write-Host 'done'
