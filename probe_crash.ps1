# probe_crash.ps1 (ASCII only) - who/what killed Steam? Lists steam processes and the last
# Application-log entries mentioning Steam / crash dialogs in the given window of minutes.
param([int]$Minutes = 60)
'=== steam-ish processes ==='
$p = Get-Process | Where-Object { $_.ProcessName -match 'steam|GameOverlay' }
if(-not $p){ '  (none)' }
$p | ForEach-Object { '  pid=' + $_.Id + ' ' + $_.ProcessName + ' start=' + $_.StartTime }
'=== Application log, last ' + $Minutes + ' min, Steam/crash related ==='
$since = (Get-Date).AddMinutes(-$Minutes)
try {
  Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = $since } -ErrorAction Stop |
    Where-Object { $_.Message -match 'steam|WerKernel|\.exe' -and ($_.ProviderName -match 'Application Error|Windows Error Reporting|Application Hang|.NET Runtime') } |
    Select-Object -First 12 |
    ForEach-Object {
      '--- ' + $_.TimeCreated + ' [' + $_.ProviderName + '] id=' + $_.Id
      ($_.Message -split "`r?`n" | Select-Object -First 4 | ForEach-Object { '    ' + $_ }) -join "`r`n"
    }
} catch { '  no events / ' + $_.Exception.Message }
'=== steam logs mtime ==='
foreach($f in 'C:\Program Files (x86)\Steam\logs\content_log.txt','C:\Program Files (x86)\Steam\logs\launcher_log.txt','C:\Program Files (x86)\Steam\logs\clientcontent_log.txt'){
  if(Test-Path $f){ '  ' + (Get-Item $f).LastWriteTime + '  ' + $f } else { '  missing: ' + $f }
}
