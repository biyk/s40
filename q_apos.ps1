# q_apos.ps1 (ASCII only) - lists every single-quote occurrence inside the $S40BuildTag line so the
# string can be made parse-safe (a single-quoted PowerShell string ends at the FIRST inner quote).
param([string]$Pattern = 'S40BuildTag=', [string]$Out = '_diag_apos.txt')
$src = Join-Path $PSScriptRoot 'SteamOnceUI.ps1'
$lines = [IO.File]::ReadAllLines($src, [Text.Encoding]::UTF8)
$sb = New-Object Text.StringBuilder
for ($i = 0; $i -lt $lines.Count; $i++) {
  $l = $lines[$i]
  if ($l -notmatch $Pattern) { continue }
  [void]$sb.AppendLine('line ' + ($i + 1) + ' len=' + $l.Length + ' quotes=' + ([regex]::Matches($l, "'").Count))
  foreach ($m in [regex]::Matches($l, ".{0,45}'.{0,45}")) {
    [void]$sb.AppendLine('   ...' + $m.Value.Replace("`t", ' ') + '...')
  }
}
$dst = Join-Path $PSScriptRoot $Out
[IO.File]::WriteAllText($dst, $sb.ToString(), (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $dst)
