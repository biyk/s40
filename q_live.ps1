$ErrorActionPreference = 'Continue'
$rows = New-Object System.Collections.Generic.List[string]
$rows.Add('NOW=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$li = Get-Item (Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt')
$rows.Add('log last write=' + $li.LastWriteTime + '  size=' + $li.Length)
$stop = Join-Path $PSScriptRoot 'data\steam_cycle.stop'
$rows.Add('stop file=' + (Test-Path $stop))
if (Test-Path $stop) { $rows.Add('stop file content=' + ([IO.File]::ReadAllText($stop))) }
foreach ($p in (Get-CimInstance Win32_Process | Where-Object { $_.Name -match 'powershell|steam\.exe|Steam\.exe' })) {
  $cl = [string]$p.CommandLine
  if ($cl.Length -gt 170) { $cl = $cl.Substring(0, 170) }
  $rows.Add('' + $p.ProcessId + ' ' + $p.Name + ' start=' + $p.CreationDate + ' session=' + $p.SessionId + ' :: ' + $cl)
}
$dst = Join-Path $PSScriptRoot '_diag_live.txt'
[IO.File]::WriteAllLines($dst, $rows, (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $dst)
