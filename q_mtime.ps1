# q_mtime.ps1 (ASCII only) - mtimes of key files + last cycle start markers in the log.
$ErrorActionPreference = 'Continue'
$rows = New-Object System.Collections.Generic.List[string]
foreach ($n in @('steam_config.json', 'SteamOnceUI.ps1', 'run_ui.ps1', 'blue_btn.ps1', 'regress.ps1')) {
  $p = Join-Path $PSScriptRoot $n
  if (Test-Path $p) { $i = Get-Item $p; $rows.Add('' + $n + '  mtime=' + $i.LastWriteTime + '  size=' + $i.Length) }
  else { $rows.Add($n + '  MISSING') }
}
$cfg = Get-Content (Join-Path $PSScriptRoot 'steam_config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$rows.Add('config screen_size = ' + ($cfg.ui.screen_size -join 'x'))
$rows.Add('config accentButton min_w line: ' + (((Get-Content (Join-Path $PSScriptRoot 'steam_config.json') -Raw -Encoding UTF8) -match 'min_w') ))
$p = Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
$fs = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')
$sr = New-Object IO.StreamReader($fs, (New-Object Text.UTF8Encoding($false)))
$t = $sr.ReadToEnd(); $sr.Dispose(); $fs.Dispose()
$all = @($t -split "`r?`n")
$rows.Add('log total lines=' + $all.Count)
foreach ($pat in @('BUILD', 'CODE BUILD', '########', 'KRUN', 'CALIB', 'WAIT-SCREEN')) {
  $m = @($all | Where-Object { $_ -match $pat } | Select-Object -Last 6)
  $rows.Add('--- pattern ' + $pat + ' last matches ---')
  foreach ($x in $m) { $rows.Add($x) }
}
$dst = Join-Path $PSScriptRoot '_diag_mtime.txt'
[IO.File]::WriteAllLines($dst, $rows, (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $dst)
