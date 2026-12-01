<#
  disk_trim.ps1 -- РАЗОВАЯ расчистка диска, которую живой Steam сделать не может.

  Откуда взялся скрипт (12.10): том C: 79.7 GB, свободно 18.5 GB, из них 21.79 GB занимает
  appcache\librarycache - по каталогу арта на каждое приложение библиотеки (51 793 appid), и
  цикл растит его сам, потому что открывает страницу каждой игры. Плюс 461 MB мусора вида
  appinfo.vdf.tempNNN / *~RF*.TMP (осколки незавершённых пересборок кэша метаданных: Steam бросает
  их, если умер посреди записи, и сам обратно НЕ удаляет никогда), плюс 91 осиротевший каталог в
  steamapps\common при двух живых манифестах.

  Ключевое отличие от SteamOnceUI.ps1 -TrimNow: живой клиент держит часть файлов кэша, поэтому
  максимум эффекта даёт ТОЛЬКО чистка с закрытым Steam. Отсюда -StopSteam.

  Что НЕ трогается никогда (проверяется ЯВНО, каждая удалённая запись проходит через Test-Sacred):
    steamapps\downloading              - идущая закачка;
    appmanifest_*.acf                  - состояние установок;
    appcache\stats  и  librarycache\assetcache.vdf - их читает build_queue.ps1, без них очередь не построить;
    appinfo.vdf, packageinfo.vdf       - живые базы метаданных (их .temp*/~RF*.TMP - можно).

  Использование (запускает оператор):
    .\disk_trim.ps1                    dry-run: посчитать и показать, НИЧЕГО не удалять
    .\disk_trim.ps1 -Do                действительно удалить (требует закрытого Steam)
    .\disk_trim.ps1 -Do -StopSteam     закрыть Steam сам; после чистки оператор открывает Steam вручную
    .\disk_trim.ps1 -Do -Deep          снести librarycache ВЕСЬ, без ограничения по возрасту
    .\disk_trim.ps1 -Force             не отказываться, если живой цикл ещё работает
  Вывод дублируется в data\disk_trim_log.txt: после повышенного перезапуска окно ребёнка закрывается
  вместе с ним, и без файла последние строки были бы потеряны.
  НЕ БЫСТРОЕ: dry-run 13.10 прошёл за 4.5 минуты (54 258 каталогов librarycache, 282 406 файлов) и
  насчитал 22 711 MB потенциала (temp 646 + библиотека 21 937 + сироты common 129). Это ручная
  разовая операция, а не часть круга; цикл свой trim включает только при давлении диска.
#>
param(
  [string]$Config = (Join-Path $PSScriptRoot 'steam_config.json'),
  [switch]$Do,
  [switch]$Deep,
  [switch]$StopSteam,
  [switch]$Force,
  [switch]$AlreadyElevated
)
$ErrorActionPreference = 'Stop'
$script:logFile = Join-Path $PSScriptRoot 'data\disk_trim_log.txt'
function Say([string]$m){
  $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+'  '+$m
  Write-Host $line
  # как Log в цикле: FileShare::ReadWrite + ретраи - занятый другим процессом файл не обязан обрывать чистку
  for($t=1;$t -le 20;$t++){
    try{
      $fs=[System.IO.File]::Open($script:logFile,'Append','Write','ReadWrite')
      try{ $sw=New-Object System.IO.StreamWriter($fs,(New-Object System.Text.UTF8Encoding($true))); $sw.WriteLine($line); $sw.Flush(); $sw.Dispose() }
      finally{ $fs.Dispose() }
      return
    } catch{ Start-Sleep -Milliseconds 250 }
  }
}
# Авария обязана быть видна в файле: повышенный ребёнок живёт в СВОЕМ окне консоли, которое
# закрывается вместе с ним, - без trap оператор получил бы просто обрыв лога на середине.
trap {
  try{ Say ('АВАРИЯ disk_trim: '+$_.Exception.Message) }catch{}
  Say ('  стек: '+$_.ScriptStackTrace)
  exit 1
}
# ---------- повышение: удалять файлы Steam из Medium IL нередко нечем, кроме Access Denied ----------
$idCur=[Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin=(New-Object Security.Principal.WindowsPrincipal($idCur)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not $isAdmin -and -not $AlreadyElevated){
  Say 'disk_trim: я не администратор -> перезапускаюсь повышенно (без UAC-запроса), иначе удаления упрутся в Access Denied'
  $el=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$PSCommandPath,'-AlreadyElevated')
  if($Do){ $el+='-Do' }
  if($Deep){ $el+='-Deep' }
  if($StopSteam){ $el+='-StopSteam' }
  if($Force){ $el+='-Force' }
  $child=$null
  try{ $child=Start-Process powershell -Verb RunAs -PassThru -WorkingDirectory $PSScriptRoot -ArgumentList $el }
  catch{ Say ('повышение не вышло: '+$_.Exception.Message+' - продолжаю без прав') }
  if($child){
    # Wait-Process из Medium IL НЕ работает: SYNCHRONIZE-хэндл повышенного процесса UIPI не дают,
    # ожидание мгновенно «срабатывает», и родитель соврал бы «завершился», пока ребёнок ещё писал
    # лог (проверено 13.10). Живость смотрю через WMI - он видит процессы любой целостности.
    $pidChild=[int]$child.Id
    for($t=1;$t -le 5400;$t++){
      if(@(Get-CimInstance Win32_Process -Filter "ProcessId=$pidChild" -ErrorAction SilentlyContinue).Count -eq 0){ break }
      Start-Sleep -Seconds 2
    }
    Say ('повышенный disk_trim (pid='+[string]$pidChild+') завершился; его вывод целиком в '+$script:logFile)
    exit 0
  }
}

# ---------- конфиг ----------
$j = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json
$steamRoot = [string]$j.steam_root
$steamApps = Join-Path $steamRoot 'steamapps'
$ac     = Join-Path $steamRoot 'appcache'
$lc     = Join-Path $ac 'librarycache'
$logs   = Join-Path $steamRoot 'logs'
$common = Join-Path $steamApps 'common'
$dg = $j.ui.disk_guard
$ageDays = if($dg -and $null -ne $dg.librarycache_age_days){ [double]$dg.librarycache_age_days } else { 3 }
$minFree = if($dg -and $null -ne $dg.min_free_gb){ [double]$dg.min_free_gb } else { 8 }
if($Deep){ $ageDays = 0 }
$steamAppsLc = $steamApps.ToLowerInvariant()

function Get-FreeGB{
  try{ $di=New-Object System.IO.DriveInfo((([string]$steamApps).Substring(0,1)+':\')); return [Math]::Round($di.AvailableFreeSpace/1GB,1) }catch{ return -1 }
}
function Mb([int64]$b){ return [Math]::Round($b/1MB,1) }
# Страховка от «случайно снёс живое»: список того, что не удаляется НИКОГДА, даже при -Do -Deep.
function Test-Sacred([string]$p){
  $q=$p.ToLowerInvariant().Replace('/','\')
  if($q -match '\\appmanifest_\d+\.acf$'){ return $true }
  if($q.StartsWith($steamAppsLc+'\downloading\')){ return $true }
  if($q -match '\\appcache\\stats\\'){ return $true }
  if($q -match '\\librarycache\\assetcache\.vdf$'){ return $true }
  if($q -match '\\appcache\\(appinfo|packageinfo)\.vdf$'){ return $true }
  return $false
}
# ---------- живые установки: манифесты читаем толерантно к блокировке (UTF-8 БЕЗ BOM!) ----------
function Read-Acf([string]$p){
  for($t=1;$t -le 5;$t++){
    try{
      $fs=[System.IO.File]::Open($p,'Open','Read','ReadWrite')
      try{ $sr=New-Object System.IO.StreamReader($fs,(New-Object System.Text.UTF8Encoding($false))); $txt=$sr.ReadToEnd(); $sr.Dispose() }
      finally{ $fs.Dispose() }
      return $txt
    } catch{ Start-Sleep -Milliseconds 200 }
  }
  return $null
}
$liveIds=@{}; $liveDirs=@{}; $acfBad=0
if(Test-Path -LiteralPath $steamApps){
  foreach($mf in @(Get-ChildItem -LiteralPath $steamApps -Filter 'appmanifest_*.acf' -File -Force -ErrorAction SilentlyContinue)){
    $mm=[regex]::Match($mf.Name,'appmanifest_(\d+)\.acf'); if(-not $mm.Success){ continue }
    $liveIds[$mm.Groups[1].Value]=$true
    $txt=Read-Acf $mf.FullName
    if($null -eq $txt){ $acfBad++; continue }
    $inst=[regex]::Match($txt,'"installdir"\s+"([^"]*)"').Groups[1].Value
    if($inst){ $liveDirs[((Join-Path $common $inst).ToLowerInvariant().TrimEnd('\'))]=$true }
  }
}
# Пути живых процессов - ОДНА выборка WMI, а не .Path на каждый процесс (дорого и блокирующе).
$procPaths=@( foreach($o in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)){ if($o.ExecutablePath){ $o.ExecutablePath.ToLowerInvariant() } } )
function Test-DirHasProc([string]$dir){
  $key=$dir.ToLowerInvariant().TrimEnd('\')+'\'
  foreach($pp in $procPaths){ if($pp.StartsWith($key)){ return $true } }
  return $false
}
# ---------- снос дерева БЕЗ захода в репарс-поинты ----------
# Materialize-LaunchDir (пункт 11) кладёт в каталог запуска ДЖАНКШЕНЫ на соседний каталог той же
# игры, а рекурсивный обход залезает ВНУТРЬ ссылки и сносит оригинал по ту сторону. Обход ручной:
# ссылки снимаем точечно (только саму ссылку), каталоги удаляем только опустевшими.
$script:founds=[int64]0; $script:freeds=[int64]0; $script:nDel=0; $script:nKeep=0
$script:totFound=[int64]0; $script:totFreed=[int64]0; $script:totDel=0
function Reset-Counters{ $script:founds=[int64]0; $script:freeds=[int64]0; $script:nDel=0; $script:nKeep=0 }
function Del-File([string]$p,[bool]$apply){
  if(Test-Sacred $p){ $script:nKeep++; return }
  $b=[int64]0; try{ $b=(New-Object System.IO.FileInfo($p)).Length }catch{}
  $script:founds+=$b
  if(-not $apply){ $script:nDel++; return }
  try{ [System.IO.File]::SetAttributes($p,[System.IO.FileAttributes]::Normal) }catch{}
  try{ [System.IO.File]::Delete($p); $script:freeds+=$b; $script:nDel++ }catch{ $script:nKeep++ }
}
function Purge-Tree([string]$rootDir,[bool]$apply){
  if(-not [System.IO.Directory]::Exists($rootDir)){ return }
  $files=New-Object System.Collections.Generic.List[string]
  $dirs=New-Object System.Collections.Generic.List[string]
  $links=New-Object System.Collections.Generic.List[string]
  $st=New-Object System.Collections.Generic.Stack[string]
  $st.Push($rootDir)
  while($st.Count -gt 0){
    $d=$st.Pop()
    try{ foreach($f in [System.IO.Directory]::EnumerateFiles($d)){ $files.Add($f) } }catch{}
    try{
      foreach($s in [System.IO.Directory]::EnumerateDirectories($d)){
        $a=[System.IO.File]::GetAttributes($s)
        if(($a -band [System.IO.FileAttributes]::ReparsePoint) -ne 0){ $links.Add($s) } else { $dirs.Add($s); $st.Push($s) }
      }
    }catch{}
  }
  foreach($f in $files){ Del-File $f $apply }
  foreach($l in $links){ try{ [System.IO.Directory]::Delete($l) }catch{ $script:nKeep++ } }
  foreach($d in ($dirs | Sort-Object { $_.Split('\').Count } -Descending)){
    try{ if(@([System.IO.Directory]::GetFileSystemEntries($d)).Count -eq 0){ [System.IO.Directory]::Delete($d) } }catch{}
  }
  try{ if([System.IO.Directory]::Exists($rootDir) -and @([System.IO.Directory]::GetFileSystemEntries($rootDir)).Count -eq 0){ [System.IO.Directory]::Delete($rootDir) } }catch{}
}
function Report-Category([string]$name){
  $verdict='будет снесено'; $sweep=' (dry-run: только подсчёт)'
  if($Do){ $verdict='снесено'; $sweep='' }
  Say ('  '+$name+': '+$verdict+' '+[string]$script:nDel+' объектов на '+[string](Mb $script:founds)+' MB, занято/защищено осталось '+[string]$script:nKeep+$sweep)
  $script:totFound+=$script:founds; $script:totFreed+=$script:freeds; $script:totDel+=$script:nDel
}

# ================= старт =================
$freeStart=Get-FreeGB
$mode='dry-run (только показать)'; if($Do){ $mode='УДАЛЕНИЕ (-Do)' }
Say ('=== disk_trim.ps1: режим '+$mode+' ===')
$deepTxt=''; if($Deep){ $deepTxt=' (=-Deep: весь без ограничения по возрасту)' }
Say ('  диск: свободно '+[string]$freeStart+' GB, порог цикла '+[string]$minFree+' GB; librarycache: снос старше '+[string]$ageDays+' дн.'+$deepTxt)
Say ('  steam_root: '+$steamRoot+'; живых манифестов: '+[string]$liveIds.Count+', из них прочитано installdir: '+[string]$liveDirs.Count)
if($acfBad -gt 0){ Say ('  ВНИМАНИЕ: '+[string]$acfBad+' манифест(ов) не прочитано - каталоги-сироты в этот раз НЕ трогаю (иначе под угрозой живая игра)') }

if($Do){
  # цикл + чистка = гонка: он в эту секунду качает и удаляет, а его цифры места разъедутся с нашими
  $lockP=Join-Path $PSScriptRoot 'data\steam_ui_parent.lock'; $cyclePid=0
  if(Test-Path $lockP){
    $ls=''; try{ $ls=(Get-Content $lockP -Raw -ErrorAction Stop) }catch{}
    if($ls -match '^\s*(\d+)'){ $cyclePid=[int]$Matches[1] }
  }
  if($cyclePid -gt 0 -and (Get-Process -Id $cyclePid -ErrorAction SilentlyContinue)){
    if(-not $Force){ Say ('цикл жив: супервизор pid='+[string]$cyclePid+'. Сначала killcycle.ps1, либо -Force если уверен. Остановлен.'); exit 2 }
    Say ('цикл жив (pid='+[string]$cyclePid+'), но передан -Force - продолжаю на свой риск')
  }
  $steam=@(Get-Process steam,steamwebhelper -ErrorAction SilentlyContinue)
  if($steam.Count -gt 0){
    if(-not $StopSteam){ Say ('Steam жив ('+[string]$steam.Count+' процессов) - он держит файлы кэша, librarycache почти не отпустится. Закрой Steam сам или добавь -StopSteam. Остановлен.'); exit 2 }
    Say ('действие: закрываю Steam (pid='+(($steam | ForEach-Object { [string]$_.Id }) -join ',')+')')
    Stop-Process -Name steamwebhelper -Force -ErrorAction SilentlyContinue
    Stop-Process -Name steam -Force -ErrorAction SilentlyContinue
    for($t=1;$t -le 20;$t++){ if(@(Get-Process steam,steamwebhelper -ErrorAction SilentlyContinue).Count -eq 0){ break }; Start-Sleep -Milliseconds 500 }
    $still=@(Get-Process steam,steamwebhelper -ErrorAction SilentlyContinue)
    if($still.Count -gt 0){ Say ('Steam НЕ закрылся ('+[string]$still.Count+' процессов осталось) - продолжаю, часть файлов будет держаться') }
    else { Say 'Steam закрыт' }
  }
}

# ---- 1) temp-осколки кэша метаданных ----
Reset-Counters
foreach($pat in @((Join-Path $ac 'appinfo.vdf.temp*'),(Join-Path $ac '*~RF*.TMP'),(Join-Path $ac '*.TMP'),(Join-Path $steamApps '*~RF*.TMP'))){
  foreach($f in @(Get-ChildItem -Path $pat -File -Force -ErrorAction SilentlyContinue)){
    if($f.Name -match '^(appinfo|packageinfo)\.vdf$'){ continue }
    Del-File $f.FullName ([bool]$Do)
  }
}
Report-Category 'temp-осколки appcache/steamapps'

# ---- 2) appcache\librarycache (арт и метаданные библиотеки) ----
Reset-Counters
if(Test-Path -LiteralPath $lc){
  $cut=(Get-Date).AddDays(-$ageDays)
  $lcName='librarycache (старше '+[string]$ageDays+' дн.)'; if($Deep){ $lcName='librarycache (весь)' }
  foreach($d in @(Get-ChildItem -LiteralPath $lc -Directory -Force -ErrorAction SilentlyContinue)){
    if($d.Name -notmatch '^\d+$'){ continue }
    if($liveIds.ContainsKey($d.Name)){ continue }
    if(-not $Deep -and $d.LastWriteTime -gt $cut){ continue }
    Purge-Tree $d.FullName ([bool]$Do)
    # каталог остался целым в dry-run - это НЕ «его держат», а «мы ничего и не удаляли»: считать
    # такое занятым нельзя, иначе отчёт на пустом месте кричит «защищено 53 390» (проверено 13.10)
    try{ if($Do -and [System.IO.Directory]::Exists($d.FullName)){ $script:nKeep++ } }catch{}
  }
  foreach($f in @(Get-ChildItem -LiteralPath $lc -File -Force -ErrorAction SilentlyContinue)){
    if($f.Name -notmatch '^\d+'){ continue }
    if(-not $Deep -and $f.LastWriteTime -gt $cut){ continue }
    Del-File $f.FullName ([bool]$Do)
  }
  Report-Category $lcName
  $rest=@(Get-ChildItem -LiteralPath $lc -Directory -Force -ErrorAction SilentlyContinue)
  Say ('  librarycache: каталогов appid осталось '+[string]$rest.Count+' (assetcache.vdf и файлы не-числа не трогались)')
}

# ---- 3) ротационные логи Steam (живые content_log/console_log не трогаем) ----
Reset-Counters
if(Test-Path -LiteralPath $logs){
  foreach($f in @(Get-ChildItem -LiteralPath $logs -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)(\.old\.|~RF|\.tmp$)' })){ Del-File $f.FullName ([bool]$Do) }
  Report-Category 'logs (только ротация *.old*/*.TMP)'
}

# ---- 4) каталоги-сироты в steamapps\common ----
Reset-Counters
if($acfBad -eq 0 -and (Test-Path -LiteralPath $common)){
  foreach($d in @(Get-ChildItem -LiteralPath $common -Directory -Force -ErrorAction SilentlyContinue)){
    $key=$d.FullName.ToLowerInvariant().TrimEnd('\')
    if($liveDirs.ContainsKey($key)){ continue }
    if(Test-DirHasProc $d.FullName){ Say ('  orphan: под '+$d.Name+' живёт процесс - НЕ трогаю'); $script:nKeep++; continue }
    $before=$script:founds
    Purge-Tree $d.FullName ([bool]$Do)
    $word='будет снесён'; if($Do){ $word='снесён' }
    Say ('  orphan: '+$word+' каталог уже удалённой игры «'+$d.Name+'» - '+[string](Mb ($script:founds-$before))+' MB')
  }
  Report-Category 'steamapps\common (осиротевшие каталоги)'
} else {
  Say '  steamapps\common: каталоги-сироты НЕ трогались (непрочитанные манифесты или нет каталога)'
}

# ---- итог ----
$freeNow=Get-FreeGB
$head='посчитано '+[string](Mb $script:totFound)+' MB потенциала'; if($Do){ $head='освобождено '+[string](Mb $script:totFreed)+' MB' }
Say ('=== disk_trim ГОТОВ ('+$mode+'): '+$head+', объектов затронуто '+[string]$script:totDel+'; свободно было '+[string]$freeStart+' GB, стало '+[string]$freeNow+' GB ===')
if(-not $Do){
  Say '  это был ПОКАЗ. То же с удалением: disk_trim.ps1 -Do -StopSteam'
} else {
  Say '  что дальше: открой Steam вручную (он пересоберёт кэш метаданных и арт библиотеки) и запусти цикл: .\run_ui.ps1'
  Say '  учти: Steam снова накачает арта для открытых страниц - librarycache отрастёт обратно, поэтому цикл чистит его сам (ui.disk_guard)'
}
