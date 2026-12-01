$log='C:\Users\Public\steam_agent_log.txt'
function Log($m){ "$((Get-Date -Format s))  $m"|Out-File $log -Append -Encoding utf8; Write-Host $m }
Log '=== INSTALL ATTEMPT appid=3609170 (game **) — ROOT CAUSE ==='
Log 'UI: install dialog size=0 B; after Install -> "Oshibka zagruzki" (download error), reproducible (retry same).'
Log 'content_log.txt every attempt: "AppID 3609170 update canceled : Failed building depot dependency (Invalid content configuration)"'
Log 'and: "scheduler finished : removed from schedule (result Invalid content configuration, state 0x202)"'
Log 'Fails at Reconfiguring step BEFORE any bytes download. Not network/disk/permissions (40 GB free).'
Log 'Meaning: app install-script references a depot dependency that is missing/invalid on Steam CDN (Service Closure app, content pulled).'
Log 'Conclusion: game ** is uninstallable client-side; cycle cannot run on it. Need a different installable game.'
