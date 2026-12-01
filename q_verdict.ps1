param([string]$Pattern = '2438150', [int]$Last = 8)
$ErrorActionPreference = 'Stop'
$cfg = Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot 'steam_config.json') | ConvertFrom-Json
$root = $cfg.steam_root
$p = Join-Path $root 'logs\content_log.txt'
Write-Host ('log: ' + $p + '  exists=' + (Test-Path $p))
if (-not (Test-Path $p)) { exit 0 }
$fs = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')
$sr = New-Object IO.StreamReader($fs, (New-Object Text.UTF8Encoding($false)))
$t = $sr.ReadToEnd(); $sr.Dispose(); $fs.Dispose()
$all = @($t -split "`r?`n")
Write-Host ('total lines: ' + $all.Count)
$pick = @()
for ($i = 0; $i -lt $all.Count; $i++) {
  if ($all[$i] -match $Pattern -and $all[$i] -match 'Corrupt|removed from schedule|commit failed|File commit') {
    $pick += (($i + 1).ToString() + ': ' + $all[$i])
  }
}
foreach ($l in ($pick | Select-Object -Last $Last)) { Write-Host $l }
Write-Host ('matched: ' + $pick.Count)
