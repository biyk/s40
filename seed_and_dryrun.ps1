$skip = 'C:\Users\Public\steam_skip_list.csv'
$logroot = 'C:\Program Files (x86)\Steam\logs'

# 1) seed the memory file with the already-known problem game
if (-not (Test-Path $skip)) {
  'appid,name,reason,first_seen,times_seen' | Out-File $skip -Encoding utf8
}
$rows = @(Import-Csv $skip)
if (-not ($rows | Where-Object { $_.appid -eq '3609170' })) {
  [pscustomobject]@{
    appid      = '3609170'
    name       = '**'
    reason     = 'Invalid content configuration / Service Closure (depot 0 B, uninstallable)'
    first_seen = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    times_seen = '1'
  } | Export-Csv $skip -NoTypeInformation -Append -Encoding utf8
  Write-Host 'SEEDED 3609170 into skip list.'
} else {
  Write-Host '3609170 already present.'
}

# 2) show which appids are currently flagged as errors in content_log.txt (detector sanity check)
Write-Host ''
Write-Host '--- download-error appids in content_log.txt (last 400 lines) ---'
$t = Get-Content (Join-Path $logroot 'content_log.txt') -ErrorAction SilentlyContinue
if ($t) {
  $bad = @{}
  foreach ($ln in ($t | Select-Object -Last 400)) {
    if ($ln -match 'AppID (\d+)') {
      $id = $matches[1]
      if ($ln -match 'Invalid content configuration|Failed building depot dependency|update canceled|is not downloadable|Disk write failure') {
        $bad[$id] = 1
      }
    }
  }
  if ($bad.Count) { $bad.Keys | ForEach-Object { Write-Host ('  appid ' + $_ + ' -> ERROR signature present') } }
  else { Write-Host '  (no active errors in log tail)' }
}

Write-Host ''
Write-Host '--- skip list file now ---'
Get-Content $skip

Write-Host ''
Write-Host '--- DRY RUN SteamCycle.ps1 (shows decisions, downloads nothing) ---'
& powershell -NoProfile -ExecutionPolicy Bypass -File 'C:\Users\Name\Desktop\s40\SteamCycle.ps1' -DryRun
