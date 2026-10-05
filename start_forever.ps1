param([switch]$Redo)
$arg = '-NoProfile','-ExecutionPolicy','Bypass','-File','C:\Users\Name\Desktop\s40\SteamCycleForever.ps1'
if ($Redo) { $arg += '-Redo' }
$p = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList $arg
Write-Host ('launched SteamCycleForever detached (hidden window), PID=' + $p.Id)
Write-Host 'it survives closing this terminal; stop via: New-Item -ItemType File -Force "C:\Users\Name\Desktop\s40\data\steam_cycle.stop"'
