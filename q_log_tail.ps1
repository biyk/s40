# q_log_tail.ps1 (ASCII only) - dump the last N non-empty lines of the cycle log into a UTF-8
# file so the agent can READ real Cyrillic text (console through the shell wrapper mangles it).
# Opens FileShare=ReadWrite: a reader must never block the running cycle writer (AGENTS.md p.14).
param([int]$N = 300, [string]$Out = '_diag_tail.txt', [string]$Match = '')
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
$lines = @()
for ($t = 1; $t -le 5 -and $lines.Count -eq 0; $t++) {
  try {
    $fs = [System.IO.File]::Open($src, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
      $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
      $lines = @($sr.ReadToEnd() -split "`r?`n"); $sr.Dispose()
    } finally { $fs.Dispose() }
  } catch { Start-Sleep -Milliseconds 250 }
}
if ($lines.Count -eq 0) { Write-Host ('cannot read ' + $src); exit 1 }
$all = @($lines | Where-Object { $_ -ne '' })
if ($Match -ne '') { $all = @($all | Where-Object { $_ -match $Match }) }
$tail = @($all | Select-Object -Last $N)
$dst = Join-Path $PSScriptRoot $Out
[System.IO.File]::WriteAllLines($dst, $tail, (New-Object System.Text.UTF8Encoding($true)))
Write-Host ('total non-empty lines: ' + (@($lines | Where-Object { $_ -ne '' }).Count) + '; written: ' + $tail.Count + ' -> ' + $dst)
