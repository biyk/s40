param([string]$Ranges = '1-20', [string]$File = 'SteamOnceUI.ps1')
$src = Join-Path $PSScriptRoot $File
$lines = [IO.File]::ReadAllLines($src, [Text.Encoding]::UTF8)
$tag = ($Ranges -replace '[^0-9]', '_')
$out = Join-Path $PSScriptRoot ('_seg_' + ($File -replace '[^A-Za-z0-9]', '') + '_' + $tag + '.txt')
$rows = New-Object System.Collections.Generic.List[string]
$rows.Add('TOTAL=' + $lines.Count + '  file=' + $File)
$b = [IO.File]::ReadAllBytes($src)
$rows.Add('first4bytes=' + (($b[0..3] | ForEach-Object { '{0:X2}' -f $_ }) -join ' '))
foreach ($r in ($Ranges -split ',')) {
  $p = $r.Split('-')
  $a = [int]$p[0]
  $z = if ($p.Count -gt 1) { [int]$p[1] } else { $a }
  $rows.Add('===== ' + $a + '..' + $z + ' =====')
  for ($i = $a - 1; $i -lt [Math]::Min($z, $lines.Count); $i++) {
    $rows.Add('[' + ($i + 1) + '] ' + $lines[$i])
  }
}
[IO.File]::WriteAllLines($out, $rows, (New-Object Text.UTF8Encoding($true)))
Write-Output ('wrote ' + (Split-Path $out -Leaf) + ' total=' + $lines.Count)
