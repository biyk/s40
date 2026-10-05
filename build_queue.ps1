param([switch]$Write)
$ErrorActionPreference = 'Stop'
$ac    = 'C:\Program Files (x86)\Steam\appcache\librarycache\assetcache.vdf'
$steam = 'C:\Program Files (x86)\Steam'
$data  = 'C:\Users\Name\Desktop\s40\data'

# assetcache.vdf is a binary KeyValues blob; appid SECTION KEYS are stored as
# null-delimited decimal strings (e.g. 0x00 "2706960" 0x00). Int fields are binary,
# so null-delimited pure-digit tokens ~= the set of appids the client has library data for (owned apps).
$bytes = [System.IO.File]::ReadAllBytes($ac)
$txt = [System.Text.Encoding]::GetEncoding(28591).GetString($bytes)
$m = [regex]::Matches($txt, "\x00(\d{1,8})\x00")

$appids = New-Object System.Collections.Generic.HashSet[int]
foreach ($x in $m) { $v = 0; if ([int]::TryParse($x.Groups[1].Value, [ref]$v)) { [void]$appids.Add($v) } }
Write-Host ('client owned appids from assetcache.vdf = ' + $appids.Count)

Write-Host '--- sanity: known-owned present? ---'
foreach ($k in @(730, 440, 2706960, 2930280, 515880, 3609170)) {
  Write-Host ('  ' + $k + ' -> ' + $appids.Contains($k))
}

$real = @($appids | Where-Object { $_ -ge 100 })
Write-Host ('appids with id>=100 (junk-filtered) = ' + $real.Count)

if (-not $Write) { Write-Host '(dry: add -Write to build steam_queue.csv)'; exit }

# exclude already played (stats dir) + skip-list + done-list
$exclude = New-Object System.Collections.Generic.HashSet[int]
$stats = Join-Path $steam 'appcache\stats'
if (Test-Path $stats) { Get-ChildItem $stats -File | ForEach-Object { $a = 0; if ([int]::TryParse(($_.BaseName -replace '[^0-9]', ''), [ref]$a)) { [void]$exclude.Add($a) } } }
foreach ($csv in @((Join-Path $data 'steam_skip_list.csv'), (Join-Path $data 'steam_done_list.csv'))) {
  if (Test-Path $csv) { Import-Csv $csv | ForEach-Object { try { [void]$exclude.Add([int]$_.appid) } catch {} } }
}
$final = @($appids | Where-Object { $_ -ge 100 -and -not $exclude.Contains($_) })
Write-Host ('after excluding played/skip/done = ' + $final.Count)

# best-effort names from the PUBLIC keyless catalog (global appid->name). Tolerant: if offline, names stay blank.
$nameMap = @{}
try {
  $r = Invoke-WebRequest 'https://api.steampowered.com/ISteamApps/GetAppList/v2/' -UseBasicParsing -TimeoutSec 30
  $j = $r.Content | ConvertFrom-Json
  foreach ($a in $j.applist.apps) { try { $id = [int]$a.appid; if ($appids.Contains($id)) { $nameMap[$id] = [string]$a.name } } catch {} }
  Write-Host ('names resolved from public applist = ' + $nameMap.Count)
} catch {
  Write-Host ('applist fetch failed (names left blank): ' + $_.Exception.Message)
}

$rows = $final | Sort-Object { [int]$_ } | ForEach-Object { [pscustomobject]@{ appid = $_; name = $(if ($nameMap.ContainsKey($_)) { $nameMap[$_] } else { '' }) } }
$qf = Join-Path $data 'steam_queue.csv'
$rows | Export-Csv $qf -NoTypeInformation -Encoding utf8
Write-Host ('WROTE queue rows=' + $rows.Count + ' -> ' + $qf)
Write-Host '--- first 10 ---'
$rows | Select-Object -First 10 | ForEach-Object { Write-Host ('  ' + $_.appid + '  ' + $_.name) }
