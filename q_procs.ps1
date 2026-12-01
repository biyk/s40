# q_procs.ps1 (ASCII only) - short read-only probe: who of the cycle is running right now.
$ErrorActionPreference='SilentlyContinue'
$pat='SteamCycle.ps1|SteamCycleForever.ps1|SteamOnceUI.ps1|run_ui.ps1'
$rows=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match $pat })
Write-Host ('cycle powershell processes: '+$rows.Count)
foreach($r in $rows){
  $il='?'
  try{ $idn=[Security.Principal.WindowsIdentity]::GetCurrent(); $il=(New-Object Security.Principal.WindowsPrincipal($idn)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }catch{}
  $elev='Medium/self'
  if($r.CommandLine -match '-AlreadyElevated'){ $elev='ELEVATED-CHILD' }
  Write-Host ('  pid='+$r.ProcessId+' parent='+$r.ParentProcessId+' ['+$elev+'] start='+$r.CreationDate)
  Write-Host ('     cmd: '+$r.CommandLine)
}
$lock=Join-Path $PSScriptRoot 'data\steam_ui_parent.lock'
if(Test-Path $lock){
  $s=''
  try{ $fs=[IO.File]::Open($lock,'Open','Read','ReadWrite'); $sr=New-Object IO.StreamReader($fs); $s=$sr.ReadToEnd(); $sr.Dispose(); $fs.Dispose() }catch{ $s='<unreadable: '+$_.Exception.Message+'>' }
  Write-Host ('lock content: "'+$s+'"')
  if($s -match '^\s*(\d+)'){ $hp=[int]$Matches[1]; $alive=[bool](Get-Process -Id $hp -ErrorAction SilentlyContinue); Write-Host ('  holder pid='+$hp+' alive='+$alive) }
  $mm=[regex]::Matches($s,'child=(\d+)'); if($mm.Count -gt 0){ $cp=[int]$mm[$mm.Count-1].Groups[1].Value; Write-Host ('  child pid='+$cp+' alive='+([bool](Get-Process -Id $cp -ErrorAction SilentlyContinue))) }
}else{ Write-Host 'lock: absent' }
$done=Join-Path $PSScriptRoot 'data\steam_ui_once.done'
if(Test-Path $done){ Write-Host ('done sentinel: "'+(Get-Content $done -Raw)+'"') } else { Write-Host 'done sentinel: absent' }
$stop=Join-Path $PSScriptRoot 'data\steam_cycle.stop'
Write-Host ('stop file: '+(Test-Path $stop))
