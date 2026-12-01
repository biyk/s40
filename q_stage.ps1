# q_stage.ps1 (ASCII only) - read-only: how deep do Steam's staged files live and how fresh are
# their mtimes? Decides what Test-DownloadActive must look at to tell "downloading now" from
# "450 MB leftover of an aborted commit".
param([int]$AppId = 2438150, [int]$Depth = 3)
$ErrorActionPreference = 'Continue'
$root = 'C:\Program Files (x86)\Steam\steamapps\downloading'
$rows = New-Object System.Collections.Generic.List[string]
$rows.Add('now = ' + (Get-Date))
$rows.Add('downloading top-level dirs: ' + ((@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue) | ForEach-Object { $_.Name + '@' + $_.LastWriteTime }) -join ' | '))
$d = Join-Path $root ([string]$AppId)
if (-not (Test-Path -LiteralPath $d)) { $rows.Add('no staging dir: ' + $d) }
else {
  $rows.Add('dir mtime = ' + (Get-Item -LiteralPath $d -Force).LastWriteTime)
  $i = 0
  foreach ($e in @(Get-ChildItem -LiteralPath $d -Force -Recurse -ErrorAction SilentlyContinue)) {
    $i++
    if ($i -gt 40) { $rows.Add('  ... truncated'); break }
    $rel = $e.FullName.Substring($d.Length)
    $k = 'DIR  '; $len = ''
    if (-not $e.PSIsContainer) { $k = 'FILE '; $len = ' bytes=' + $e.Length }
    $rows.Add('  ' + $k + ' depth=' + ((($rel -split '\\').Count - 1)) + ' mtime=' + $e.LastWriteTime + $len + '  ' + $rel)
  }
}
$dst = Join-Path $PSScriptRoot '_diag_stage.txt'
[IO.File]::WriteAllLines($dst, $rows, (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $dst)
