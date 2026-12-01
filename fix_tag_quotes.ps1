# fix_tag_quotes.ps1 (ASCII only)
# The $S40BuildTag line is ONE single-quoted PowerShell string. Any apostrophe inside it ENDS the
# string, so the parser dies with an error like: Unexpected token 'scheduler' in the expression
# (this is exactly what happened on 23.10 when the -3 tag quoted 'No Error' / 'Corrupt disk').
# This script rewrites ONLY the interior of that one line: inner apostrophes become double quotes
# (harmless literal characters inside a single-quoted string). The opening and closing delimiters,
# every other line and the UTF-8 BOM are preserved byte for byte.
$src = Join-Path $PSScriptRoot 'SteamOnceUI.ps1'
$bytes = [IO.File]::ReadAllBytes($src)
$hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
$text = [Text.Encoding]::UTF8.GetString($bytes)
if ($hasBom) { $text = $text.Substring(1) }   # drop the decoded BOM character
$nl = if ($text -match "`r`n") { "`r`n" } else { "`n" }
$lines = $text -split "`r?`n"
$fixed = 0
for ($i = 0; $i -lt $lines.Count; $i++) {
  $l = $lines[$i]
  $m = [regex]::Match($l, "^(\`$S40BuildTag=')(.*)('\s*)$")
  if (-not $m.Success) { continue }
  $body = $m.Groups[2].Value
  $inner = ([regex]::Matches($body, "'").Count)
  if ($inner -eq 0) { continue }
  $lines[$i] = $m.Groups[1].Value + ($body -replace "'", '"') + $m.Groups[3].Value
  $fixed++
  Write-Host ('line ' + ($i + 1) + ': replaced ' + $inner + ' inner apostrophe(s) with double quotes')
}
if ($fixed -eq 0) { Write-Host 'nothing to fix (no single-quoted $S40BuildTag line with inner apostrophes)'; exit 0 }
$out = ($lines -join $nl)
$enc = New-Object Text.UTF8Encoding($hasBom)
[IO.File]::WriteAllText($src, $out, $enc)
Write-Host ('wrote ' + $src + '  BOM=' + $(if ($hasBom) { 'kept' } else { 'none' }))
