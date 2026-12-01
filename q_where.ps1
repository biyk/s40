param([string]$Pat = 'function Start-InstallByClick', [string]$Out = '_diag_where.txt')
$lines = [IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'SteamOnceUI.ps1'), [Text.Encoding]::UTF8)
$rows = New-Object System.Collections.Generic.List[string]
$rows.Add('TOTAL=' + $lines.Count)
foreach ($p in ($Pat -split ';')) {
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match $p) { $rows.Add([string]($i + 1) + ' ' + $lines[$i].Trim()) }
  }
}
[IO.File]::WriteAllLines((Join-Path $PSScriptRoot $Out), $rows, (New-Object Text.UTF8Encoding($true)))
Write-Output ('wrote ' + $Out + '  total=' + $lines.Count)
