# q_steam_logs.ps1 (ASCII only) - what does the Steam client itself log when a library page opens?
# Read-only probe: scans the Steam logs for lines matching ';' separated patterns and writes them
# to a UTF-8 file, so the install step can pick a reliable "which appid is on screen" signal.
param([string]$Pat = 'appid;URL;ExecuteSteamURL;ShowPage', [int]$N = 45, [string]$Out = '_diag_steamlogs.txt')
$ErrorActionPreference = 'Continue'
$root = 'C:\Program Files (x86)\Steam\logs'
$pats = @($Pat -split ';')
$dst = Join-Path $PSScriptRoot $Out
$sb = New-Object System.Text.StringBuilder
foreach ($f in @('console_log.txt', 'content_log.txt', 'html5_log.txt', 'library_log.txt')) {
  $p = Join-Path $root $f
  [void]$sb.AppendLine('===== ' + $p + '  exists=' + (Test-Path $p))
  if (-not (Test-Path $p)) { continue }
  $fs = [System.IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')
  try {
    $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::GetEncoding('ISO-8859-1'))
    $all = New-Object System.Collections.Generic.List[string]
    while (-not $sr.EndOfStream) { $all.Add($sr.ReadLine()) }
    $sr.Dispose()
  } finally { $fs.Dispose() }
  $hits = New-Object System.Collections.Generic.List[string]
  foreach ($l in $all) {
    foreach ($x in $pats) { if ($x -ne '' -and $l -match $x) { $hits.Add($l); break } }
  }
  [void]$sb.AppendLine('  lines: ' + $all.Count + '; matched: ' + $hits.Count)
  foreach ($h in @($hits | Select-Object -Last $N)) { [void]$sb.AppendLine('  ' + $h) }
}
[System.IO.File]::WriteAllText($dst, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
Write-Host ('written -> ' + $dst)
