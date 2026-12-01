# q_span.ps1 (ASCII only) - inspect the log between two clock markers without loading it twice.
param([string]$From = '12:33:0', [string]$To = '17:5', [switch]$Head)
$ErrorActionPreference = 'Stop'
$p = Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
$fs = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')
$sr = New-Object IO.StreamReader($fs, (New-Object Text.UTF8Encoding($false)))
$t = $sr.ReadToEnd(); $sr.Dispose(); $fs.Dispose()
$all = @($t -split "`r?`n")
$rows = New-Object System.Collections.Generic.List[string]
$rows.Add('total=' + $all.Count)
$idx = @()
for ($i = 0; $i -lt $all.Count; $i++) {
  if ($all[$i] -notmatch '^\d{4}-\d\d-\d\d ') { continue }
  $ts = $all[$i].Substring(0, 19)
  if ($ts -ge ('2026-10-23 ' + $From) -and $ts -lt ('2026-10-23 ' + $To)) { $idx += $i }
}
$rows.Add('lines in window [' + $From + ' .. ' + $To + ') = ' + $idx.Count)
if ($idx.Count -gt 0) {
  $rows.Add('first idx=' + $idx[0] + ' last idx=' + $idx[-1])
  $rows.Add('--- first 25 lines of window ---')
  foreach ($i in ($idx | Select-Object -First 25)) { $rows.Add('' + $i + ' | ' + $all[$i]) }
  $rows.Add('--- distinct message shapes (normalized, top 20 by count) ---')
  $hist = @{}
  foreach ($i in $idx) {
    $s = $all[$i]
    if ($s -match '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\s*(.*)$') { $s = $matches[1] }
    $s = ($s -replace '\d+', 'N')
    $s = $s.Substring(0, [Math]::Min(90, $s.Length))
    if ($hist.ContainsKey($s)) { $hist[$s] = $hist[$s] + 1 } else { $hist[$s] = 1 }
  }
  foreach ($kv in ($hist.GetEnumerator() | Sort-Object -Property Value -Descending | Select-Object -First 20)) {
    $rows.Add('' + $kv.Value + ' x ' + $kv.Key)
  }
}
$dst = Join-Path $PSScriptRoot '_diag_span.txt'
[IO.File]::WriteAllLines($dst, $rows, (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $dst)
