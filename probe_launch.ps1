# probe_launch.ps1 -- tail of content_log launch-related lines + what Steam shows right now
param([int]$N=40)
$cl='C:\Program Files (x86)\Steam\logs\content_log.txt'
$fs=[System.IO.File]::Open($cl,'Open','Read','ReadWrite')
try{
  $len=$fs.Length; $from=[Math]::Max(0,$len-200000); [void]$fs.Seek($from,'Begin')
  $sr=New-Object System.IO.StreamReader($fs); $t=$sr.ReadToEnd(); $sr.Dispose()
} finally { $fs.Dispose() }
$lines=$t -split "`r?`n"
Write-Output '--- content_log: AppID 2238290 / Failed running / launch lines (last ones) ---'
$sel=@($lines | Where-Object { $_ -match '2238290|Failed running|rror|aunch' } | Select-Object -Last $N)
foreach($l in $sel){ Write-Output ('  '+$l) }
Write-Output '--- processes under steamapps\common ---'
foreach($p in (Get-Process -ErrorAction SilentlyContinue)){
  try{ if($p.Path -and $p.Path.StartsWith('C:\Program Files (x86)\Steam\steamapps\common',[StringComparison]::OrdinalIgnoreCase)){ Write-Output ('  pid='+$p.Id+' '+$p.ProcessName+' '+$p.Path) } }catch{ Write-Output ('  pid='+$p.Id+' '+$p.ProcessName+' (path hidden: '+$_.Exception.Message+')') } }
Write-Output '--- launch dir listing ---'
$d='C:\Program Files (x86)\Steam\steamapps\common\150floorsDemo_v2.2.3_Windows'
foreach($f in (Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue)){
  Write-Output ('  '+$(if($f.PSIsContainer){'DIR '}else{'FILE'})+' '+$f.Name+' | attrs='+$f.Attributes) }
