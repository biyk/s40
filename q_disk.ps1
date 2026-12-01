# q_disk.ps1 (ASCII only) - read-only evidence pack for the Steam "File commit failed (Corrupt disk)"
# error seen 23.10 19:57:23 on appid 2438150: is the disk really sick, or is it one locked/zero file?
param([int]$AppId = 2438150, [string]$InstallDirName = 'A Void Hope Demo')
$ErrorActionPreference = 'Continue'
$root = 'C:\Program Files (x86)\Steam\steamapps'
$rows = New-Object System.Collections.Generic.List[string]
$acf = Join-Path $root ('appmanifest_' + $AppId + '.acf')
if (Test-Path $acf) {
  $c = [IO.File]::ReadAllText($acf, [Text.Encoding]::UTF8)
  foreach ($k in @('StateFlags', 'InstallationSize', 'SizeOnDisk', 'installdir', 'name')) {
    $m = [regex]::Match($c, '"' + $k + '"\s+"([^"]*)"')
    $rows.Add('acf ' + $k + ' = ' + $m.Groups[1].Value)
  }
  $rows.Add('acf mtime=' + (Get-Item $acf).LastWriteTime)
}
$dl = Join-Path $root ('downloading\' + $AppId)
if (Test-Path $dl) {
  $f = @(Get-ChildItem $dl -Recurse -File -ErrorAction SilentlyContinue)
  $rows.Add('staging dir EXISTS: files=' + $f.Count + ' bytes=' + (($f | Measure-Object -Property Length -Sum).Sum))
} else { $rows.Add('staging dir absent: ' + $dl) }
$idir = Join-Path $root ('common\' + $InstallDirName)
$rows.Add('install dir exists=' + (Test-Path $idir) + '  ' + $idir)
if (Test-Path $idir) {
  $f = @(Get-ChildItem $idir -Recurse -File -ErrorAction SilentlyContinue)
  $rows.Add('install dir files=' + $f.Count + ' bytes=' + (($f | Measure-Object -Property Length -Sum).Sum))
  $zero = @($f | Where-Object { $_.Length -eq 0 })
  $rows.Add('ZERO-LENGTH files=' + $zero.Count)
  foreach ($z in ($zero | Select-Object -First 12)) { $rows.Add('   zero: ' + $z.FullName.Substring($idir.Length) + '  mtime=' + $z.LastWriteTime) }
  $bad = Join-Path $idir 'AVoidHope_Data\Managed\Assembly-CSharp-firstpass.dll'
  $rows.Add('the file Steam could not move in: exists=' + (Test-Path $bad))
  if (Test-Path $bad) {
    $bi = Get-Item $bad -Force
    $rows.Add('   size=' + $bi.Length + ' mtime=' + $bi.LastWriteTime + ' attrs=' + $bi.Attributes)
    try {
      $fs = [IO.File]::Open($bad, 'Open', 'ReadWrite', 'None'); $fs.Dispose()
      $rows.Add('   OPEN ReadWrite OK  -> file is not locked and not a bad sector on THIS file')
    } catch { $rows.Add('   OPEN FAILED: ' + $_.Exception.Message) }
  }
}
$rows.Add('--- volume / drive health ---')
try {
  foreach ($v in (Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })) {
    $rows.Add('volume ' + $v.DriveLetter + ' health=' + $v.HealthStatus + ' state=' + $v.OperationalStatus + ' freeGB=' + [Math]::Round($v.SizeRemaining / 1GB, 1))
  }
} catch { $rows.Add('Get-Volume failed: ' + $_.Exception.Message) }
try {
  foreach ($d in (Get-PhysicalDisk -ErrorAction SilentlyContinue)) { $rows.Add('phydisk ' + $d.FriendlyName + ' health=' + $d.HealthStatus + ' operational=' + $d.OperationalStatus) }
} catch { $rows.Add('Get-PhysicalDisk failed: ' + $_.Exception.Message) }
$rows.Add('--- System log: disk / Ntfs / volsnap / storahc errors (last 14 days) ---')
try {
  $since = (Get-Date).AddDays(-14)
  $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = $since; Level = 1, 2, 3 } -ErrorAction SilentlyContinue |
    Where-Object { $_.ProviderName -match 'disk|Ntfs|volsnap|storahc|storprop|iaStor|amdahci|WHEE' })
  $rows.Add('count=' + $ev.Count)
  foreach ($e in ($ev | Select-Object -First 15)) { $rows.Add('  ' + $e.TimeCreated + ' [' + $e.ProviderName + '] id=' + $e.Id + ' ' + ($e.Message -split "`r?`n")[0]) }
} catch { $rows.Add('Get-WinEvent failed: ' + $_.Exception.Message) }
$dst = Join-Path $PSScriptRoot '_diag_disk.txt'
[IO.File]::WriteAllLines($dst, $rows, (New-Object Text.UTF8Encoding($true)))
Write-Host ('wrote ' + $dst)
