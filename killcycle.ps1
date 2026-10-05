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
Write-Host 'done'
