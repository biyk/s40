@echo off
rem net35.cmd - self-elevating runner for .NET Framework 3.5 repair/install phases
rem usage: net35.cmd kill | check | repair | activate | iso
setlocal
set "PH=%~1"
if "%PH%"=="" set "PH=check"
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$p=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent()); exit ([int](-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)))"
if errorlevel 1 (
  echo Not elevated. Requesting silent elevation, an elevated window will open...
  powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','%~dp0net35_phases.ps1','-Phase','%PH%'"
  echo If no window appeared, run this file from an administrator command prompt.
  goto end
)
powershell -NoProfile -ExecutionPolicy Bypass -File net35_phases.ps1 -Phase %PH%
:end
exit /b
