# q_grep_log.ps1 (ASCII only) - regex scan of the cycle log into a UTF-8 file.
# Needed because the shell wrapper eats quotes/spaces in inline -Command, and the built-in
# Grep tool refuses this 37 MB gitignored file. Patterns are passed as one string with ';'
# separators so no spaces are required on the command line.
param([string]$Pat = 'FAIL', [int]$N = 200, [string]$Out = '_diag_grep.txt')
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
$pats = @($Pat -split ';')
$fs = [System.IO.File]::Open($src, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
$sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
$hits = New-Object System.Collections.Generic.List[string]
while (-not $sr.EndOfStream) {
  $l = $sr.ReadLine()
  if ($l -eq '') { continue }
  foreach ($p in $pats) { if ($p -ne '' -and $l -match $p) { $hits.Add($l); break } }
}
$sr.Dispose(); $fs.Dispose()
$tail = @($hits | Select-Object -Last $N)
$dst = Join-Path $PSScriptRoot $Out
[System.IO.File]::WriteAllLines($dst, $tail, (New-Object System.Text.UTF8Encoding($true)))
Write-Host ('hits: ' + $hits.Count + '; written: ' + $tail.Count + ' -> ' + $dst)
