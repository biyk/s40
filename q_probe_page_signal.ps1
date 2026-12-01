# q_probe_page_signal.ps1 (ASCII only) - read-only probe for the install-step redesign.
# (1) real pixel size of the reference screenshots (coordinates in the cycle are screen 1:1);
# (2) does the Steam client log WHICH library/store page is on screen (console_log, config.vdf)?
$ErrorActionPreference = 'Continue'
$root = 'C:\Program Files (x86)\Steam'
$dst = Join-Path $PSScriptRoot '_diag_pagesignal.txt'
$sb = New-Object System.Text.StringBuilder

[void]$sb.AppendLine('===== shot sizes (screen is 1918x946 per AGENTS.md) =====')
Add-Type -AssemblyName System.Drawing
foreach ($f in @('data\shots\20261022_090933_R2P1_FAIL.png', 'data\shots\20261022_091417_ABORT.png', 'data\shots\20261023_062959_STRAY.png', 'data\shots\20261022_150359_R3P1_FAIL.png')) {
  $p = Join-Path $PSScriptRoot $f
  if (Test-Path $p) { $b = New-Object System.Drawing.Bitmap $p; [void]$sb.AppendLine('  ' + $f + ' = ' + $b.Width + 'x' + $b.Height); $b.Dispose() }
  else { [void]$sb.AppendLine('  ' + $f + ' MISSING') }
}
$rc = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
[void]$sb.AppendLine('  primary screen = ' + $rc.Width + 'x' + $rc.Height)

[void]$sb.AppendLine('===== console_log: any page/url navigation lines? =====')
$cl = Join-Path $root 'logs\console_log.txt'
if (Test-Path $cl) {
  $fs = [System.IO.File]::Open($cl, 'Open', 'Read', 'ReadWrite')
  $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::GetEncoding('ISO-8859-1'))
  $all = New-Object System.Collections.Generic.List[string]
  while (-not $sr.EndOfStream) { $all.Add($sr.ReadLine()) }
  $sr.Dispose(); $fs.Dispose()
  foreach ($pat in @('steampowered', 'Page URL', 'ShowPage', 'library', 'Browser')) {
    $h = @($all | Where-Object { $_ -match $pat } | Select-Object -Last 6)
    [void]$sb.AppendLine('  --- pattern ' + $pat + ' (hits ' + @($all | Where-Object { $_ -match $pat }).Count + ')')
    foreach ($x in $h) { [void]$sb.AppendLine('      ' + $x) }
  }
}
[void]$sb.AppendLine('===== config.vdf / localconfig.vdf: last-opened app markers =====')
foreach ($vf in @('config\config.vdf', 'steamapps\libraryfolder.vdf')) {
  $p = Join-Path $root $vf
  if (-not (Test-Path $p)) { [void]$sb.AppendLine('  ' + $vf + ' missing'); continue }
  $t = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
  foreach ($kw in @('LastOpened', 'lastopen', 'CurrentApp', 'Html5', 'overlay') ) {
    foreach ($m in [regex]::Matches($t, '(?i)[\w"]{0,20}' + $kw + '[\w"]{0,20}')) { [void]$sb.AppendLine('  ' + $vf + ' ~ ' + $m.Value) }
  }
}
$lc = Join-Path $root 'userdata\82736092\config\localconfig.vdf'
[void]$sb.AppendLine('  localconfig exists=' + (Test-Path $lc))
[System.IO.File]::WriteAllText($dst, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
Write-Host ('written -> ' + $dst)
