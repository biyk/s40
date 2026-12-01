# q_dump_range.ps1 (ASCII only) - dump exact line ranges of a Cyrillic script into a UTF-8-BOM file.
# WHY: the IDE file cache can show a STALE copy of a big .ps1 after edits, and the console renders
# Cyrillic as mojibake, so "read the file to verify an edit" must go through a file: this script
# reads the real bytes with Get-Content -Encoding UTF8 and writes the slice to -Out, which then reads
# back correctly. Read-only: it never modifies the target file.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File q_dump_range.ps1 -Ranges '795-890,1190-1220'
param(
  [string]$File = 'SteamOnceUI.ps1',
  [string]$Ranges = '1-40',
  [string]$Out = 'q_dump_range_out.txt'
)
$ErrorActionPreference = 'Stop'
$p = Join-Path $PSScriptRoot $File
if (-not (Test-Path -LiteralPath $p)) { throw ('missing: ' + $p) }
$t = @(Get-Content -LiteralPath $p -Encoding UTF8)
$sb = New-Object Text.StringBuilder
[void]$sb.AppendLine('TOTAL=' + $t.Count + '  file=' + $File + '  first4bytes=' + (([IO.File]::ReadAllBytes($p)[0..3] | ForEach-Object { $_.ToString('X2') }) -join ' '))
foreach ($r in ($Ranges -split ',')) {
  $a, $b = @($r -split '-')
  [void]$sb.AppendLine('===== ' + $a + '..' + $b + ' =====')
  for ($n = [int]$a; $n -le [int]$b; $n++) {
    if ($n -ge 1 -and $n -le $t.Count) { [void]$sb.AppendLine('[' + $n + '] ' + $t[$n - 1]) }
  }
}
[IO.File]::WriteAllText((Join-Path $PSScriptRoot $Out), $sb.ToString(), (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $Out + '  (' + $File + ' lines ' + $t.Count + ')')
