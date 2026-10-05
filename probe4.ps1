$h = 'C:\Program Files (x86)\Steam\appcache\httpcache'
if (-not (Test-Path $h)) { Write-Host 'httpcache MISSING'; exit }
Write-Host 'httpcache subdirs:'
Get-ChildItem $h -Directory -ErrorAction SilentlyContinue | ForEach-Object {
  $c = @([System.IO.Directory]::GetFiles($_.FullName)).Count
  Write-Host ('  ' + $_.Name + '  files=' + $c)
}
$all = @([System.IO.Directory]::GetFiles($h, '*', [System.IO.SearchOption]::AllDirectories))
Write-Host ('TOTAL files under httpcache = ' + $all.Count)

if ($all.Count -gt 0) {
  $f = $all[0]
  Write-Host ('sample file: ' + $f)
  $bytes = [System.IO.File]::ReadAllBytes($f)
  $txt = [System.Text.Encoding]::ASCII.GetString($bytes)
  $printable = ($txt -replace '[^\x20-\x7E]', '.')
  Write-Host ('  head(300): ' + $printable.Substring(0, [Math]::Min(300, $printable.Length)))
  $m = [regex]::Match($txt, 'appid[^0-9]{0,4}(\d{3,8})')
  Write-Host ('  first appid-ish: ' + $m.Value)
}
