# q_tail_log.ps1 (ASCII only) - read-only tail of the cycle log, FileShare-safe (never blocks the writer).
param([int]$Lines = 60, [string]$Pattern = '')
$ErrorActionPreference = 'Stop'
$p = Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
if (-not (Test-Path $p)) { Write-Host ('missing: ' + $p); exit 0 }
$fs = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')
$sr = New-Object IO.StreamReader($fs, (New-Object Text.UTF8Encoding($false)))
$t = $sr.ReadToEnd()
$sr.Dispose(); $fs.Dispose()
$all = @($t -split "`r?`n")
Write-Host ('file: ' + $p + '  total lines: ' + $all.Count + '  size: ' + (Get-Item $p).Length)
$pick = $all | Select-Object -Last $Lines
if ($Pattern -ne '') { $pick = $all | Where-Object { $_ -match $Pattern } | Select-Object -Last $Lines }
foreach ($l in $pick) { Write-Host $l }
