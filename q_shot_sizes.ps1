# q_shot_sizes.ps1 (ASCII only) - group screenshots by pixel size over time.
# Why: every coordinate in SteamOnceUI.ps1 (install button, funnel, first game row, dialog rect)
# is calibrated for ONE resolution. If the VM guest ever drops to 800x600 (typical when the
# Hyper-V/RDP console detaches), every pixel click silently misses. This probe finds out whether
# that actually happened and when, straight from the archived shots.
param([string]$Since = '20261020', [string]$Out = '_diag_shotsizes.txt')
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Drawing
$dir = Join-Path $PSScriptRoot 'data\shots'
$rows = New-Object System.Collections.Generic.List[string]
$prev = ''
foreach ($f in (Get-ChildItem $dir -Filter '*.png' | Where-Object { $_.Name -ge ($Since + '_') } | Sort-Object Name)) {
  try {
    $b = New-Object System.Drawing.Bitmap $f.FullName
    $sz = [string]$b.Width + 'x' + [string]$b.Height
    $b.Dispose()
  } catch { $sz = 'ERR' }
  if ($sz -ne $prev) { $rows.Add($f.Name + '  ' + $sz); $prev = $sz }
}
$dst = Join-Path $PSScriptRoot $Out
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('size changes over time (only the line where the size CHANGES is printed), from ' + $Since)
foreach ($r in $rows) { [void]$sb.AppendLine('  ' + $r) }
[System.IO.File]::WriteAllText($dst, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
Write-Host ('changes: ' + $rows.Count + ' -> ' + $dst)
