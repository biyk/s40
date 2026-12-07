<#
  SteamOnceUI.ps1  -- UI-driven ONE-TIME run, AutoIt-style phase DETECTION (no per-step screenshots).

  Principles (operator-mandated):
    * Every step = VERIFY environment -> ACT -> VERIFY result. No blind timed clicks.
    * If verification fails: repair in place (re-assert foreground via Alt-tap + restore/maximize,
      re-navigate, re-apply filter, re-click). The window can lose focus, overlays can appear,
      timings can drift - the flow must self-correct.
    * If the pass cannot be recovered: KILL + RELAUNCH Steam, remove leftover/partial installs
      (clean slate) and retry the whole pass from STEP 1 (ui.max_pass_attempts times).
      Starting fresh is preferred over patching a corrupted sequence.
    * BROKEN LAUNCH PATH (ui.launch_repair): Steam launches <manifest installdir>\<appinfo exe> and
      either part can lie. Verified cases: appid 3071220 wants '...\10<JP> steam <JP>.exe' while the
      real file has no such suffix (same folder); appid 2238290 unpacked one folder DEEPER, so Steam
      looks for '<installdir>\150 Floors.exe' while the game lives in '<installdir>\150floors_v2.2.3_demo\'.
      STEP7 repairs both: the wanted path is read from content_log, the real exe is searched
      recursively under the install folder, and its whole neighbourhood is materialized in the launch
      folder (hard links for files, junctions for directories - an engine needs its <Name>_Data next
      to the exe, so copying the exe alone is not enough). Then steam://run is re-issued and the
      leftover 'launch error' overlay is closed - the launch stays Steam's own, so playtime is tracked.
    * Screenshots ONLY on failure (pass-abort shot) - that is what we debug.
    * INSTALL dialog: CEF overlay inside the main Steam window - no separate HWND, Enter is
      ignored, position varies -> blue affirmative button located by COLOR SEARCH in
      ui.dialog_scan_rect (window-relative) each time, then clicked with a pure mouse event.
    * UNINSTALL dialog: a SEPARATE top-level window (title 'Удаление', class SDL_app) -> wait
      for that window, focus it, click its blue button located relative to the window rect.
    * SEPARATE STEAM DIALOG WINDOWS (ui.steam_dialog): some Steam dialogs are their own top-level
      window titled "Steam Dialog Window" (class SDL_app) - verified: the "take a controller and
      relax" nag that appears right after PLAY and BLOCKS the launch (no game process appears while
      it is up). Its button is GREEN, not blue, so the accent scanner runs in blue-or-green mode;
      Dismiss-SteamDialogs presses it from the STEP7 wait loops and from the stray-window gate.
    * ORDER IS MANDATORY: install -> run (launch CONFIRMED by game process appearing) ->
      keep running run_seconds -> kill -> only THEN uninstall. Never delete an unrun game.

  Modes:
    (default)        Rounds loop: each round = one game install -> run -> delete; up to ui.rounds rounds.
    -Rounds N        Number of rounds for this launch (0 = take ui.rounds from config).
    -NavOnly         Stop after STEP 4 (navigation verified).
    -InstallProbe    Stop after STEP 5 appid discovery, uninstall to clean up (bounded test).
    -ConfirmNow      Locate + click the blue dialog button right now (calibration helper).
    -FindInstall     Print where the cycle would click «УСТАНОВИТЬ» on the game page (NO click).
    -SkipPrereq      Click «Пропустить установку» in every «Компоненты Windows» dialog right now.
    -SteamDlg        Press the affirmative button of every separate Steam dialog window right now
                     (manual check of the same code STEP7 uses; add -ShotDlg for a picture first).
    -FixLaunch <id>  Repair a broken launch path for appid <id> ("missing executable" launch error):
                     find the real exe under the install folder, materialize it in the launch folder,
                     close the error overlay and re-issue steam://run - standalone check of STEP7.
    -GameProcs <id>  Print every process the cycle counts as "this game" (install dir + descendants)
                     - the same code the STEP8 "is it still running" gate uses. READ-ONLY.
    -DiskNow         Report free space and what the cycle is allowed to clean (librarycache candidates,
                     temp fragments, orphan steamapps\common folders). READ-ONLY, same code as the gate.
    -TrimNow [-Deep] Clean those caches right now (DELETION). While Steam is alive part of the cache is
                     locked, so this reclaims less than disk_trim.ps1 -Do -StopSteam (closed client).
                     -Deep ignores librarycache_age_days and drops the whole library artwork cache.
    -Capture <phase> Save reference for a visual phase.
    -TestPhase <p>   Evaluate one phase detector and print result.
    -ShowColor X Y   Print pixel color at coords.
    -Shot            Calibration screenshot of Steam front+maximized.
#>
param(
  [string]$Config = (Join-Path $PSScriptRoot 'steam_config.json'),
  [int]$RunSeconds = 0,
  [string]$Capture,
  [string]$ShowColor,
  [string]$TestPhase,
  [switch]$Shot,
  [switch]$NavOnly,
  [switch]$InstallProbe,
  [switch]$ConfirmNow,
  [switch]$FindInstall,
  [switch]$StrayNow,
  [switch]$SkipPrereq,
  [switch]$SteamDlg,
  [switch]$ShotDlg,
  [switch]$AlreadyElevated,
  [int]$ParentPid = 0,
  [switch]$FixStray,
  [switch]$SkipFilter,
  [int]$FixLaunch = 0,
  [int]$GameProcs = 0,
  [switch]$DiskNow,
  [switch]$TrimNow,
  [switch]$Deep,
  [int]$Rounds = 0
)
$ErrorActionPreference = 'Stop'
# ---------- ТРЕБОВАНИЕ ПОВЫШЕНИЯ (без него системные диалоги некликабельны) ----------
# Диалог «Компоненты Windows» (игра просит .NET/DirectX при ЗАПУСКЕ) показывает системный процесс
# Fondue с уровнем целостности High. Windows на уровне ОС ОТБРАСЫВАЕТ синтетический ввод
# (SetCursorPos+mouse_event/SendInput) из процесса Medium IL в окно High IL: клик по ссылке
# «Пропустить установку» не доходит, диалог висит и круг останавливается. То же касается любых
# elevated-окон (диалоги csrss о крахе игры). Поэтому цикл молча пересобирает себя с правами
# администратора (ConsentPromptBehaviorAdmin=0 -> запроса не будет), а старый процесс ждёт ребёнка
# и отдаёт его код возврата. -AlreadyElevated - защита от зацикливания, если повышение не вышло.
$idCur=[Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin=(New-Object Security.Principal.WindowsPrincipal($idCur)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not $AlreadyElevated -and -not $isAdmin){
  Write-Host 'Steam40k: я не администратор -> перезапускаю себя повышенно (без UAC-запроса) - иначе клики по системным диалогам не дойдут.'
  $elArgs=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$PSCommandPath,'-AlreadyElevated')
  foreach($k in $PSBoundParameters.Keys){
    if($k -eq 'AlreadyElevated'){ continue }
    if($k -eq 'ParentPid'){ continue }
    $v=$PSBoundParameters[$k]
    if($v -is [switch]){ if($v.IsPresent){ $elArgs+=('-'+$k) } }
    else { $val=[string]$v; if($val -match '\s'){ $val='"'+$val+'"' }; $elArgs+=('-'+$k); $elArgs+=$val }
  }
  # ребёнок обязан ЗНАТЬ pid своего супервизора: по нему он уйдёт, если родителя убили/закрыли
  $elArgs+=('-ParentPid'); $elArgs+=[string]$PID
  # ---- СУПЕРВИЗОР вместо -Wait ----
  # Start-Process -Verb RunAs -Wait ненадёжен: когда повышенный ребёнок аварийно умирает, родитель
  # иногда НЕ отпускает управление и оператор сидит в тишине с висящим окном (было именно так в 02:21,
  # круг 33). Поэтому родитель НЕ жёстко ждёт, а сам следит: пишет в общий лог что происходит, ловит
  # отчёт ребёнка (data\steam_ui_once.done, который тот пишет на любом своём выходе) и при коде != 0
  # ПЕРЕЗАПУСКАЕТ ребёнка - цикл продолжается сам. Одноразовые режимы (-NavOnly/-FixLaunch/...) не
  # перезапускаем: для них важна только расшифровка в логе.
  $doneFileP=Join-Path $PSScriptRoot 'data\steam_ui_once.done'
  $logPathP =Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
  $lockFileP=Join-Path $PSScriptRoot 'data\steam_ui_parent.lock'
  $parentCfg=$null; $stopFileP='data\steam_cycle.stop'
  try{ $j=(Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json); $parentCfg=$j.ui.parent; if($j.eternal -and $j.eternal.stop_file){ $stopFileP=[string]$j.eternal.stop_file } }catch{}
  $maxRelaunch=1000; $cooldownSec=15; $pollSecP=3; $graceSec=90
  if($parentCfg){
    if($null -ne $parentCfg.max_relaunch){$maxRelaunch=[int]$parentCfg.max_relaunch}
    if($null -ne $parentCfg.relaunch_cooldown_sec){$cooldownSec=[int]$parentCfg.relaunch_cooldown_sec}
    if($null -ne $parentCfg.poll_sec){$pollSecP=[int]$parentCfg.poll_sec}
    if($null -ne $parentCfg.startup_grace_sec){$graceSec=[int]$parentCfg.startup_grace_sec}
  }
  if(-not [IO.Path]::IsPathRooted($stopFileP)){ $stopFileP=Join-Path $PSScriptRoot $stopFileP }
  $oneShot=$false
  foreach($mk in @('NavOnly','InstallProbe','ConfirmNow','FindInstall','StrayNow','FixStray','SkipPrereq','SteamDlg','ShotDlg','SkipFilter','Shot','TestPhase','Capture','ShowColor','DiskNow','TrimNow')){ if($PSBoundParameters.ContainsKey($mk)){ $oneShot=$true } }
  if($FixLaunch -gt 0){ $oneShot=$true }
  if($GameProcs -gt 0){ $oneShot=$true }
  # живой лог супервизора: и в консоль оператора, и в ТОТ ЖЕ файл, что и цикл (FileShare, не падать)
  # Запись обязана выдерживать шквал: второй родитель может писать одновременно с первым и с ребёнком,
  # поэтому ждём освобождение файла до 6 с, а не 1 мс, и никогда не роняем этим цикл.
  $PL={ param($m) $l=((Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+'  [СУПЕРВИЗОР] '+$m); Write-Host $l
    for($t=1;$t -le 24;$t++){ try{ $fs=[IO.File]::Open($logPathP,'Append','Write','ReadWrite'); try{ $sw=New-Object IO.StreamWriter($fs,(New-Object Text.UTF8Encoding($true))); $sw.WriteLine($l); $sw.Flush(); $sw.Dispose() }finally{ $fs.Dispose() }; break }catch{ Start-Sleep -Milliseconds 250 } } }
  # жив ли повышенный ребёнок и как прочитать замок: FileShare::None сделал бы PID владельца
  # НЕЧИТАЕМЫМ для второго родителя, поэтому держим замок с FileShare::Read (чужие могут только
  # читать, создать/открыть на запись - никто) и читаем сами точно так же, с ReadWrite.
  $RL={ param($p) $s=''; try{ $fs=[IO.File]::Open($p,'Open','Read','ReadWrite'); try{ $sr=New-Object IO.StreamReader($fs); $s=$sr.ReadToEnd(); $sr.Dispose() }finally{ $fs.Dispose() } }catch{}; return $s }
  # 01.12.2026: «СЕССИОННЫЙ ЛОГ» (один запуск = один файл) ОТКАЧЕН - он ломал то, что работало:
  # (а) в заголовке писал $maxRounds ДО его вычисления (ниже, строка ~552), то есть пустоту;
  # (б) повышенный ребёнок не знает файл родителя и заводил СВОЙ сессионный файл: цикл и супервизор
  #     писали в РАЗНЫЕ логи, а q_tail_log.ps1/tail_ui.ps1/AGENTS.md читают data\steam_ui_once_log.txt -
  #     оператор смотрел в пустоту и делал вывод «цикл сломался»;
  # (в) на каждом старте переносил и копировал лог в сотни МБ.
  # Возвращаем ОДИН известный путь data\steam_ui_once_log.txt; от разрастания спасает ротация по
  # размеру в блоке $logFile ниже (ui.log_max_mb).
  # единый супервизор: глобальный замок, чтобы ДВА родителя не подняли по админскому ребёнку
  # (проверено 2026-10-08: старый висящий родитель + новый запуск = два окна цикла одновременно).
  # Сначала читаем СТАРЫЙ замок, если он снят (его владелец умер): там pid родителя и pid его
  # ребёнка - единственный надёжный способ найти сироту, т.к. не-повышенный родитель НЕ видит
  # CommandLine повышённых процессов.
  $prevHolder=0; $prevChild=0
  if(Test-Path $lockFileP){
    $ls0=& $RL $lockFileP
    if($ls0 -match '^\s*(\d+)'){ $prevHolder=[int]$Matches[1] }
    # при перезапусках в замке накопилось несколько «child=» - берём ПОСЛЕДНЕЕ (самый свежий ребёнок)
    $mm=[regex]::Matches($ls0,'child=(\d+)'); if($mm.Count -gt 0){ $prevChild=[int]$mm[$mm.Count-1].Groups[1].Value }
    if($prevHolder -gt 0 -and -not (Get-Process -Id $prevHolder -ErrorAction SilentlyContinue)){
      & $PL ('замок висит от умершего родителя pid='+$prevHolder+' - снимаю его и заберу его ребёнка')
      Remove-Item $lockFileP -Force -ErrorAction SilentlyContinue
    }
  }
  $ownLock=$false
  for($t=1;$t -le 3 -and -not $ownLock;$t++){
    try{
      $fl=[IO.File]::Open($lockFileP,'Create','Write','Read')
      # ВАЖНО: $swL НЕ освобождаем - пока поток открыт, замок держится и второй родитель
      # физически не сможет создать/открыть этот же файл на запись (чтение ему разрешено).
      # Dispose будет только при выходе.
      $swL=New-Object IO.StreamWriter($fl); $swL.Write([string]$PID); $swL.Flush()
      $ownLock=$true
    }catch{
      $fl=$null
      $lpid=0; $ls=& $RL $lockFileP
      # в замке может быть дописан «pid child=<pid ребёнка>» - берём ТОЛЬКО первые цифры
      if($ls -match '^\s*(\d+)'){ $lpid=[int]$Matches[1] }
      $holder=if($lpid){ Get-Process -Id $lpid -ErrorAction SilentlyContinue } else { $null }
      if($holder){
        & $PL ('на этом проекте УЖЕ висит супервизор-родитель pid='+$lpid+' (замок '+$lockFileP+'); он и ведёт цикл, меняю НЕ перезапускать. Если это зависший прошлый запуск - закрой его окно или выполни killcycle.ps1')
        exit 0
      }
      & $PL ('замок держал умерший родитель pid='+$lpid+' - перенимаю надзор ('+$t+'/3)')
      Start-Sleep -Milliseconds 300
    }
  }
  if(-not $ownLock){ & $PL ('не смог взять замок '+$lockFileP+' - НЕ поднимаю ребёнка, иначе будут параллельные циклы') ; exit 1 }
  # добиваем сирот: детей прошлых (умерших/убитых) родителей - их никто больше не контролирует.
  # Ищем ТРЕМЯ способами: pid из старого замка, дети старого родителя по ParentProcessId (это поле
  # доступно и без прав админа) и на худой конец CommandLine (работает, только если родитель сам
  # повышен). Главный «гарант чистоты» - повышенный killcycle.ps1, он видит всех.
  $suspects=New-Object System.Collections.Generic.List[int]
  if($prevChild -gt 0){
    $pc=@(Get-CimInstance Win32_Process -Filter "ProcessId=$prevChild" -ErrorAction SilentlyContinue)
    if($pc.Count -eq 0){ }
    elseif($prevHolder -gt 0 -and ([int]$pc[0].ParentProcessId) -ne $prevHolder){ & $PL ('pid='+$prevChild+' из старого замка теперь сын другого процесса - НЕ трогаю (совпадение PID)') }
    else{ [void]$suspects.Add($prevChild) }
  }
  foreach($o in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object {
    if($_.ProcessId -eq $PID){ return $false }
    if($_.CommandLine -and $_.CommandLine -match '-AlreadyElevated'){ return $true }
    if($prevHolder -gt 0 -and ([int]$_.ParentProcessId) -eq $prevHolder){ return $true }
    return $false })){ [void]$suspects.Add([int]$o.ProcessId) }
  $killed=0
  foreach($sp in ($suspects | Select-Object -Unique)){
    $wc=Get-Process -Id $sp -ErrorAction SilentlyContinue
    # трогать ТОЛЬКО powershell (защита от совпадения PID с чужим процессом)
    if($wc -and $wc.ProcessName -eq 'powershell'){ try{ $wc.Kill(); $killed++ }catch{ & $PL ('не смог добить сироту pid='+$sp+' - нужен повышенный killcycle.ps1') } }
  }
  for($t=1;$t -le 10 -and $killed -gt 0;$t++){
    $still=0; foreach($sp in ($suspects | Select-Object -Unique)){ if(Get-Process -Id $sp -ErrorAction SilentlyContinue){ $still++ } }
    if($still -eq 0){ break }
    Start-Sleep -Milliseconds 400
  }
  if($killed -gt 0){ & $PL ('до запуска убил '+$killed+' админских ребёнка(ов) от прошлых родителей (иначе кружились бы ПАРАЛЛЕЛЬНЫЕ циклы)') }
  if(Test-Path $doneFileP){ Remove-Item $doneFileP -Force -ErrorAction SilentlyContinue }
  $attempt=0
  try{
    while($true){
      $attempt++
      if(Test-Path $doneFileP){ Remove-Item $doneFileP -Force -ErrorAction SilentlyContinue }
      # запуск = намерение работать: только ХОЗЯИН замка убирает устаревший стоп-файл прошлого
      # killcycle (иначе второй родитель, которому мы отказали, стёр бы стоп-файл живому циклу).
      # Делаем это ПОСЛЕ добивания сирот: старый стоп-файл не должен мешать зачистке.
      if(Test-Path $stopFileP){ Remove-Item $stopFileP -Force -ErrorAction SilentlyContinue; & $PL ('удалил старый стоп-файл '+$stopFileP+' (запуск = работаю)') }
      & $PL ('попытка '+$attempt+': поднимаю ПОВЫШЕННЫЙ процесс цикла (без UAC-запроса); живой вывод ребёнка - в отдельном окне консоли, источник истины - '+$logPathP)
      # PID СВОЕГО ребёнка известен явно: следим за ним, а не за «любым -AlreadyElevated в системе»,
      # иначе чужой ребёнок считался бы нашим и по всей системе плодились бы параллельные циклы.
      $child=Start-Process powershell -Verb RunAs -WorkingDirectory $PSScriptRoot -PassThru -ArgumentList $elArgs
      if(-not $child){ throw 'Start-Process -Verb RunAs не вернул объект процесса (повышение не удалось)' }
      $pidChild=[int]$child.Id
      & $PL ('ребёнок pid='+$pidChild+' запущен; сложу его в '+$lockFileP+' и заберу с собой при выходе')
      try{ $swL.Write((' child='+$pidChild)); $swL.Flush() }catch{}
      $code=$null; $reason=''; $seenAlive=$true; $t0=Get-Date
      while($true){
        $cs=''; if(Test-Path $doneFileP){ try{ $cs=(Get-Content $doneFileP -Raw -ErrorAction Stop) }catch{} }
        if($cs -match '^(-?\d+)(?:\s+(\S+))?$'){ $code=[int]$Matches[1]; $reason=[string]$Matches[2]; break }
        $alive=$false
        try{ if((Get-Process -Id $pidChild -ErrorAction Stop).HasExited){ $alive=$false } else { $alive=$true } }catch{ $alive=$false }
        if(-not $alive){
          # умер без отчёта: дождёмся записи от exits-хука, потом считаем жёсткой смертью
          for($w=1;$w -le 10;$w++){
            $cs=''; if(Test-Path $doneFileP){ try{ $cs=(Get-Content $doneFileP -Raw -ErrorAction Stop) }catch{} }
            if($cs -match '^(-?\d+)(?:\s+(\S+))?$'){ break }
            Start-Sleep -Milliseconds 300
          }
          if($cs -match '^(-?\d+)(?:\s+(\S+))?$'){ $code=[int]$Matches[1]; $reason=[string]$Matches[2] } else { $code=-1; break }
        }
        if(((Get-Date)-$t0).TotalSeconds -gt $graceSec -and -not (Test-Path $doneFileP) -and -not $alive){ $code=-2; break }
        Start-Sleep -Seconds $pollSecP
      }
      $why=switch($code){ 0 { if($reason -eq 'ALL_ROUNDS'){'ВСЕ КРУГИ ЗАВЕРШЕНЫ УСПЕШНО: цикл дошёл до лимита кругов и сам завершился (это НЕ авария, перезапуск не нужен)'} elseif($reason -eq 'STOP_FILE'){'штатная остановка по стоп-файлу (круги НЕ закончились)'} elseif($reason -eq 'DISK_STOP'){'штатная остановка: не хватило места на диске'} elseif($reason -eq 'SKIP_STOP'){'штатная остановка: первая строка фильтра уже в списке пропущенных'} else {'успех / штатная остановка'} } 1 {'АВАРИЯ внутри ребёнка (trap / необработанное исключение)'} -1 {'ребёнок исчез, не оставив отчёта (его убили / закрыли окно)'} -2 {'ребёнок не поднялся за '+$graceSec+' с (повышение или окно консоли)'} default {'код '+$code} }
      & $PL ('повышенный процесс завершился: код='+$code+' — '+$why+'. Подробности круга - выше в '+$logPathP)
      if($code -eq 0){ exit 0 }
      if($oneShot){ & $PL 'одноразовый режим — НЕ перезапускаю'; exit $code }
      if(Test-Path $stopFileP){ & $PL ('появился стоп-файл '+$stopFileP+' — НЕ перезапускаю'); exit $code }
      if($attempt -ge $maxRelaunch){ & $PL ('исчерпан бюджет перезапусков ('+$maxRelaunch+') — останов'); exit $code }
      & $PL ('цикл упал, но супервизор поднимает его снова через '+$cooldownSec+' с (следующая попытка '+( $attempt+1)+' из '+$maxRelaunch+')')
      Start-Sleep -Seconds $cooldownSec
    }
  }catch{
    & $PL ('ПОВЫШЕНИЕ НЕ УДАЛОСЬ: '+$_.Exception.Message+' — продолжаю БЕЗ прав администратора; «Пропустить установку» в окне «Компоненты Windows» нажать не выйдет.')
  }finally{
    # уйти самому и НЕ оставить сироту-ребёнка: раньше родитель умирал/закрывался, а его
    # повышенный ребёнок продолжал кружить без контроля (или рядом поднимался второй).
    try{
      if($pidChild){
        $ck=Get-Process -Id $pidChild -ErrorAction SilentlyContinue
        if($ck){
          & $PL ('родитель выходит - закрываю своего ребёнка pid='+$pidChild)
          try{ $ck.CloseMainWindow() | Out-Null }catch{}
          Start-Sleep -Milliseconds 700
          try{ if(Get-Process -Id $pidChild -ErrorAction SilentlyContinue){ (Get-Process -Id $pidChild).Kill() } }catch{}
        }
      }
    }catch{}
    try{ if($swL){ $swL.Dispose() } elseif($fl){ $fl.Dispose() } }catch{}
    try{ if($ownLock -and (Test-Path $lockFileP)){ Remove-Item $lockFileP -Force -ErrorAction SilentlyContinue } }catch{}
  }
}
$elevState=if($isAdmin){'ПОВЫШЕННЫЙ (администратор)'}else{'БЕЗ ПРАВ АДМИНИСТРАТОРА - системные диалоги не кликнутся'}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
# ---------- КОНСОЛЬ НЕ ИМЕЕТ ПРАВА СТАВИТЬ ЦИКЛ НА ПАУЗУ ----------
# QuickEdit-режим консоли Windows: стоит оператору один раз ткнуть мышью в окно цикла (чтобы
# прочитать/скопировать строку), как консоль переходит в режим выделения и ЛЮБОЙ Write-Host
# блокируется до Esc/клика. Цикл при этом живёт и жмёт кнопки, но молчит: ни в окне, ни в лог-
# файле. Так «60 секунд» на appid=4748710 превратились в 15 минут (08.10 16:49:49 -> 17:06:33,
# а посчитанных «тик» было всего 19 = 57 с) - висел не код, а вывод.
# Снимаем ENABLE_QUICK_EDIT_MODE при старте (для этого надо выставить ENABLE_EXTENDED_INPUT_MODE).
# Исходник C# - СТРОГО ASCII: здесь он компилируется на лету, а перевод сообщений делает PowerShell.
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class S40CON{
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr GetStdHandle(int n);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleMode(IntPtr h, out uint mode);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleMode(IntPtr h, uint mode);
  static readonly uint EXTENDED = 0x0004;
  static readonly uint QUICKEDIT = 0x0040;
  public static string KillQuickEdit(){
    try{
      IntPtr h = GetStdHandle(-10);
      if(h.ToInt64() <= 0){ return "no_console"; }
      uint m;
      if(!GetConsoleMode(h, out m)){ return "no_console err=" + Marshal.GetLastWin32Error(); }
      uint nm = (m | EXTENDED) & ~QUICKEDIT;
      bool ok = SetConsoleMode(h, nm);
      uint after; GetConsoleMode(h, out after);
      bool free = (after & QUICKEDIT) == 0;
      return "before=0x" + m.ToString("X2") + " after=0x" + after.ToString("X2") + " set=" + ok + " quickedit_off=" + free;
    }catch(Exception e){ return "err " + e.GetType().Name; }
  }
}
"@
$script:ConsoleModeNote=[S40CON]::KillQuickEdit()

$cfg = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json
$steamRoot  = $cfg.steam_root
$steamExe   = Join-Path $steamRoot 'Steam.exe'
$steamApps  = Join-Path $steamRoot 'steamapps'
$contentLog = Join-Path $steamRoot 'logs\content_log.txt'
# console_log пишет 'ExecuteSteamURL: "steam://..."' — по нему видно, ПРИНЯЛ ли клиент наш URI
$consoleLog = Join-Path $steamRoot 'logs\console_log.txt'
$failSig    = @($cfg.fail_signatures)
$InstallTimeoutSec   = [int]$cfg.install_timeout_sec
$UninstallTimeoutSec = [int]$cfg.uninstall_timeout_sec
$LaunchSettle        = [int]$cfg.launch_settle_sec
$PollSec             = if ($cfg.poll_interval_sec) { [int]$cfg.poll_interval_sec } else { 3 }
if ($RunSeconds -le 0) { $RunSeconds = [int]$cfg.run_seconds }

$ui        = $cfg.ui
$shotsDir  = $ui.shots_dir
$refsDir   = $ui.refs_dir
$stepMs    = [int]$ui.step_pause_ms
$pollMs    = [int]$ui.poll_ms
$phaseTout = [int]$ui.phase_timeout_sec
$uiPhases  = $ui.phases
$libX=[int]$ui.library_tab.x;$libY=[int]$ui.library_tab.y
$funX=[int]$ui.filter_funnel.x;$funY=[int]$ui.filter_funnel.y
$nevX=[int]$ui.never_launched_checkbox.x;$nevY=[int]$ui.never_launched_checkbox.y
$fgX =[int]$ui.first_game.x;$fgY=[int]$ui.first_game.y
$inX =[int]$ui.install_button.x;$inY=[int]$ui.install_button.y
$sharedIds=@($ui.shared_appids)
$drect=@($ui.dialog_scan_rect); $drX=[int]$drect[0];$drY=[int]$drect[1];$drW=[int]$drect[2];$drH=[int]$drect[3]
$bwt=@($ui.dialog_button_w); $btnWmin=if($bwt.Count -ge 2){[int]$bwt[0]}else{60}; $btnWmax=if($bwt.Count -ge 2){[int]$bwt[1]}else{300}
# Gate for FOREIGN (stray) windows - see Close-StrayWindows. Everything that is not Steam,
# not the IDE/console the operator watches and not the Windows shell gets closed.
$allowProc=@('steam','steamwebhelper','gameoverlayui','phpstorm','phpstorm64','idea64','webstorm64','explorer','conhost','openconsole','windowsterminal','windowsconsolehost','powershell','pwsh','cmd')
$allowClass=@('Progman','WorkerW','Shell_TrayWnd','XamlExplorerHostIslandWindow','NotifyIconOverflowWindow','TopLevelWindowForOverflowXamlIsland','Windows.UI.Core.CoreWindow','CiceroUIWndFrame','Default IME','MSCTFIME UI')
$strayWaitSec=5; $foreignCsvPath='data\foreign_windows.csv'
if($ui.stray_windows){
  if(@($ui.stray_windows.allow_processes).Count -gt 0){ $allowProc=@($ui.stray_windows.allow_processes) }
  if(@($ui.stray_windows.allow_classes).Count -gt 0){ $allowClass=@($ui.stray_windows.allow_classes) }
  if($ui.stray_windows.close_wait_sec){ $strayWaitSec=[int]$ui.stray_windows.close_wait_sec }
  if($ui.stray_windows.csv){ $foreignCsvPath=[string]$ui.stray_windows.csv }
}
$allowProc=@($allowProc | ForEach-Object { ([string]$_).ToLower() })
$foreignCsv=Join-Path $PSScriptRoot $foreignCsvPath
# Диалог Windows «Компоненты Windows» (игра по installscript.vdf просит .NET/DirectX при ЗАПУСКЕ):
# ищем по классу + подстроке заголовка, кликаем ссылку «Пропустить установку» со смещением от угла окна.
$compClass='NativeHWNDHost'; $compTitle='Windows'; $compSkipX=159; $compSkipY=305; $compRounds=6
if($ui.component_dialogs){
  $cd=$ui.component_dialogs
  if($cd.class){ $compClass=[string]$cd.class }
  if($null -ne $cd.title_like){ $compTitle=[string]$cd.title_like }
  $so=@($cd.skip_offset); if($so.Count -ge 2){ $compSkipX=[int]$so[0]; $compSkipY=[int]$so[1] }
  if($cd.rounds){ $compRounds=[int]$cd.rounds }
}
# Repair of a broken launch path (see STEP7 / Find-WantedExeFromLog): noise_exe_regex excludes
# helper exes (crash handlers, installers) when looking for the real game executable.
# skip_dir_regex/depth/max_files ограничивают рекурсивный поиск настоящего exe внутри каталога
# установки: движковые каталоги данных (*.exe там — часть игры, а не лаунчер) и глубина/потолок
# файлов нужны, чтобы поиск по огромной игре не превратился в минутное дело.
$lrNoise='(?i)^(UnityCrashHandler|CrashHandler|Gaijin|redist|setup|install|dxsetup|vcredist|VSInformationWriter|unins)'
$lrReinstallSec=600
$lrSkipDir='(?i)(_Data|_BurstDebugInformation_DoNotShip|MonoBleedingEdge|Steamworks|redist|dotless|_WindowsInstallers)$'
$lrDepth=4; $lrMaxFiles=300
if($ui.launch_repair){
  if($ui.launch_repair.noise_exe_regex){ $lrNoise=[string]$ui.launch_repair.noise_exe_regex }
  if($ui.launch_repair.reinstall_wait_sec){ $lrReinstallSec=[int]$ui.launch_repair.reinstall_wait_sec }
  if($ui.launch_repair.skip_dir_regex){ $lrSkipDir=[string]$ui.launch_repair.skip_dir_regex }
  if($ui.launch_repair.max_depth){ $lrDepth=[int]$ui.launch_repair.max_depth }
  if($ui.launch_repair.max_files){ $lrMaxFiles=[int]$ui.launch_repair.max_files }
}
# Отдельные ОКНА-диалоги самого Steam (см. Dismiss-SteamDialogs): класс + размеры окон, которым
# можно доверять «подтверждающую» кнопку, и смещение кнопки как фолбэк. Значения по умолчанию
# откалиброваны живьём: диалог «возьмите контроллер» = 700x480, зелёная OK @350,452 от угла окна.
$sdgClass='SDL_app'; $sdgExclude=@('Steam','Menu'); $sdgSizes=@(@(700,480)); $sdgOkX=350; $sdgOkY=452
$sdgRounds=4; $sdgMode=2; $sdgWmin=60; $sdgWmax=300
# Сколько НЕудачных попыток на ОДНОМ окне, после которого оно помечается как НЕубиваемое и больше не
# трогается в этом прогоне. Нужно: Steam умеет показывать своё же окно без подтверждающей кнопки
# (08.10 21:38 ловили «Специальные предложения» 706x830 - не кнопка, не размер из accept_sizes), и
# каждый скан по нему = Ensure-OnTop до 1.8 с + пиксельный скан, крутится 4 прохода и ВЕЧНО, пока
# окно висит. Один такой «висяк» съедал всё ожидание запуска.
$sdgDeadAfter=3
$script:SdgFail=@{}; $script:SdgDeadNoted=$false
if($ui.steam_dialog){
  $sd=$ui.steam_dialog
  if($sd.class){ $sdgClass=[string]$sd.class }
  if(@($sd.exclude_titles).Count -gt 0){ $sdgExclude=@($sd.exclude_titles) }
  if(@($sd.accept_sizes).Count -gt 0){ $sdgSizes=@($sd.accept_sizes | ForEach-Object { @([int]$_[0],[int]$_[1]) }) }
  $o=@($sd.ok_offset); if($o.Count -ge 2){ $sdgOkX=[int]$o[0]; $sdgOkY=[int]$o[1] }
  if($sd.rounds){ $sdgRounds=[int]$sd.rounds }
  if($null -ne $sd.button_mode){ $sdgMode=[int]$sd.button_mode }
  $bw=@($sd.button_w); if($bw.Count -ge 2){ $sdgWmin=[int]$bw[0]; $sdgWmax=[int]$bw[1] }
  if($sd.dead_after){ $sdgDeadAfter=[int]$sd.dead_after }
}
$maxPasses = if ($ui.max_pass_attempts) { [int]$ui.max_pass_attempts } else { 3 }
# STEP7 «игра погоняет N с»: poll_sec - как часто проверять процесс игры; blocker_poll_sec - как
# часто сканировать экран на «Компоненты Windows»/диалоги Steam (ДОРОГО: перечисление всех окон +
# обход всех процессов с .Path); heartbeat_sec - как часто писать в лог, что мы всё ещё ждём и
# сколько реально стоил тик. Тишина в «жду 60 с» стоила оператору 15 минут недоумения.
$PlayPollSec    = $PollSec
$PlayBlockerSec = 15
$PlayBeatSec    = 10
# Порог «это подозрительно медленно»: тик ожидания игры или скан блокировщиков дороже этого числа
# обязан появиться в логе с цифрами, иначе «60 с» снова превратятся в молчаливые минуты.
$PlaySlowMs     = 5000
# Если ОДИН скан блокировщиков стоил дороже этого - дорогие окна/процессы игры вешают весь круг,
# поэтому в текущем ожидании игры скан больше не повторяем (запущенной игре он не нужен).
$PlayBlockerBanMs = 20000
if($ui.run_wait){
  if($ui.run_wait.poll_sec){ $PlayPollSec=[int]$ui.run_wait.poll_sec }
  if($ui.run_wait.blocker_poll_sec){ $PlayBlockerSec=[int]$ui.run_wait.blocker_poll_sec }
  if($ui.run_wait.heartbeat_sec){ $PlayBeatSec=[int]$ui.run_wait.heartbeat_sec }
  if($ui.run_wait.slow_ms){ $PlaySlowMs=[int]$ui.run_wait.slow_ms }
  if($ui.run_wait.blocker_ban_ms){ $PlayBlockerBanMs=[int]$ui.run_wait.blocker_ban_ms }
}
# 14.10: «закрыть игру» обязано означать «ни одного процесса игры». Steam подтверждает запуск ОДНИМ
# pid — тем, что создал сам, а у игр-лаунчеров это заглушка: движок живёт отдельным процессом и
# переживает её убийство (appid=4791120: убит 336=RoadOfLife.exe, остался жив
# RoadOfLife\Binaries\Win64\RoadOfLife-Win64-Shipping.exe). kill_rounds — сколько раундов обстрела
# дерева, kill_verify_sec — сколько секунд ПОСЛЕ раунда доказывать смерть опросом снимка процессов.
$KillRounds=3
$KillVerifySec=10
if($ui.run_wait){
  if($ui.run_wait.kill_rounds){ $KillRounds=[int]$ui.run_wait.kill_rounds }
  if($ui.run_wait.kill_verify_sec){ $KillVerifySec=[int]$ui.run_wait.kill_verify_sec }
}
# 13.10: СТОЛКНОВЕНИЕ С ДЕЙСТВИТЕЛЬНОСТЬЮ В WAIT-INSTALL. Ждать таймаут установки можно только пока
# Steam ЧТО-ТО КАЧАЕТ. appid=2856010 (13.10) круг висел все 1800 с, хотя закачки не было: каталог
# steamapps\downloading пуст, синей кнопки «УСТАНОВИТЬ» нет, content_log молчит, а манифест уже
# StateFlags=4. stall_sec тишины подряд = «ждать нечего», выходим сразу (см. Wait-Install).
$InstallStallSec=300
if($ui.install_wait -and $null -ne $ui.install_wait.stall_sec){ $InstallStallSec=[int]$ui.install_wait.stall_sec }
# 02.12: как часто STEP6 пишет строку прогресса (сек). Без неё лог молчит от клика «УСТАНОВИТЬ» до
# «Fully Installed», и любая нормальная установка выглядит зависанием.
$InstallBeatSec=30
if($ui.install_wait -and $null -ne $ui.install_wait.beat_sec){ $InstallBeatSec=[int]$ui.install_wait.beat_sec }
# 23.10: СКОЛЬКО ЖДАТЬ ПРИЗНАКА «Steam ВЗЯЛ УСТАНОВКУ» и КАК отличать кнопку диалога от синего текста
# страницы. Ставили 45 с на «появление НОВОГО манифеста» - при возобновлении недокачанной установки
# манифест уже лежит на диске, поэтому признак не мог сработать ВСЕГДА (23.10 06:29: 45 с x2 + 1800 с
# в STEP6 + убийство супервизором, и так по кругу). Теперь успех меряется ещё и по content_log.
$InstStartSec=45; $UriStartSec=60; $DlgBtnMinW=90; $DlgMaxSameClicks=2
# 23.10 19:59:14: скан кнопки диалога принял синий блок 119x14 (строка ТЕКСТА на странице) за
# подтверждающую кнопку и кликнул по ней @852,576. Ширина (dialog_min_button_w) тут не спасает -
# текст бывает шире кнопки; спасает ВЫСОТА: настоящие кнопки Steam измерены 31-32 px в диалогах и
# 46 px на странице игры, а текстовая строка - 14-16 px. Блок тоньше порога сканер ПРОПУСКАЕТ и
# ищет дальше, а не возвращает первую попавшуюся строку.
$DlgBtnMinH=22
# 23.10 19:57, appid 2438150: Steam докачал 450 MB, упал на коммите ('File commit failed: failed to
# move in file (Corrupt disk)') и САМ снял приложение с планировщика. Каталог
# steamapps\downloading\2438150 при этом остался на диске мёртвым грузом, а прежний
# Test-DownloadActive считал самого его факта достаточно, чтобы «качается» - и STEP6 ждал 1800 с
# установку, которой уже нет. Признак жизни теперь - СВЕЖИЕ записи в этом каталоге.
$DlFreshSec=120
if($ui.install_wait){
  if($null -ne $ui.install_wait.start_wait_sec){ $InstStartSec=[int]$ui.install_wait.start_wait_sec }
  if($null -ne $ui.install_wait.uri_start_wait_sec){ $UriStartSec=[int]$ui.install_wait.uri_start_wait_sec }
  if($null -ne $ui.install_wait.dialog_min_button_w){ $DlgBtnMinW=[int]$ui.install_wait.dialog_min_button_w }
  if($null -ne $ui.install_wait.dialog_max_clicks_same){ $DlgMaxSameClicks=[int]$ui.install_wait.dialog_max_clicks_same }
  if($null -ne $ui.install_wait.dialog_min_button_h){ $DlgBtnMinH=[int]$ui.install_wait.dialog_min_button_h }
  if($null -ne $ui.install_wait.staging_fresh_sec){ $DlFreshSec=[int]$ui.install_wait.staging_fresh_sec }
}
# 02.12: STEAM САМ СТАВИТ ЗАКАЧКУ НА ПАУЗУ. content_log: 'AppID 638850 update canceled : Disabled
# (Suspended)' через 60-90 с после старта обновления, дальше тишина, а строка 'update canceled' стоит
# в fail_signatures -> Wait-Install объявлял провал, и круг УДАЛЯЛ игру вместе с 48 GB staging: на
# следующем круге закачка начиналась с нуля (Animallica 638850, 24.5 GB — за сутки ни одного полного
# прохода). Теперь Suspended — это НЕ провал: цикл сам возобновляет установку (steam://install), при
# этом пауза не считается прогрессом и не сбрасывает 300-секундный счётчик тишины.
$ResumeOnSuspend=$true; $ResumeEverySec=60; $MaxResumes=80; $DeadResumesMax=4
if($ui.install_wait){
  if($null -ne $ui.install_wait.resume_on_suspend){ $ResumeOnSuspend=[bool]$ui.install_wait.resume_on_suspend }
  if($null -ne $ui.install_wait.resume_every_sec){ $ResumeEverySec=[int]$ui.install_wait.resume_every_sec }
  if($null -ne $ui.install_wait.max_resumes){ $MaxResumes=[int]$ui.install_wait.max_resumes }
  if($null -ne $ui.install_wait.dead_resumes_max){ $DeadResumesMax=[int]$ui.install_wait.dead_resumes_max }
}
# 02.12: НЕДОКАЧАННУЮ ИГРУ БОЛЬШЕ НЕ УДАЛЯЕМ ПОСЛЕ ПРОВАЛА КРУГА. Steam хранит уже скачанные куски
# (02.12 appid 638850 доехал с 3.5 GB до 11.7 GB, а удаление в 08:38 обнулило всё), поэтому частичная
# закачка — ресурс, а не мусор. Держим её, пока тот же appid не провалит keep_partial_max_rounds
# кругов подряд: тогда удаляем, чтобы фильтр не залип на одной игре навсегда.
$KeepPartial=$true; $KeepPartialMaxRounds=4
if($ui.keep_partial){
  if($null -ne $ui.keep_partial.enabled){ $KeepPartial=[bool]$ui.keep_partial.enabled }
  if($null -ne $ui.keep_partial.max_rounds){ $KeepPartialMaxRounds=[int]$ui.keep_partial.max_rounds }
}
# Результат планировщика Steam, который чинит НЕ игра, а машина. 'Corrupt disk' 23.10 оказался
# повреждением NTFS на томе C: (Get-Volume C -> HealthStatus=Warning,
# OperationalStatus='Full Repair Needed'; в System-логе Ntfs id=55 «повреждение структуры
# файловой системы» и id=132 «слишком много событий восстановления»). Такого appid НЕЛЬЗЯ писать в
# steam_skip_list.csv: игра здорова, сломан диск, и по этой сигнатуре в «навсегда битые» ушла бы вся
# библиотека. Цикл обязан встать и позвать оператора.
$envFailSig=@('Corrupt disk','Disk write failure')
if(@($cfg.env_fail_signatures).Count -gt 0){ $envFailSig=@($cfg.env_fail_signatures) }
# Результат 'No Error' = успех. Именно последнее слово планировщика - единственный способ
# отличить «Steam закончил плохо и больше не попробует» от «Steam ещё работает».
$schedOkResult='^(?i)(no error|succeed)$'
# Разрешение, под которое откалиброваны ВСЕ пиксельные координаты (ui.screen_size); 0 = гейт выключен.
$scrWantW=0; $scrWantH=0; $ScrPollSec=3; $ScrBeatSec=20; $ScrEscalateSec=600; $ScrFixRetrySec=120
$script:VsResExe='C:\Program Files\VMware\VMware Tools\VMwareResolutionSet.exe'
if(@($ui.screen_size).Count -ge 2){ $scrWantW=[int]$ui.screen_size[0]; $scrWantH=[int]$ui.screen_size[1] }
if($ui.screen_wait){
  if($null -ne $ui.screen_wait.poll_sec){ $ScrPollSec=[int]$ui.screen_wait.poll_sec }
  if($null -ne $ui.screen_wait.heartbeat_sec){ $ScrBeatSec=[int]$ui.screen_wait.heartbeat_sec }
  if($null -ne $ui.screen_wait.escalate_sec){ $ScrEscalateSec=[int]$ui.screen_wait.escalate_sec }
  if($null -ne $ui.screen_wait.fix_retry_sec){ $ScrFixRetrySec=[int]$ui.screen_wait.fix_retry_sec }
}
# ---------- ДИСК: порог свободного места и чистка кэша (см. пункт 18 AGENTS.md) ----------
# Место на 80-гигабайтном диске ВМ кончается НЕ из-за игр: круг каждую и удаляет. Виновники
# другие: appcache\librarycache (по каталогу арта на КАЖДЫЙ appid библиотеки - 12.10 это 21.79 GB
# на 54 131 каталог, потому что приложений в библиотеке 51 793) плюс вечно живущие рядом
# appinfo.vdf.temp*/~RF*.TMP (12.10 - 461 MB недособранных метаданных). Раньше gate был только в
# НЕ использующемся SteamCycleForever (eternal.min_free_gb), а живой UI-цикл место не мерил вовсе:
# недокачанная на полном диске игра даёт 'Disk write failure' (он в fail_signatures) и круг
# сжигается целиком. Дешевле честно встать ДО начала закачки.
# enabled=false (требование оператора 15.10): ГЕЙТ ПО МЕСТУ ВЫКЛЮЧЕН - цикл НИКОГДА не встаёт из-за
# нехватки свободного места, оператор следит за диском сам. Остальное (trim после удаления,
# плановая чистка кэша) оставлено: оно место ОСВОБОЖДАЕТ и круг не валит, то есть только помогает.
$dgEnabled=$false
$dgMinFreeGB=8; $dgTrimEvery=10; $dgTrimLibCache=$true; $dgLibCacheAgeDays=3
$dgPurgeOrphans=$true; $dgPressureFactor=2; $dgCleanAfterUninstall=$true
$dgVolumeHealth=$true; $dgNtfsHours=24
if($ui.disk_guard){
  $dg=$ui.disk_guard
  if($null -ne $dg.enabled){ $dgEnabled=[bool]$dg.enabled }
  if($null -ne $dg.min_free_gb){ $dgMinFreeGB=[double]$dg.min_free_gb }
  if($null -ne $dg.trim_every_rounds){ $dgTrimEvery=[int]$dg.trim_every_rounds }
  if($null -ne $dg.trim_librarycache){ $dgTrimLibCache=[bool]$dg.trim_librarycache }
  if($null -ne $dg.librarycache_age_days){ $dgLibCacheAgeDays=[double]$dg.librarycache_age_days }
  if($null -ne $dg.purge_orphan_dirs){ $dgPurgeOrphans=[bool]$dg.purge_orphan_dirs }
  if($null -ne $dg.pressure_factor){ $dgPressureFactor=[double]$dg.pressure_factor }
  # 13.10, требование оператора: расчистка обязана идти ПОСЛЕ КАЖДОГО удаления игры, а не раз в
  # trim_every_rounds кругов. Дорогой обход всей библиотеки здесь не нужен — за круг удаляется один appid,
  # поэтому чистим его кэш ТОЧЕЧНО (см. Remove-LibCacheFor) плюс дешёвые temp-осколки.
  if($null -ne $dg.clean_after_uninstall){ $dgCleanAfterUninstall=[bool]$dg.clean_after_uninstall }
  # здоровье тома - ОТДЕЛЬНЫЙ гейт, не про место: повреждённый NTFS ломает коммит установки даже
  # когда свободно 80 GB. По умолчанию ВКЛЮЧЕН (выключается ui.disk_guard.volume_health=false)
  if($null -ne $dg.volume_health){ $dgVolumeHealth=[bool]$dg.volume_health }
  # за сколько часов назад искать признания NTFS в System-логе (только для СПРАВКИ оператору, сам
  # по себе он круг не валит - см. Get-NtfsDamageEvidence)
  if($null -ne $dg.ntfs_evidence_hours){ $dgNtfsHours=[int]$dg.ntfs_evidence_hours }
}
# Rounds: one round = one game (install -> run -> delete). After a round the game has playtime, so
# it drops out of the «Незапущенные» filter and the NEXT round naturally picks the next game.
$maxRounds   = if ($Rounds -gt 0) { $Rounds } elseif ($ui.rounds) { [int]$ui.rounds } else { 1 }
$roundPause  = if ($ui.round_pause_sec) { [int]$ui.round_pause_sec } else { 5 }
$stopFile    = if ($cfg.eternal -and $cfg.eternal.stop_file) { [string]$cfg.eternal.stop_file } else { '' }
# Calibration/probe modes are single-shot by design - never run them 50 times.
if ($NavOnly -or $InstallProbe -or $ConfirmNow -or $StrayNow -or $FindInstall -or $SkipPrereq -or $SteamDlg -or $ShotDlg -or $DiskNow -or $TrimNow) { $maxRounds = 1 }

# ЕДИНЫЙ лог цикла - ровно тот путь, который знают run_ui.ps1, q_tail_log.ps1, tail_ui.ps1 и AGENTS.md.
$logFile = Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
# Ротация ПО РАЗМЕРУ вместо «один запуск = один файл»: открывать 92-мегабайтный лог больно, но и
# терять историю не надо. Слишком большой файл уезжает в архив с меткой времени, рабочий путь
# начинается заново. Делает это родитель до старта ребёнка (у ребёнка файл уже маленький).
$logMaxMb = 30
if($ui.log_max_mb){ $logMaxMb=[int]$ui.log_max_mb }
try{
  if((Test-Path -LiteralPath $logFile) -and ((Get-Item -LiteralPath $logFile).Length -gt ($logMaxMb*1MB))){
    $logArch=Join-Path (Split-Path $logFile) ('steam_ui_once_log_'+((Get-Item -LiteralPath $logFile).LastWriteTime.ToString('yyyyMMdd_HHmmss'))+'.txt')
    Move-Item -LiteralPath $logFile -Destination $logArch -Force -ErrorAction Stop
    Write-Host ('  [ЛОГ] файл был больше '+$logMaxMb+' МБ, убран в архив: '+(Split-Path $logArch -Leaf))
  }
} catch { Write-Host ('  [ЛОГ] ротация не удалась: '+$_.Exception.Message) }
New-Item -ItemType Directory -Force (Split-Path $logFile) | Out-Null
New-Item -ItemType Directory -Force $shotsDir | Out-Null
New-Item -ItemType Directory -Force $refsDir  | Out-Null

# Отчёт для супервизора: ребёнок пишет КОД своего выхода в data\steam_ui_once.done на ЛЮБОМ пути -
# нормальный конец, return из одноразового режима и trap. PowerShell.Exiting срабатывает при закрытии
# runspace (exit/return/конец скрипта), т.е. покрывает все точки выхода разом. Без этого отчёта
# родитель не отличил бы «успешно закончил» от «упал» и не знал бы, перезапускать ли.
$doneFile = Join-Path $PSScriptRoot 'data\steam_ui_once.done'
$global:S40DoneFile = $doneFile
$global:S40ExitStatus = 0
$global:S40DoneReason = ''
try{ Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action { try{ [IO.File]::WriteAllText($global:S40DoneFile, [string]$global:S40ExitStatus + $(if($global:S40DoneReason){' '+$global:S40DoneReason}else{''})) }catch{} } | Out-Null }catch{}

function Log($m){
  $l=((Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+'  '+$m)
  # ФАЙЛ ПЕРВЫМ, консоль второй: если окно цикла поймает выделение текста (см. S40CON выше),
  # Write-Host встанет на минуты - и раньше в такие минуты молчала бы вся правда о круге.
  # Теперь лог-файл продолжает расти, а простой вывода видно постфактум той же строкой.
  Write-LogFile $l
  $csw=[System.Diagnostics.Stopwatch]::StartNew()
  try{ Write-Host $l }catch{}
  $csw.Stop()
  if($csw.Elapsed.TotalSeconds -ge 3){
    Write-LogFile ('  ВНИМАНИЕ: вывод в консоль встал на '+[Math]::Round($csw.Elapsed.TotalSeconds)+' с - окно цикла было в режиме выделения/паузы.')
  }
}
# Запись в лог НЕ должна ронять цикл: обычный Add-Content бросает исключение, если в эту секунду
# файл держит другой процесс (твей/IDE/антивирус/вторая копия цикла) — ровно так в 15:20:50
# умерли все 50 кругов на пустом месте. Пишем с FileShareReadWrite и короткими ретраями, а при
# полном неуспехе только предупреждаем в консоль.
function Write-LogFile([string]$l){
  for($t=1;$t -le 4;$t++){
    try{
      $fs=[System.IO.File]::Open($logFile,[System.IO.FileMode]::Append,[System.IO.FileAccess]::Write,[System.IO.FileShare]::ReadWrite)
      try{ $sw=New-Object System.IO.StreamWriter($fs,(New-Object System.Text.UTF8Encoding($true))); $sw.WriteLine($l); $sw.Flush(); $sw.Dispose() } finally { $fs.Dispose() }
      return
    } catch { Start-Sleep -Milliseconds 250 }
  }
  Write-Host ('  (в лог-файл не записано, он занят: '+(Split-Path $logFile -Leaf)+') '+$l)
}
Log ('=== запуск: процесс '+$elevState+' (нужен High IL для кликов по окнам «Компоненты Windows»/Fondue) ===')
# Оператор обязан видеть в логе, что именно произошло с консолью: «выключен» = клик мышью в окне
# цикла больше не поставит круг на паузу; «не получилось» = не трогать окно цикла мышью и смотреть
# прогресс через tail_ui.ps1.
$consoleFixTxt=if($script:ConsoleModeNote -match 'quickedit_off=true'){'QuickEdit ВЫКЛЮЧЕН'}elseif($script:ConsoleModeNote -match 'no_console'){'окна консоли нет (вывод перенаправлен) - снимать нечего'}else{'QuickEdit НЕ снят: '+$script:ConsoleModeNote+' - не выделяй текст мышью в окне цикла, смотри через tail_ui.ps1'}
Log ('  консоль: '+$consoleFixTxt+' ('+$script:ConsoleModeNote+')')
# Метка версии кода, крутящегося в этом окне. Нужна она вот зачем: PowerShell читает скрипт ОДИН
# раз при старте, поэтому правки в файле НЕ влияют на уже запущенный цикл, и по логам невозможно
# понять, старый код висит или новый (08.10 и 09.10: «починили», а оператор всё это время гонял
# доисторическую сборку). В логе должна быть СТРОКА НИЖЕ - если её нет, цикл не перезапускали.
$S40BuildTag='2026.12.07-1: STEP6 БОЛЬШЕ НЕ ПАДАЕТ НА ПЕРВОМ HEARTBEAT / 07.12 цикл 5 часов гонял Apex (appid=1172470) по кругу: STEP5 ставил установку, через ~30 с Wait-Install падал с ошибкой «Имя if не распознано как имя командлета», круг считался проваленным, провал удалял игру, следующий круг качал её заново с нуля - на 24 ГБ это никогда не сходилось. Причина: PowerShell 5.1 не принимает инлайновый if КАК ВЫРАЖЕНИЕ внутри конкатенации строк (строка парсится, но падает в рантайме); в heartbeat стояло сложение строки с инлайновым if. Теперь условие считается ДО строки, в отдельной переменной stallNote. Остальные 7 мест с if в строке используют подвыражение в круглых скобках и работают - тронут только сломанный. Плюс к 03.12: гейт владельца окна в blue_btn.ps1, скрытие своей консоли, починка настроек задачи по признаку «процесс админ» вместо ключа -AlreadyElevated. /''2026.12.03-1: СКАН КНОПОК ПРИНАДЛЕЖИТ STEAM, А НЕ КТО УГОДНО (гейт владельца окна) / 03.12 круг 2 в 21:16-21:18 кликнул @1007,465 размером 97x52 ДВАЖДЫ и установка не началась: скан читает ЭКРАН, а поверх Steam стояло чужое окно (консоль/IDE/терминал), и «синяя кнопка» была синим текстом чужого окна. Ensure-OnTop отрапортовывал «наверху=да», потому что GetForegroundWindow() про перекрытие ничего не говорит. ТЕПЕРЬ blue_btn.ps1 получает hwnd окна Steam ([BLUE]::SetSteamWindow) и перед принятием кандидата спрашивает у Windows WindowFromPoint: блок, нарисованный НЕ окном Steam (и не его потомком), отбрасывается. Проверено вживую на живой Steam: гейт=Steam -> настоящая кнопка @391,431 193x46 ПРИНЯТА; гейт=консоль -> та же кнопка ОТБРОШЕНА; гейт=мусорный hwnd -> отброшена. Офлайн-регрессия по всем 257 скриншотам не изменилась (FindOnFile гейт не применяет - там нет окон). Плюс: своё окно консоли цикла сворачивается на время работы (владелец окна - сам цикл, консоль у терминала оператора - нет: свернули бы терминал), клик по точке под СВОЕЙ консолью отменяется, а в лог пишется реальный владелец точки. / 2026.12.02-1: БОЛЬШАЯ ЗАКАЧКА ДОЖИВАЕТ ДО КОНЦА / большая синяя кнопка на странице игры — тумблер «пауза/продолжить»: клик по ней во время активной докачки ставит обновление на паузу (content_log: update canceled : Disabled (Suspended)), поэтому STEP5 больше НЕ кликает, когда закачка уже идёт (Test-DownloadActive по свежим записям steamapps\downloading); Wait-Install распознаёт Suspended/Update Paused ДО fail_signatures, не считает паузу прогрессом и снимает её кликом (resume_every_sec/max_resumes/dead_resumes_max) — steam://install паузу НЕ снимает, проверено 02.12; провал круга больше не удаляет недокачанную игру (ui.keep_partial: Steam продолжает с уже скачанного, удаление только после max_rounds кругов подряд); install_timeout_sec 1800 -> 7200 с, потому что 24.5 ГБ на 66 Мбит/с это ~50 минут. / 2026.10.24-2: GREEN PLAY BUTTON MEANS THE GAME IS INSTALLED / Select-TargetAppid no longer takes $own[0] (lowest appid) blindly: with several leftover manifests on disk it now PREFERS the fully-installed ones (bit 0x04), because the game actually open on the page is the one showing the green PLAY button (24.10: disk held broken 2438150 StateFlags=1538 + installed 3235770 + installed 683930 "A Wonder"; STEP4 clicked "A Wonder" but the old code tracked the broken 2438150, hunted a BLUE INSTALL button that does not exist on an installed game, and failed every round) / a DEAD leftover (manifest present, no bit 4, no blue INSTALL button, Steam accepts the URI but never queues it, no active download) is now UNINSTALLED and the round counts as processed, so the corrupt-disk remnant stops being a permanent first-row blocker; skip-list untouched (the game is fine, the disk was the fault) / Earlier: 2026.10.24-1: STALE CORRUPT-DISK VERDICT MUST NOT BLOCK AFTER CHKDSK / STEP5 pre-check now asks Get-Volume BEFORE stopping: if the volume is Healthy (or unmeasurable), the scheduler verdict is treated as STALE (disk was repaired since the failure), the cycle clicks INSTALL to re-schedule the appid and lets Steam retry; only a CURRENTLY unhealthy volume triggers the immediate envfail stop (24.10: operator ran chkdsk, volume is Healthy, but the old 19:57 verdict from 23.10 was still the "last word" for appid 2438150, so the pre-check stopped the run before trying anything). Earlier: 2026.10.23-3: STEAM SAYS "I GAVE UP" - CYCLE MUST BELIEVE HIM / Wait-Install reads the terminal scheduler verdict from content_log ("scheduler finished : removed from schedule (result X, state 0xN)"): any result other than "No Error" means Steam DROPPED the appid and NOTHING will ever land on disk until it is re-scheduled, so the wait leaves at once instead of burning 1800 s (23.10 appid 2438150: commit failed with "(Corrupt disk)", Steam removed it from the schedule at 19:57:23, the cycle re-issued steam://install twice and then waited 30 min for an install Steam уже отменил) / Test-DownloadActive no longer trusts the mere existence of steamapps\downloading\<appid>: after a failed commit that folder stays as a 450 MB corpse (mtime frozen at 19:57:23) and used to keep the stall detector blind forever - now the dir must have FRESH writes (ui.install_wait.staging_fresh_sec) / Wait-Install only counts movement caused by OUR appid (a content_log line about it or its shared-depot owner, a StateFlags change, fresh staging writes); unrelated Steam log lines used to reset the stall clock forever / disk results ("Corrupt disk", "Disk write failure" - top-level env_fail_signatures, next to fail_signatures) are an ENVIRONMENT fault, never a per-game one: they return "envfail:" which stops the whole run with code 0 and tells the operator to chkdsk the volume, instead of skip-listing a HEALTHY game (that would eventually skip-list the entire catalogue) / new pre-round gate Test-VolumeHealthy: Get-Volume reports "Warning / Full Repair Needed" for the damaged NTFS before a single byte is written (23.10: the damage was there since 00:35, System log Ntfs id=55/132, while the cycle kept running all day) / -DiskNow prints the volume health too / NTFS ADMITS THE DAMAGE EVEN AFTER IT REPAIRED THE VOLUME ONLINE: Get-NtfsDamageEvidence reads the System log (Ntfs id=55 corruption, Microsoft-Windows-Ntfs id=98 "take the volume offline and run CHKDSK /F", id=132 too many recovery events) for the last ui.install_wait.ntfs_evidence_hours and the cycle prints it in the disk report and in the stop text - REPORT ONLY, it never stops a round, because the volume may genuinely be repaired already while the id=98 request lives on until an offline check (23.10: by 20:30 Get-Volume said "Healthy" again after repairing itself at 19:56:56, so the health gate alone would have stayed silent, while the OS had been asking for CHKDSK /F since 07:10 - 27 s before the commit failure) / the accent scanner takes a MINIMUM BLOCK HEIGHT (blue_btn.ps1 minH parameter, ui.install_wait.dialog_min_button_h=22, phases.game_page accentButton min_h=24): the old hard 14 px floor let a 119x14 blue TEXT line pass as the install dialog button and the cycle clicked @852,576 at 19:59:14 - a thin block is now skipped and the scan keeps looking. Earlier: 2026.10.23-2: HONEST SCREEN-GATE WAIT CLOCK / heartbeat гейта разрешения пишет РЕАЛЬНОЕ время стояния ([SCRGATE WAIT] N s), а не обнуляемый счётчик (23.10: 5 часов подряд «прошло 21 с» с 12:33 до 17:53 - по логу было нельзя отличить «ждём» от «зависло») / через ui.screen_wait.escalate_sec ровно одна строка [SCRGATE STALE] с прямым советом: правка ui.screen_size живой цикл не лечит (конфиг читается на старте) - обнови и ПЕРЕЗАПУСТИ / все строки гейта несут ASCII-теги [SCRGATE ALERT|WAIT|STALE|OK], чтобы их можно было грести ASCII-паттерном / Earlier: 2026.10.23-1: INSTALL-START PROOF + SCREEN GATE + URI ONLY AS SECOND WAY / успех установки меряется не только новым манифестом: Get-QueuedAppids+Wait-InstallStart читают очередь установки из content_log Steam (на докачке нового манифеста не бывает НИКОГДА) / если синяя «УСТАНОВИТЬ» по цвету не найдена — по фиксированной точке НЕ бьём вовсе (22.10: так клик уходил в «Страница в магазине»/«ДОСТИЖЕНИЯ» и провал «в саму игру») / диаложная кнопка: минимальная ширина ui.install_wait.dialog_min_button_w и бюджет кликов по одной точке dialog_max_clicks_same / гейт разрешения ui.screen_size: Wait-ScreenCalibrated перед ЛЮБЫМ калиброванным кликом, на каждом тике ожидания установки и на старте круга — алерт и ждём, ничего не чиним и не пересчитываем / Start-InstallByUri — ВТОРОЙ способ и только при достоверном appid / круг переключает appid на тот, что реально поставил в очередь Steam (23.10: вели 2438150, Steam качал 1507480) / фаза game_page требует широкую акцентную кнопку вместо серого эталона. Earlier: 2026.10.14-1: KILL-TREE BEFORE UNINSTALL (14.10, appid=4791120 Road Of Life Demo): Steam confirms a launch with ONE pid (its own stub), launcher-style games keep the real engine alive as a CHILD process, so "kill the game" left the app RUNNING and Steam silently refused the uninstall (3 confirmed "Удаление" dialogs, manifest intact, round failed) / new Get-GameProcAll (install dir + descendants by ParentProcessId, never the Steam client) + Stop-GameProcs (kill rounds, VERIFY nothing of the game is left, returns bool) / STEP8 gate: never call Do-Uninstall on a running game / STEP7 kills the whole tree and aborts the round fast if it cannot / STEP7 clears leftover game processes BEFORE steam://run so a stale process can no longer "confirm" a launch Steam never made (WaitingPrevProcess) / Do-Uninstall sweeps stale " "Удаление" windows before each attempt (they used to cascade +10px) and diagnoses "confirmed but not removed" by re-checking the game processes. Earlier: 2026.10.13-2 NO-BULLWAIT + CLEAN-EACH-ROUND: Test-Installed accepts a shared-depot shell with NO own depots when every content owner is Fully Installed / Wait-Install leaves after ui.install_wait.stall_sec of silence / STEP5 treats "no INSTALL button and nothing downloading" as installed / STEP8 + skip-rounds run Invoke-PostUninstallClean right after every uninstall / game with no .exe anywhere = skip-listed and uninstalled / cycle stops with code 0 if the first filter row is already skip-listed. Earlier: DISK GUARD (ui.disk_guard) + install ONLY by clicking INSTALL + StateFlags bitmask + round appid = real product + wall-clock waits + KillQuickEdit + playPids + non-blocking title reads + ONE WMI process snapshot + launch confirmed by console_log ProcID'
Log ('  CODE BUILD: '+$S40BuildTag)
# ---------- САМОПОЧИНКА ЗАДАЧИ ПЛАНИРОВЩИКА ----------
# 03.12: цикл умер ТИХО (LastTaskResult=3221225786 = 0xC000013A) в 20:40:58 и снова в 20:53:27, и
# ни супервизор, ни ребёнок ничего не дописали - 0 строк [СУПЕРВИЗОР] в логе за 11060 строк.
# 0xC000013A = CTRL_C/Ctrl+Break, т.е. задачу ОСТАНОВИЛИЛИ, а не уронили. У задачи Steam40k-UI были
# выставлены StopIfGoingOnBatteries=True и DisallowStartIfOnBatteries=True (дефолт Register-
# ScheduledTask), хотя register_startup.ps1 с 01.12 их выключает: задачу просто НИ РАЗУ не
# перерегистрировали. На десктопе без батареи флаг выглядит безобидным, но StopIfGoingOnBatteries
# означает "УБИТЬ ЗАДАЧУ, КОГДА СИСТЕМА ПЕРЕШЛА НА БАТАРЕЮ" - и на любой машине с батареей (или там,
# где ОС сообщает об её наличии) цикл умирал на ровном месте, без единой строчки в логе.
# Починить это из обычного (не повышенного) процесса нельзя: Register-ScheduledTask требует админа.
# А вот ПОВЫШЕННЫЙ процесс (он и так админ) может - поэтому он чинит настройки задачи сам, при старте.
# ВАЖНО (03.12): условие - «процесс АДМИН», а НЕ «передан ключ -AlreadyElevated». Задача
# Steam40k-UI зарегистрирована с RunLevel=Highest, поэтому процесс, который её запустил, УЖЕ
# админ, но ключа -AlreadyElevated не получил (его ставит только самостоятельное повышение).
# При старой проверке по ключу починка молча НЕ выполнялась - ровно то, что и случилось
# 03.12 21:34: цикл стартовал с новым кодом, а флаги батареи в задаче остались включены.
if($isAdmin){
  try{
    $tk=Get-ScheduledTask -TaskName 'Steam40k-UI' -ErrorAction Stop
    $need=($tk.Settings.StopIfGoingOnBatteries -eq $true) -or ($tk.Settings.DisallowStartIfOnBatteries -eq $true) -or ([int]$tk.Settings.RestartCount -lt 1)
    if($need){
      $ns=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
            -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
            -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 5)
      Set-ScheduledTask -TaskName 'Steam40k-UI' -Settings $ns -ErrorAction Stop | Out-Null
      Log '  ПОЧИНИЛ задачу Steam40k-UI: выключил StopIfGoingOnBatteries/DisallowStartIfOnBatteries и включил RestartCount=3 (иначе задача могла тихо убить цикл и больше не поднять его)'
    } else {
      Log '  задача Steam40k-UI уже в порядке (флаги батареи выключены, RestartCount=3)'
    }
  }catch{ Log ('  не смог починить настройки задачи Steam40k-UI: '+$_.Exception.Message+' - цикл может тихо умереть на смене питания') }
}
# ---------- ОДИН ЦИКЛ = ОДНО ОКНО: самозачистка параллельных копий ----------
# Проверено 2026-10-08: из-за старого висящего родителя и нового запуска крутилось СРАЗУ ДВА
# повышенных цикла (два окна дергали один Steam). Не-повышенный родитель убить повышенного ребёнка
# НЕ может (граница целостности UIPI), поэтому добивать дублей обязан САМ повышенный ребёнок -
# только он видит и CommandLine чужих повышенных процессов, и права на Kill.
if($AlreadyElevated){
  $dups=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -match '-AlreadyElevated' -and ([int]$_.ProcessId) -ne $PID })
  foreach($d in $dups){
    try{ (Get-Process -Id ([int]$d.ProcessId) -ErrorAction Stop).Kill()
         Log ('УБИЛ параллельный повышенный цикл pid='+$d.ProcessId+' - должен быть ровно ОДИН (иначе два окна воюют за один Steam)') }
    catch{ Log ('НЕ смог убить параллельный повышенный цикл pid='+$d.ProcessId+': '+$_.Exception.Message+' - нужен повышенный killcycle.ps1') }
  }
  if($dups.Count -gt 0){ Start-Sleep -Seconds 2 }
}
# Watchdog: ребёнок уходит, если его супервизор-родитель умер (закрыт/убит). Иначе остался бы
# бесконтрольный круг, а следующий старт поднял бы ВТОРОЙ - те самые параллельные окна.
# PID родителя приходит ЯВНЫМ аргументом, а не автоматической $ParentPid: та могла бы указать на
# промежуточный сервис повышения, и ребёнок «хоронил» бы родителя на пустом месте.
function Test-SupervisorAlive{
  if($ParentPid -le 0){ return $true }
  return [bool](Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)
}
# Русские описания фаз для сообщений "жду/дождался"
$phaseRu = @{ library_open='открыта БИБЛИОТЕКА'; never_filter='включён фильтр «Незапущенные»'; game_page='загрузилась страница игры' }

# ---------- emergency screenshot ----------
function Shot([string]$tag){
  $b=[System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp=New-Object System.Drawing.Bitmap($b.Width,$b.Height)
  $g=[System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size)
  $p=Join-Path $shotsDir ((Get-Date -Format 'yyyyMMdd_HHmmss_')+$tag+'.png')
  $bmp.Save($p,[System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose();$bmp.Dispose()
  return $p
}
trap {
  $msg = $_.Exception.Message
  Write-Host ('АВАРИЯ: ' + $msg)
  $p = try { Shot 'ABORT' } catch { '' }
  try { Log ('АВАРИЯ: ' + $msg + '  скриншот места ошибки: ' + $p) } catch {}
  Write-Host ('ПРЕРВАНО. Скриншот для разбора: ' + $p)
  $global:S40ExitStatus=1
  try{ [IO.File]::WriteAllText($doneFile,'1') }catch{}
  exit 1
}

# ---------- СВОЁ ОКНО КОНСОЛИ: СВОРАЧИВАТЬ НА ВРЕМЯ РАБОТЫ (03.12) ----------
# Разбор настоящего провала STEP5 в круге 2 приведён у Restore-CycleConsole/Ensure-CycleConsoleHidden.
# Здесь решается, МОЖНО ли вообще трогать своё окно: у elevated-цикла владелец консоли - он сам
# (окно 1244x873 в левом верхнем углу, см. data\shots\20261203_211821_R2P1_FAIL.png). Но если окно
# открыто из ТЕРМИНАЛА ОПЕРАТОРА, консоль у окна и терминала ОДНА и та же, и SW_MINIMIZE свернул бы
# терминал оператора - поэтому предка проверяем по WMI и при чужом терминале не трогаем окно вовсе.
$script:HideConsole=$false
$script:ConsoleHid=$false
if($AlreadyElevated -and [NAT]::Console() -ne [IntPtr]::Zero){
  $termOwner=''
  try{
    $me=Get-CimInstance Win32_Process -Filter ("ProcessId="+$PID) -ErrorAction Stop
    $ppid=[int]$me.ParentProcessId
    for($k=0;$k -lt 4 -and $ppid -gt 0;$k++){
      $par=Get-CimInstance Win32_Process -Filter ("ProcessId="+$ppid) -ErrorAction SilentlyContinue
      if(-not $par){ break }
      $pn=[string]$par.Name
      if($pn -match '^(WindowsTerminal|wt|conhost|OpenConsole|cmd|bash|sh|mintty|ConEmu|Code|devenv|phpstorm|idea|pycharm|powershell|pwsh)\.exe$'){ $termOwner=$pn; break }
      $ppid=[int]$par.ParentProcessId
    }
  }catch{ Log ('  не смог определить владельца консоли: '+$_.Exception.Message) }
  if($termOwner -ne ''){
    Log ('  своё окно консоли НЕ сворачиваю: консоль принадлежит «'+$termOwner+'» (окно общее с терминалом оператора)')
  } else {
    $script:HideConsole=$true
    Log '  своё окно консоли буду держать свёрнутым: иначе оно всплывает поверх Steam и скан читает синий текст консоли вместо кнопок Steam (провал STEP5 03.12 21:16)'
  }
}
# Перед сном/выходом окно возвращаем: свёрнутая консоль цикла не должна остаться «пропавшей».
# Вешаемся на ТОТ ЖЕ движок PowerShell.Exiting, что пишет steam_ui_once.done (он покрывает все
# точки выхода разом); отдельный реестр обработчиков не нужен. Модуль NAT к этому моменту уже
# загружен (Add-Type стоит выше), а если нет - try/catch оставит выход циклу.
try{ Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action { try{ if([NAT]::Console() -ne [IntPtr]::Zero -and [NAT]::ConsoleMinimized()){ [void][NAT]::ShowWindow([NAT]::Console(),9) } }catch{} } | Out-Null }catch{}

# ---------- pixel/region primitives (AutoIt analogs) ----------
function Get-RegionBmp([int]$x,[int]$y,[int]$w,[int]$h){
  $bmp=New-Object System.Drawing.Bitmap($w,$h)
  $g=[System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x,$y,0,0,(New-Object System.Drawing.Size($w,$h)))
  $g.Dispose(); return $bmp
}
function Get-ColorAt([int]$x,[int]$y){
  $bmp=Get-RegionBmp $x $y 1 1; $c=$bmp.GetPixel(0,0); $bmp.Dispose()
  return @{ r=[int]$c.R; g=[int]$c.G; b=[int]$c.B; hex=('0x{0:X2}{1:X2}{2:X2}' -f $c.R,$c.G,$c.B) }
}
function Convert-HexToRgb([string]$hex){
  $hex=($hex -replace '^0x','') -replace '^#',''
  return @{ r=[Convert]::ToInt32($hex.Substring(0,2),16); g=[Convert]::ToInt32($hex.Substring(2,2),16); b=[Convert]::ToInt32($hex.Substring(4,2),16) }
}
function Test-ColorAt([int]$x,[int]$y,[string]$expect,[int]$tol){
  $c=Get-ColorAt $x $y; $e=Convert-HexToRgb $expect
  $ok=([Math]::Abs($c.r-$e.r)-le $tol -and [Math]::Abs($c.g-$e.g)-le $tol -and [Math]::Abs($c.b-$e.b)-le $tol)
  return @{ ok=$ok; found=$c.hex; want=$expect }
}
function Find-ColorInRect([int]$x,[int]$y,[int]$w,[int]$h,[string]$expect,[int]$tol){
  $e=Convert-HexToRgb $expect; $bmp=Get-RegionBmp $x $y $w $h
  try {
    for($py=0;$py -lt $h;$py++){ for($px=0;$px -lt $w;$px++){
      $c=$bmp.GetPixel($px,$py)
      if([Math]::Abs($c.R-$e.r)-le $tol -and [Math]::Abs($c.G-$e.g)-le $tol -and [Math]::Abs($c.B-$e.b)-le $tol){ return @{ x=$x+$px; y=$y+$py } }
    } }
    return $null
  } finally { $bmp.Dispose() }
}
function Test-RegionMatch([int]$x,[int]$y,[int]$w,[int]$h,[string]$refPath,[int]$tol,[double]$minSim){
  if(-not (Test-Path $refPath)){ throw "reference image missing: $refPath - run: -Capture <phase> while that view is on screen" }
  $cur=Get-RegionBmp $x $y $w $h
  $ref=New-Object System.Drawing.Bitmap $refPath
  try {
    $rw=[Math]::Min($w,$ref.Width); $rh=[Math]::Min($h,$ref.Height)
    $sx=[Math]::Max(1,[int]($rw/80)); $sy=[Math]::Max(1,[int]($rh/40))
    $m=0;$t=0
    for($py=0;$py -lt $rh;$py+=$sy){ for($px=0;$px -lt $rw;$px+=$sx){
      $a=$cur.GetPixel($px,$py); $b=$ref.GetPixel($px,$py); $t++
      if([Math]::Abs($a.R-$b.R)-le $tol -and [Math]::Abs($a.G-$b.G)-le $tol -and [Math]::Abs($a.B-$b.B)-le $tol){ $m++ }
    } }
    $sim=100.0*$m/[Math]::Max(1,$t)
    return @{ sim=[math]::Round($sim,1); ok=($sim -ge $minSim) }
  } finally { $cur.Dispose(); $ref.Dispose() }
}
# Steam CEF dialog affirmative button is blue (gradient ~0x2E7BDD..0x3897EB), the button of the
# separate Steam dialog windows is green (#769505). Сам скан вынесен в blue_btn.ps1 как КОМПИЛИРУЕМЫЙ
# C# и общая точка входа для офлайн-теста test_btn.ps1: тот же перебор пикселей на PowerShell
# (GetPixel или буфер LockBits через функцию) занимал 215 СЕКУНД на прямоугольнике диалога, где
# кнопки нет - из-за этого каждый цикл «жду» висел минутами.
. (Join-Path $PSScriptRoot 'blue_btn.ps1')
# Core scan: the affirmative button is the LOWEST DENSE accent block (алгоритм и пороги — в
# blue_btn.ps1). mode: 0 = только синий, 1 = только зелёный, 2 = синий ИЛИ зелёный.
# Возвращает @{x;y;w;h} в ЭКРАННЫХ координатах или $null.
function Find-AccentButtonInRect([int]$x0,[int]$y0,[int]$w,[int]$ht,[int]$minW=60,[int]$maxW=300,[int]$mode=0,[int]$minH=14,[IntPtr]$owner=[IntPtr]::Zero){
  if($w -le 10 -or $ht -le 10){ return $null }
  # 03.12: передаём сканеру ОКНО-ВЛАДЕЛЕЦА - скан читает экран, и блок, нарисованный ЧУЖИМ окном
  # (IDE/терминал/своя консоль), не является кнопкой Steam. Гейт внутри blue_btn.ps1 отбрасывает
  # такие блоки по WindowFromPoint. owner по умолчанию = главное окно Steam; для ОТДЕЛЬНОГО окна-
  # диалога Steam (класс SDL_app, «Специальные предложения» и т.п.) передаётся его hwnd.
  $oh=$owner
  if($oh -eq [IntPtr]::Zero){ $oh=[NAT]::Find(@('Steam')) }
  if($oh -ne [IntPtr]::Zero){ [void][BLUE]::SetSteamWindow($oh) } else { [void][BLUE]::ClearSteamWindow() }
  $a=[BLUE]::FindOnScreen($x0,$y0,$w,$ht,$minW,$maxW,$mode,$minH)
  [void][BLUE]::ClearSteamWindow()
  if($null -eq $a){ return $null }
  return @{ x=[int]$a[0]; y=[int]$a[1]; w=[int]$a[2]; h=[int]$a[3] }
}
function Find-AccentButtonInWindow($hwnd,[int]$mode=0){
  if($null -eq $hwnd -or $hwnd -eq [IntPtr]::Zero){ return $null }
  $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($hwnd,[ref]$r)
  if($r.left -lt 0){ return $null }
  # 03.12: владелец пикселей - САМО это окно-диалог (не главное окно Steam)
  return Find-AccentButtonInRect $r.left $r.top ($r.right-$r.left) ($r.bottom-$r.top) 60 300 $mode 14 $hwnd
}
# ПЕРЕД ЛЮБЫМ пиксельным сканом окно Steam обязано РЕАЛЬНО быть передним: GetWindowRect о
# перекрытии молчит, и в rect попадут пиксели чужого окна (IDE/терминал). Проверено 23.10 по
# скриншотам падающего круга (data\shots\20261023_072214_R1P1_FAIL.png и ...\20261023_120138_R1P2_FAIL.png):
# окно PhpStorm стоит ПОВЕРХ развёрнутого Steam ровно там, где на странице игры кнопка
# «УСТАНОВИТЬ» - скан честно рапортует «синей кнопки нет», хотя страница игры открыта и видна слева.
# Дешёвая проверка: сначала просто GetForegroundWindow, и только если это НЕ Steam - поднимаем (Ensure-OnTop).
function Test-SteamFront([string]$where){
  $h=[NAT]::Find(@('Steam'))
  if($h -eq [IntPtr]::Zero){ return @{ h=[IntPtr]::Zero; top=$false } }
  if([NAT]::GetForegroundWindow() -eq $h){ return @{ h=$h; top=$true } }
  $ok=Ensure-OnTop $h 'Steam'
  if(-not $ok){ Log ('  ВНИМАНИЕ: скан «'+$where+'» идёт при чужом переднем плане — в прямоугольнике Steam лежат пиксели другого окна') }
  return @{ h=$h; top=$ok }
}
# Install/EULA dialogs are CEF overlays INSIDE the MAIN Steam window: scan ui.dialog_scan_rect
# interpreted RELATIVE TO THE STEAM WINDOW and clamped to it, so pixels of other apps are never
# picked up. The rect must reach the bottom of the dialog - the EULA («Пользовательское соглашение»)
# button «Принять» sits much lower than the plain install-confirm button.
function Find-DialogBlueButton{
  $fr=Test-SteamFront 'скан синей кнопки диалога'
  $h=$fr.h
  if($h -eq [IntPtr]::Zero){ return $null }
  $wr=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$wr)
  if($wr.left -lt 0){ return $null }   # minimized -> no dialog visible
  $x0=[Math]::Max($wr.left,  $wr.left+$drX)
  $y0=[Math]::Max($wr.top,   $wr.top +$drY)
  $x1=[Math]::Min($wr.right, $wr.left+$drX+$drW)
  $y1=[Math]::Min($wr.bottom,$wr.top +$drY+$drH)
  # 23.10: отдельный порог ширины (ui.install_wait.dialog_min_button_w). Со старым 60 px цикл в
  # 06:33:51 принял за кнопку диалога синий блок 68x32 и кликнул по тексту СТРАНИЦЫ.
  # Порог высоты (dialog_min_button_h) - от того же текста: 119x14 в 19:59:14.
  return Find-AccentButtonInRect $x0 $y0 ($x1-$x0) ($y1-$y0) ([Math]::Max($btnWmin,$DlgBtnMinW)) $btnWmax 0 $DlgBtnMinH
}
# Кнопка «УСТАНОВИТЬ» на СТРАНИЦЕ ИГРЫ тоже синяя - ищем её по ЦВЕТУ, а не по фиксированной точке:
# высота шапки страницы зависит от игры, а промах на несколько пикселей молча стоит всего круга
# (клик уходит в фон и STEP5 ждёт 45 с впустую). Полоса поиска - вокруг ui.install_button.
function Find-InstallButton{
  $fr=Test-SteamFront 'поиск кнопки «УСТАНОВИТЬ» на странице игры'
  $h=$fr.h
  if($h -eq [IntPtr]::Zero){ return $null }
  $wr=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$wr)
  if($wr.left -lt 0){ return $null }   # свернуто - на странице ничего не видно
  $x0=[Math]::Max($wr.left,  $wr.left+$inX-120)
  $y0=[Math]::Max($wr.top,   $wr.top +$inY-45)
  $x1=[Math]::Min($wr.right, $wr.left+$inX+200)
  $y1=[Math]::Min($wr.bottom,$wr.top +$inY+55)
  return Find-AccentButtonInRect $x0 $y0 ($x1-$x0) ($y1-$y0) $btnWmin $btnWmax 0 $DlgBtnMinH
}

# ---------- phase evaluation + wait (returns bool; caller decides repair) ----------
# 'accentButton' - ДОКАЗАТЕЛЬСТВО, что на экране страница ИГРЫ, а не магазин/библиотека/логин:
# rect трактуется ОТНОСИТЕЛЬНО окна Steam (как ui.dialog_scan_rect), и в этой полосе обязан лежать
# СПЛОШНОЙ акцентный блок шириной >= min_w (mode 2 = синий ИЛИ зелёный). На странице игры это
# «УСТАНОВИТЬ» (замерено 221x46, 193x46) или «ИГРАТЬ» у уже стоящей игры; на других экранах такого
# блока в этих координатах нет. Нужно потому, что прежняя проверка game_page сверялась с
# data\refs\game_page.png - однородной тёмно-серой полосой, дающей sim=100% на ЛЮБОМ тёмном фоне.
function Test-PhaseCheck($ph){
  # фазы читаются по ЭКРАННЫМ пикселям (rect'ы абсолютные или относительные окна): пока поверх Steam
  # стоит чужое окно, ответ будет про чужое окно - отсюда и ложные «страница игры открыта», и ложные
  # «фильтр не применён»
  [void](Test-SteamFront ('проверка фазы ('+[string]$ph.check+')'))
  switch($ph.check){
    'accentButton'{
      # 03.12: ВАЖНО - скан читает ЭКРАН, поэтому перед ним Steam ОБЯЗАН быть на переднем плане.
      # Иначе скан честно найдёт чужую синюю кнопку (23.10: PhpStorm поверх Steam ровно там, где
      # «УСТАНОВИТЬ»). Test-SteamFront поднимает окно Steam, если оно не впереди.
      $rc=@($ph.rect)
      $fr=Test-SteamFront 'скан акцентной кнопки (фаза game_page)'
      $h=$fr.h
      if($h -eq [IntPtr]::Zero){ return @{ ok=$false; detail='accentButton: окна Steam нет' } }
      if(-not $fr.top){ return @{ ok=$false; detail='accentButton: Steam НЕ на переднем плане - пиксели в полосе могут быть чужими, ждём' } }
      $wr=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$wr)
      if($wr.left -lt 0){ return @{ ok=$false; detail='accentButton: окно Steam свёрнуто' } }
      $ax=[Math]::Max($wr.left, $wr.left+[int]$rc[0]); $ay=[Math]::Max($wr.top, $wr.top+[int]$rc[1])
      $bx=[Math]::Min($wr.right, $wr.left+[int]$rc[0]+[int]$rc[2]); $by=[Math]::Min($wr.bottom,$wr.top +[int]$rc[1]+[int]$rc[3])
      $mw=if($null -ne $ph.min_w){[int]$ph.min_w}else{100}
      $xw=if($null -ne $ph.max_w){[int]$ph.max_w}else{320}
      $md=if($null -ne $ph.mode){[int]$ph.mode}else{2}
      # min_h по умолчанию 14 = прежнее поведение; в конфиге ставится реальный порог текстовой строки
      $mh=if($null -ne $ph.min_h){[int]$ph.min_h}else{14}
      $ab=Find-AccentButtonInRect $ax $ay ($bx-$ax) ($by-$ay) $mw $xw $md $mh
      $det=if($ab){ 'акцентная кнопка @'+$ab.x+','+$ab.y+' размером '+$ab.w+'x'+$ab.h } else { 'широкого ('+$mw+'+ px, высокого '+$mh+'+ px) акцентного блока в полосе ['+($rc -join ',')+'] НЕТ - это НЕ страница игры' }
      return @{ ok=($null -ne $ab); detail=$det }
    }
    'color'{ $r=Test-ColorAt ([int]$ph.x) ([int]$ph.y) ([string]$ph.expect) ([int]$ph.tol)
             return @{ ok=$r.ok; detail=('color@'+$ph.x+','+$ph.y+' want '+$r.want+' got '+$r.found) } }
    'region'{ $rc=@($ph.rect); $path=Join-Path $refsDir ([string]$ph.ref)
              $r=Test-RegionMatch ([int]$rc[0]) ([int]$rc[1]) ([int]$rc[2]) ([int]$rc[3]) $path ([int]$ph.tol) ([double]$ph.min_sim)
              return @{ ok=$r.ok; detail=('ref='+$ph.ref+' sim='+$r.sim+'% (min '+$ph.min_sim+'%)') } }
    'pixelSearch'{ $rc=@($ph.rect); $p=Find-ColorInRect ([int]$rc[0]) ([int]$rc[1]) ([int]$rc[2]) ([int]$rc[3]) ([string]$ph.expect) ([int]$ph.tol)
                   return @{ ok=($null -ne $p); detail=('pixelSearch '+$ph.expect+' in rect ['+($rc -join ',')+']') } }
    default { throw ("phase check has bad 'check': "+$ph.check) }
  }
}
function Test-Phase([string]$name){
  if(-not $uiPhases.PSObject.Properties[$name]){ throw "unknown phase '$name'" }
  $ph=$uiPhases.$name
  if($ph.check -eq 'all'){   # composite: every sub-check must pass; report the first failing one
    foreach($sub in @($ph.of)){ $r=Test-PhaseCheck $sub; if(-not $r.ok){ return $r } }
    return @{ ok=$true; detail='all '+@($ph.of).Count+' checks ok' }
  }
  return Test-PhaseCheck $ph
}
function Wait-Phase([string]$name){
  Log ('  жду: '+$phaseRu[$name]+' (до '+$phaseTout+' с)...')
  $deadline=(Get-Date).AddSeconds($phaseTout); $detail='(не проверялось)'
  while((Get-Date) -lt $deadline){
    $r=Test-Phase $name; $detail=$r.detail
    if($r.ok){ Log ('  дождался: '+$phaseRu[$name]+' ('+$detail+')'); return $true }
    Start-Sleep -Milliseconds $pollMs
  }
  Log ('  НЕ дождался: '+$phaseRu[$name]+' ('+$detail+')')
  return $false
}

# ---------- window/steam helpers ----------
Add-Type @"
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class NAT{
 [StructLayout(LayoutKind.Sequential)] public struct RECT{ public int left,top,right,bottom; }
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int n);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint msg,IntPtr w,IntPtr l);
 [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h,int attr,out int val,int size);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte sc,uint fl,IntPtr e);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr l);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
 [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h,uint flags);
 [StructLayout(LayoutKind.Sequential)] public struct POINT{ public int x,y; public POINT(int a,int b){ x=a; y=b; } }
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
 [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a,uint b,bool join);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h,uint msg,IntPtr w,IntPtr l,uint flags,uint ms,out IntPtr res);
 [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetSystemMetrics(int idx);
 [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h,int x,int y,int w,int ht,bool repaint);
 [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int cx,int cy,uint flags);
 // ICO: свернуть СВОЁ окно. Владелец консоли у цикла - сам цикл (окно powershell.exe висит поверх
 // развёрнутого Steam и скан читает ЕГО пиксели), а не пользовательский терминал, поэтому трогать
 // его безопасно: свернутое окно ничего не печатает и не перехватывает клики.
 [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
 public static IntPtr Console(){ return GetConsoleWindow(); }
 public static bool ConsoleMinimized(){ IntPtr h=GetConsoleWindow(); return h!=IntPtr.Zero && IsIconic(h); }
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 static string[] want; static IntPtr found;
 // TxtTimeouts: how many title reads hit the timeout - a metric for the log, so a "slow tick" is
 // explainable: a hung window no longer blocks the scan, but the counter shows there were N of them.
 public static int TxtTimeouts=0;
 static bool Hung(IntPtr h){ try{ return IsHungAppWindow(h); }catch{ return false; } }
 // CRITICAL: GetWindowText sends WM_GETTEXT and WAITS for the owning thread. A game window whose
 // thread is busy loading or deadlocked therefore BLOCKS the whole automation for minutes (measured
 // 09.10: the 90 s "wait for the game process" took 422 s with nothing in the log - the loop was
 // stuck in one GetWindowText inside a window enumeration). Read titles ONLY through
 // SendMessageTimeout with SMTO_ABORTIFHUNG (0x0002) and a 250 ms budget: a hung window then costs
 // 250 ms, not the entire round. PowerShell comments around this block stay Russian; the C#
 // source itself is ASCII-only (see the encoding rule in AGENTS.md).
 // Title buffer: ONE unmanaged block, allocated lazily and NEVER freed. Two reasons, both learned
 // the hard way on 09.10 while testing this very function (the test process died silently = heap
 // corruption): (1) zeroing it with 8-byte writes over a (cap+1)*2 byte block wrote 6 bytes past
 // the end; (2) FreeHGlobal right after a TIMED OUT SendMessageTimeout is a use-after-free - the
 // hung thread wakes up later and writes into memory that is no longer ours. One 1 KB static block
 // leaks nothing and cannot be corrupted. Calls are serialised by TXT_LOCK.
 const int TXT_CAP=513; static IntPtr TXT_BUF=IntPtr.Zero; static readonly object TXT_LOCK=new object();
 static void EnsureTxtBuf(){
   if(TXT_BUF==IntPtr.Zero){ TXT_BUF=Marshal.AllocHGlobal(TXT_CAP*2); }
   for(int i=0;i<TXT_CAP*2;i+=2){ Marshal.WriteInt16(TXT_BUF,i,(short)0); }
 }
 public static string Txt(IntPtr h){
   if(h==IntPtr.Zero) return "";
   if(Hung(h)){ TxtTimeouts++; return ""; }
   IntPtr r;
   lock(TXT_LOCK){
     EnsureTxtBuf();
     if(SendMessageTimeout(h,0x000D,(IntPtr)TXT_CAP,TXT_BUF,0x0002,250,out r)==IntPtr.Zero){ TxtTimeouts++; return ""; }
     try{ return Marshal.PtrToStringUni(TXT_BUF); } catch { TxtTimeouts++; return ""; }
   }
 }
 public static IntPtr Find(string[] subs){ want=subs; found=IntPtr.Zero; EnumWindows((h,l)=>{ if(IsWindowVisible(h)){ string t=Txt(h); if(t.Length>0){ foreach(string s in want){ if(t.IndexOf(s,StringComparison.OrdinalIgnoreCase)>=0){ found=h; return false; } } } } return true; }, IntPtr.Zero); return found; }
 public static void TapKey(byte vk){ keybd_event(vk,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(vk,0,2,IntPtr.Zero); }
 public static string Cls(IntPtr h){ var s=new StringBuilder(512); GetClassName(h,s,s.Capacity); return s.ToString(); }
 public static uint Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h,out p); return p; }
 // DWMWA_CLOAKED=14: UWP/shell islands (Start menu, hidden app windows) stay IsWindowVisible=true
 // but are not actually on screen - they must never be treated as stray windows.
 public static bool Cloaked(IntPtr h){ if(Hung(h)) return false; int v; try{ return DwmGetWindowAttribute(h,14,out v,4)==0 && v!=0; }catch{ return false; } }
 public static List<IntPtr> Tops(){ var list=new List<IntPtr>(); EnumWindows((h,l)=>{ if(IsWindowVisible(h)) list.Add(h); return true; }, IntPtr.Zero); return list; }
 public static void Click(int x,int y){ SetCursorPos(x,y); System.Threading.Thread.Sleep(200); mouse_event(0x2,0,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(0x4,0,0,0,IntPtr.Zero); }
 // Steal foreground even from another app's thread (Windows foreground-lock workaround).
 public static bool ForceForeground(IntPtr h){
   IntPtr fg=GetForegroundWindow(); if(fg==h) return true;
   uint pid; uint tidTarget=GetWindowThreadProcessId(h,out pid); uint tidFg=GetWindowThreadProcessId(fg,out pid); uint tidMe=GetCurrentThreadId();
   AttachThreadInput(tidMe,tidFg,true); AttachThreadInput(tidMe,tidTarget,true);
   bool r=SetForegroundWindow(h); BringWindowToTop(h);
   AttachThreadInput(tidMe,tidFg,false); AttachThreadInput(tidMe,tidTarget,false);
   return GetForegroundWindow()==h || r;
 }
}
"@
# Environment gate for EVERY UI interaction: Steam window exists, is restored (not minimized to
# -32000), maximized, and foreground. Alt-tap releases the Windows foreground lock so
# SetForegroundWindow from a background process actually works. Returns $true when verified.
function Ensure-SteamWindow{
  # Размер окна сверяем с ТЕМ ЖЕ значением, что и гейт разрешения (Get-ScreenPixels = GDI). Раньше
  # здесь стоял [System.Windows.Forms.Screen]::PrimaryScreen.Bounds — он тоже GDI, но кэширует
  # значение, поэтому спрашиваем ОС напрямую. ВАЖНО: 01.12 окно сверяли с WMI-разрешением, и это
  # дало обратный эффект — при рабочем столе 1024x768 (а WMI рапортовал 1918x938) максимизированное
  # окно Steam 1024x768 НЕ проходило проверку 0.9*1918, STEP1 падал три раза, Steam перезапускался,
  # и каждый круг заканчивался «выполнено 0 из N».
  $scrPix = Get-ScreenPixels
  $scr = New-Object psobject -Property @{ Width=[int]$scrPix.w; Height=[int]$scrPix.h }
  for($try=1;$try -le 3;$try++){
    $h=[NAT]::Find(@('Steam'))
    if($h -eq [IntPtr]::Zero){
      if(-not (Get-Process steam -ErrorAction SilentlyContinue)){
        # клиента вообще нет — поднимаю Steam.exe напрямую и жду окно (вход в клиент может быть долгим)
        Log '  Steam не запущен — действие: запускаю Steam.exe, жду появления окна (до 60 с)...'
        Start-Process $steamExe
        $dl0=(Get-Date).AddSeconds(60)
        while((Get-Date) -lt $dl0){ Start-Sleep -Seconds 3; $h=[NAT]::Find(@('Steam')); if($h -ne [IntPtr]::Zero){ break } }
      } else {
        # процесс есть, окна нет — возможно свернулся в трей: поднимаем через протокол
        Log '  окно Steam не найдено (процесс жив) — действие: steam://open/library'
        Invoke-SteamUri 'steam://open/library'; Start-Sleep -Seconds 5; $h=[NAT]::Find(@('Steam'))
      }
    }
    if($h -eq [IntPtr]::Zero){ Start-Sleep -Seconds 3; continue }
    [NAT]::TapKey(0x12)
    $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$r)
    if($r.left -lt 0){ [void][NAT]::ShowWindow($h,9); Start-Sleep -Milliseconds 400 }   # SW_RESTORE if minimized
    [void][NAT]::ShowWindow($h,3)                                                        # SW_MAXIMIZE (no-op if already)
    # RECT IS NOT ENOUGH: another app (IDE/terminal) can sit on top with Steam "maximized" behind
    # it - clicks and screen reads would hit the WRONG window. Demand real foreground ownership.
    $fgOk=$false
    for($f=1;$f -le 6 -and -not $fgOk;$f++){
      [void][NAT]::ForceForeground($h)
      Start-Sleep -Milliseconds 300
      $fgOk=([NAT]::GetForegroundWindow() -eq $h)
    }
    Start-Sleep -Milliseconds $stepMs
    $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$r)
    $w=$r.right-$r.left; $ht=$r.bottom-$r.top
    # МАКСИМИЗИРОВАННОЕ ОКНО ВИСИТ НА -8,-8 (01.12): у maximized-окна Windows 10 GetWindowRect
    # отдаёт rect ВМЕСТЕ с невидимой рамкой изменения размера, то есть -8,-8,1926,946 на экране
    # 1918x938 (1926=1918+8, 946=938+8). Старая проверка «$r.left -ge 0» из-за этого отвергала
    # ЧЕСТНО развёрнутое окно: в логе «фокус-есть rect=-8,-8,1926,946» и сразу «UI STEAM недоступен»,
    # Steam перезапускался, и так по кругу - цикл не мог начать НИ ОДНОГО круга. Теперь допускаем
    # смещение в пределах рамки (16 px) и требуем, чтобы окно реально накрывало экран: содержимое
    # maximized-окна всё равно начинается в 0,0, поэтому калиброванные координаты не съезжают.
    $tol=16
    $nearTL=($r.left -ge -$tol) -and ($r.top -ge -$tol) -and ($r.left -le $tol) -and ($r.top -le $tol)
    if($fgOk -and $nearTL -and $w -ge $scr.Width*0.9 -and $ht -ge $scr.Height*0.9){ return $true }
    Log ('  окно Steam: попытка '+$try+': фокус-' + $(if($fgOk){'есть'}else{'НЕТ'}) + ' rect='+$r.left+','+$r.top+','+$r.right+','+$r.bottom)
  }
  return $false
}
# ---------- ГЕЙТ РАЗРЕШЕНИЯ ЭКРАНА (23.10) ----------
# ВСЕ координаты в steam_config.json откалиброваны под ОДНО разрешение (ui.screen_size). На чужом
# экране они бьют мимо: проверено 22.10 09:09 (800x600, см. data\shots\20261022_090933_R2P1_FAIL.png)
# - «УСТАНОВИТЬ» была на y~205, а цикл кликал в (388,421), то есть в ссылку «Страница в магазине» /
# строку «ДОСТИЖЕНИЯ», и круг «проваливался» в магазин вместо установки. Растягивать/масштабировать
# нельзя: при смене разрешения Steam ПЕРЕКОМПОНОВЫВАЕТ страницу. WinForms Screen::Bounds умеёт
# отдавать устаревшее значение, поэтому спрашиваем ОС напрямую (GetSystemMetrics 0/1).
# 01.12.2026, ВТОРАЯ ПРАВКА — ОТКАТ ОШИБКИ: днём гейт перевели на Win32_VideoController
# (CurrentHorizontalResolution), решив, что GetSystemMetrics отдаёт «кэш виртуального desktop».
# Это оказалось ЛОЖЬЮ, и дорого стоило: после перезагрузки ВМ (19:57) рабочий стол был 1024x768
# (максимизированное окно Steam rect=-4,-4,1028,772, диалоги 700x440 на 1024x768), а WMI бодро
# рапортовал 1918x938. Гейт пропускал клики, Ensure-SteamWindow требовал окно >=0.9*1918 — и КАЖДЫЙ
# круг падал на STEP1 «окно не стало передним» (прогоны 21:34/21:46/21:54: «выполнено 0 из 2»).
# Правда для пиксельных кликов — та система координат, в которой живут окна, то есть GDI
# (GetSystemMetrics 0/1). WMI оставляем ТОЛЬКО как диагностику: расхождение GDI и WMI — это сигнал,
# что ВМ/VMware Tools в странном состоянии, и о нём надо честно писать в лог.
function Get-ScreenPixels{ return @{ w=[NAT]::GetSystemMetrics(0); h=[NAT]::GetSystemMetrics(1) } }
function Get-ScreenPixelsWmi{
  try{
    $wmiRes = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Select-Object -First 1
    if($wmiRes -and $wmiRes.CurrentHorizontalResolution -gt 0){
      return ([string][int]$wmiRes.CurrentHorizontalResolution+'x'+[string][int]$wmiRes.CurrentVerticalResolution)
    }
  } catch {}
  return 'n/a'
}
function Test-ScreenCalibrated{
  if($scrWantW -le 0 -or $scrWantH -le 0){ return @{ ok=$true; detail='гейт выключен (ui.screen_size не задан)' } }
  $s=Get-ScreenPixels
  $ok=($s.w -eq $scrWantW -and $s.h -eq $scrWantH)
  $detail='экран '+$s.w+'x'+$s.h+', калибровка под '+$scrWantW+'x'+$scrWantH
  if(-not $ok){ $detail=$detail+' (WMI рапортует '+(Get-ScreenPixelsWmi)+')' }
  return @{ ok=$ok; detail=$detail }
}
# Требование оператора 23.10: при чужом разрешении НЕ чинить ничего и НЕ кликать вслепую - писать
# алерт и ЖДАТЬ, пока оператор вернёт нужное разрешение. Ожидание обязано слушать стоп-файл, иначе
# «подожать» превратится в неубиваемый процесс.
# СЧЁТЧИК ЖДАНИЯ (23.10, разбор 5-часового стояния 12:33->17:53): ScrWaitFrom - НАЧАЛО эпизода и он
# НЕ сбрасывается, ScrWaitBeat - время последнего heartbeat. Первая версия писала «прошло 21 с» на
# каждой строке, потому что после heartbeat обнулялся именно ScrWaitFrom: по логу было невозможно
# понять, сколько цикл стоит на самом деле, и «зависло или нет» превращалось в гадание.
$script:ScrWaitFrom=$null; $script:ScrWaitBeat=$null; $script:ScrWaitHint=$false; $script:ScrFixLast=$null; $script:ScrFixN=0
function Reset-ScreenWaitState{ $script:ScrWaitFrom=$null; $script:ScrWaitBeat=$null; $script:ScrWaitHint=$false; $script:ScrFixLast=$null; $script:ScrFixN=0 }
function Wait-ScreenCalibrated([string]$where){
  $r=Test-ScreenCalibrated
  if($r.ok){
    if($null -ne $script:ScrWaitFrom){ Log ('  [SCRGATE OK] '+[Math]::Round(((Get-Date)-$script:ScrWaitFrom).TotalSeconds)+' s: экран снова нужный ('+$r.detail+')'); Reset-ScreenWaitState }
    return $true
  }
  if($null -eq $script:ScrWaitFrom){
    Log ('  [SCRGATE ALERT] '+$where+': '+$r.detail+' - при таком экране пиксельные клики уходят НЕ в те кнопки. Ничего НЕ чиню сам, жду '+$scrWantW+'x'+$scrWantH+' (смени разрешение в консоли ВМ; см. ui.screen_size)')
    $script:ScrWaitFrom=Get-Date; $script:ScrWaitBeat=$script:ScrWaitFrom; $script:ScrWaitHint=$false; $script:ScrFixLast=$null; $script:ScrFixN=0
  }
  for(;;){
    if($stopFile -and (Test-Path $stopFile)){ throw ('останов по стоп-файлу во время ожидания разрешения экрана ('+$where+')') }
    $r=Test-ScreenCalibrated
    $now=Get-Date
    if($r.ok){ Log ('  [SCRGATE OK] '+[Math]::Round(($now-$script:ScrWaitFrom).TotalSeconds)+' s: экран снова нужный ('+$r.detail+')'); Reset-ScreenWaitState; return $true }
    if(($now-$script:ScrWaitBeat).TotalSeconds -ge $ScrBeatSec){
      Log ('  [SCRGATE WAIT] '+[Math]::Round(($now-$script:ScrWaitFrom).TotalSeconds)+' s: всё ещё жду нужное разрешение ('+$r.detail+')')
      $script:ScrWaitBeat=$now
    }
    # Алерт по оператору не имеет права превращаться в вечное молчаливое «ждём 21 с»: если эталон
    # устарел (экран сменился НАВОСЕМ, как 946->938 23.10), об этом надо сказать словами, а не
    # заставлять оператора гадать по логам. Конфиг читается ОДИН РАЗ на старте, поэтому правка
    # ui.screen_size живой цикл не лечит - пропускать этот случай нельзя было.
    if(-not $script:ScrWaitHint -and ($now-$script:ScrWaitFrom).TotalSeconds -ge $ScrEscalateSec){
      Log ('  [SCRGATE STALE] '+[Math]::Round(($now-$script:ScrWaitFrom).TotalSeconds)+' s: эталон мог устареть, экран всё ещё '+$r.detail+'. Если текущее разрешение и есть новый нормальный режим - обнови ui.screen_size в steam_config.json (сейчас эталон '+$scrWantW+'x'+$scrWantH+') и ПЕРЕЗАПУСТИ цикл: конфиг читается один раз на старте, правку на лету живой цикл НЕ увидит. В этой ВМ разрешение гостя следует за окном консоли VMware (после перезагрузки без открытой консоли оно падает в 1024x768) - открой окно консоли ВМ, гость растянется до эталона, и цикл продолжит сам на следующем тике')
      $script:ScrWaitHint=$true
    }
    # Внешнее управление разрешением: автоподгонка VMware не работает, поэтому при чужом экране цикл
    # сам запускает VMwareResolutionSet.exe на нужное разрешение. Раньше это была ОДНА попытка на
    # эпизод ожидания — и после перезагрузки ВМ она сгорала впустую: VMware Tools поднимается позже
    # цикла (автозапуск идёт через 30 с после входа), а оператора рядом нет. Теперь попытка
    # повторяется каждые ui.screen_wait.fix_retry_sec, пока экран не станет нужным. Кликать вслепую
    # цикл всё равно не будет: ждём сколько нужно, просто теперь ещё и сам пробует починить.
    if(-not $r.ok -and ($null -eq $script:ScrFixLast -or ($now-$script:ScrFixLast).TotalSeconds -ge $ScrFixRetrySec)){
      $script:ScrFixLast=$now; $script:ScrFixN++
      try{
        if(Test-Path $script:VsResExe){
          if($script:ScrFixN -eq 1 -or ($script:ScrFixN % 5) -eq 0){
            Log ('  [SCRGATE FIX] screen '+$r.detail+' - попытка '+$script:ScrFixN+': запускаю '+$script:VsResExe+' '+((''+$scrWantW+'x'+$scrWantH)))
          }
          & $script:VsResExe '0' '1' ',' '0' '0' ([int]$scrWantW) ([int]$scrWantH) | Out-Null
        } else {
          if($script:ScrFixN -eq 1){ Log ('  [SCRGATE FIX] внешний инструмент не найден: '+$script:VsResExe) }
        }
      } catch { Log ('  [SCRGATE FIX] error: '+$_.Exception.Message) }
    }
    Start-Sleep -Seconds $ScrPollSec
  }
}
function Click-InSteam([int]$x,[int]$y){
  # единая точка прохода для ЛЮБОГО калиброванного пиксельного клика: бить по координатам из
  # steam_config.json можно только на том экране, под который они откалиброваны
  [void](Wait-ScreenCalibrated ('клик @'+$x+','+$y))
  # 03.12: клик НЕ должен попасть в собственную консоль цикла (круг 2 в 21:16: клик @1007,465 ушёл
  # в синюю гиперссылку в тексте своей же консоли, установка так и не началась)
  Ensure-CycleConsoleHidden ('клик @'+$x+','+$y)
  # ОДНОГО ForceForeground МАЛО: IDE/терминал могут вернуть фокус себе через мгновение, и клик
  # уйдёт по чужому окну (так молча умер клик «УСТАНОВИТЬ» на странице игры).
  $h=[NAT]::Find(@('Steam'))
  if($h -ne [IntPtr]::Zero){ if(-not (Ensure-OnTop $h 'Steam')){ Log ('  ВНИМАНИЕ: клик @'+$x+','+$y+' уходит НЕ в Steam - окно не удержало передний план') } }
  $own=Test-RectIsOwnConsole $x $y 8 8
  if($own){ Log ('  клик @'+$x+','+$y+' отменён: под точкой МОЁ окно консоли ('+(Get-OwnerWindowAt $x $y)+')'); return }
  [NAT]::Click($x,$y)
}
# Перед ЛЮБЫМ пиксельным поиском/кликом в окне надо убедиться, что окно ДЕЙСТВИТЕЛЬНО наверху:
# GetWindowRect не врет о перекрытии, и пиксели в прямоугольнике диалога могут принадлежать
# чужому окну (IDE/терминал) - тогда «синяя кнопка» найдется в тексте IDE, а клик уйдёт не туда.
# Возвращает $true только когда GetForegroundWindow() реально равен нужному окну.
function Ensure-OnTop($hwnd,[string]$what){
  if($null -eq $hwnd -or $hwnd -eq [IntPtr]::Zero){ return $false }
  # 03.12: сначала убираем СВОЁ окно консоли - оно принадлежит нашему процессу, всплывает поверх
  # Steam без смены foreground и подсовывает скану синий текст вместо кнопок Steam
  Ensure-CycleConsoleHidden ('перед подъёмом Steam: '+$what)
  for($f=1;$f -le 6;$f++){
    [NAT]::TapKey(0x12)
    [void][NAT]::ForceForeground($hwnd)
    Start-Sleep -Milliseconds 300
    if([NAT]::GetForegroundWindow() -eq $hwnd){ return $true }
  }
  Log ('  ВНИМАНИЕ: окно «'+$what+'» НЕ стало передним — пиксели в его rect могут быть от другого окна')
  return $false
}
# ---------- СВОЁ ОКНО КОНСОЛИ (03.12) ----------
# НАСТОЯЩАЯ ПРИЧИНА провала STEP5 в круге 2 (21:16-21:18). Скриншот
# data\shots\20261203_211821_R2P1_FAIL.png: поверх страницы игры стоит СОБСТВЕННАЯ консоль цикла
# (powershell.exe, elevated, 1244x873, левый верхний угол), а в её тексте - синяя гиперссылка
# ровно 97x52 px. Скан нашёл её как «синюю кнопку диалога» @1007,465, Ensure-OnTop отрапортовал
# «наверху=да» (Steam действительно передний), клик ушёл в СВОЮ консоль, установка не началась -
# и так дважды, после чего блок был помечен «элемент страницы, а не кнопка диалога».
# Почему «наверху=да», хотя консоль видна: окно консоли принадлежит тому же процессу, что и цикл,
# и Windows разрешает ему всплывать БЕЗ смены foreground. Между сканом и кликом фокус не меняется,
# поэтому GetForegroundWindow()=Steam ничего не гарантирует про перекрытие.
# Лечение: пока цикл работает, своё окно консоли СВЁРНУТО (свёрнутое окно не рисует пиксели на
# экране и не перехватывает клики). Перед сном/выходом цикл возвращает его как было.
# ВНИМАНИЕ: сворачивать ТОЛЬКО когда у консоли нет пользовательского предка (см. Start-CycleConsoleHide):
# если окно открыто из терминала оператора, оно общее с терминалом, и Windows свернёт и его.
function Restore-CycleConsole{
  if(-not $script:ConsoleHid){ return }
  $script:ConsoleHid=$false
  try{ [void][NAT]::ShowWindow([NAT]::Console(),9) }catch{}   # SW_RESTORE
}
function Ensure-CycleConsoleHidden([string]$where){
  if(-not $script:HideConsole){ return }
  if([NAT]::Console() -eq [IntPtr]::Zero){ return }
  if([NAT]::ConsoleMinimized()){ $script:ConsoleHid=$true; return }
  if(-not $script:ConsoleHid){ return }   # окно вернули не мы - не воюем, пусть решает оператор
  try{ [void][NAT]::ShowWindow([NAT]::Console(),6) }            # SW_MINIMIZE
  catch{ Log ('  не смог свернуть своё окно консоли ('+$where+'): '+$_.Exception.Message); return }
  Start-Sleep -Milliseconds 150
  if([NAT]::ConsoleMinimized()){ Log ('  свернул своё окно консоли ('+$where+'): иначе скан читает ЕГО пиксели вместо Steam') }
  else { Log ('  окно консоли НЕ свернулось ('+$where+') — скан может поймать синий текст консоли') }
}
# Чьё окно владеет прямоугольником? Точка НАД акцентным блоком: у кнопки Steam там её же фон,
# у гиперссылки в консоли - тоже консоль, но главное, что окно консоли всегда наше.
function Test-RectIsOwnConsole([int]$x,[int]$y,[int]$w,[int]$ht){
  $ch=[NAT]::Console()
  if($ch -eq [IntPtr]::Zero){ return $false }
  $probeY=$y-4
  if($probeY -lt 0){ return $false }
  $pt=[NAT]::WindowFromPoint((New-Object NAT+POINT(($x+[int]($w/2)),$probeY)))
  if($pt -eq [IntPtr]::Zero){ return $false }
  $root=[NAT]::GetAncestor($pt,2)     # GA_ROOT
  if($root -eq [IntPtr]::Zero){ $root=$pt }
  return ($root -eq $ch)
}
# Окно чужого процесса, которое РЕАЛЬНО перекрывает прямоугольник (окна вне процесса цикла).
# Нужно как доказательство в лог: «кнопка есть, но её закрывает <окно>» — иначе спор неразрешим.
function Get-OwnerWindowAt([int]$x,[int]$y){
  $pt=[NAT]::WindowFromPoint((New-Object NAT+POINT($x,$y)))
  if($pt -eq [IntPtr]::Zero){ return '' }
  $root=[NAT]::GetAncestor($pt,2)
  if($root -eq [IntPtr]::Zero){ $root=$pt }
  $sb=New-Object System.Text.StringBuilder 512
  [void][NAT]::GetClassName($root,$sb,512); $cls=$sb.ToString()
  $t=[NAT]::Txt($root)
  return ('окно «'+$t+'» класс '+$cls)
}
# ПУТЬ ПРОЦЕССА - САМАЯ ДОРАГАЯ И САМАЯ ОПАСНАЯ ОПЕРАЦИЯ ЦИКЛА. `$pr.Path` (MainModule) у занятого
# процесса блокируется до ответа его лоадера, поэтому раньше каждый тик «жду 60 с» и каждый гейт по
# окнам заново дёргал .Path у ВСЕХ процессов системы. Замерено 09.10 на живой машине: 10 932 мс
# тёплый и 50 008 мс холодный обход, одиночные обращения до 21 114 мс (svchost) - отсюда «до 90 с»,
# превратившееся в 422 с (круг 32, appid=4185120: Steam записал старт игры в 12:03:00, цикл увидел
# процесс только в 12:10:01), и «60 с» ожидания игры, растянувшиеся на часы.
# Теперь пути берутся ОДНИМ снимком WMI (Win32_Process: ProcessId/Name/ExecutablePath) - он стоит
# ~1,6 с на ВСЮ систему, никогда не блокируется чужим процессом и перевыполняется не чаще TTL.
# Все вопросы «откуда этот pid» и «есть ли процесс игры» берут ответ из этого снимка.
$script:ProcSnap=@{}                 # pid -> @{id;name;path;ppid}
$script:ProcSnapAt=$null             # $null = снимка ещё НЕ БЫЛО (важно: пустое значение != MinValue)
$script:ProcSnapMs=0                 # стоимость последнего снимка (для строк МЕДЛЕННО)
$script:ProcSnapReads=0              # сколько снимков реально снято за прогон
$script:ProcSnapForceAt=$null        # $null = принудительного доснимка ещё не было
$ProcSnapTtlMs=1500                  # свежести снимка хватает на тик ожидания
$ProcSnapMinForceMs=1000             # принудительный доснимок - не чаще этого, иначе мелкий
                                     # мусорный pid будет вызывать WMI каждый цикл
if($ui.proc_snapshot){
  if($ui.proc_snapshot.ttl_ms){ $ProcSnapTtlMs=[int]$ui.proc_snapshot.ttl_ms }
  if($ui.proc_snapshot.min_force_ms){ $ProcSnapMinForceMs=[int]$ui.proc_snapshot.min_force_ms }
}
function Update-ProcSnap([bool]$force=$false){
  # «Ещё ничего не снимали» обязано проходить дальше: сравнение с [DateTime]::MinValue давало бы
  # возраст -Infinity, он меньше TTL - и функция выходила бы сразу, оставляя снимок ПУСТЫМ. Тогда
  # Get-SteamPids не вернул бы ни одного pid, и гейт чужих окон посчитал бы окнами чужими все окна
  # Steam (поймано офлайн-тестом test_proc_snap.ps1 до запуска цикла, а не живьём).
  if(-not $force){
    if($null -ne $script:ProcSnapAt -and ((Get-Date)-$script:ProcSnapAt).TotalMilliseconds -lt $ProcSnapTtlMs){ return $false }
  } else {
    if($null -ne $script:ProcSnapForceAt -and ((Get-Date)-$script:ProcSnapForceAt).TotalMilliseconds -lt $ProcSnapMinForceMs){ return $false }
    $script:ProcSnapForceAt=Get-Date
  }
  $sw=[System.Diagnostics.Stopwatch]::StartNew()
  $map=@{}
  try{
    # ParentProcessId нужен для «убей игру ЦЕЛИКОМ» (Get-GameProcAll): Steam подтверждает запуск
    # одним pid, а движок-потомок лаунчера ищет именно по родительскому pid.
    foreach($pi in (Get-CimInstance Win32_Process -Property ProcessId,ParentProcessId,Name,ExecutablePath -ErrorAction Stop)){
      $id=[int]$pi.ProcessId
      if(-not $map.ContainsKey($id)){ $map[$id]=@{ id=$id; name=[string]$pi.Name; path=[string]$pi.ExecutablePath; ppid=[int]$pi.ParentProcessId } }
    }
  }catch{
    # WMI недоступен - дешёвый фолбэк БЕЗ .Path: имена процессов есть всегда, пути пустые.
    # Игра по пути тогда не найдётся, но подтверждение запуска придёт из console_log
    # (Get-LaunchProcId), а гейт чужих окон не начнёт стрелять по окнам Steam впустую.
    foreach($p in (Get-Process -ErrorAction SilentlyContinue)){
      $id=[int]$p.Id
      if(-not $map.ContainsKey($id)){ $map[$id]=@{ id=$id; name=$p.ProcessName; path=''; ppid=0 } }
    }
    Log ('  ВНИМАНИЕ: снимок процессов через WMI не удался ('+$_.Exception.Message+') - снимаем только имена, без путей')
  }
  $sw.Stop()
  $script:ProcSnap=$map
  $script:ProcSnapAt=Get-Date
  $script:ProcSnapMs=[Math]::Round($sw.Elapsed.TotalMilliseconds)
  $script:ProcSnapReads++
  return $true
}
# Окно процесса, которого в снимке ещё НЕТ, - это НЕ признак чужого окна: игра могла стартовать
# секунду назад (и её окно легально, закрывать его нельзя). Один принудительный доснимок (не чаще
# $ProcSnapMinForceMs) и повторный вопрос. Возвращает $true, если процесс лежит в каталоге Steam.
function Test-PidFromSteamRoot([int]$forPid){
  $e=$script:ProcSnap[$forPid]
  if($null -eq $e){ if(-not (Update-ProcSnap $true)){ return $false }; $e=$script:ProcSnap[$forPid] }
  if($null -eq $e){ return $false }
  $p=[string]$e.path
  return [bool]($p -and $p.StartsWith($steamRoot,[StringComparison]::OrdinalIgnoreCase))
}
# pid-ы процессов из каталога Steam (любой): по этому признаку окно считается «своим» и гейт
# чужих окон его не трогает. Сюда попадают и установленные игры (они лежат в steamapps\common).
function Get-SteamPids{
  [void](Update-ProcSnap $false)
  $ids=@()
  foreach($e in $script:ProcSnap.Values){
    if($e.path -and $e.path.StartsWith($steamRoot,[StringComparison]::OrdinalIgnoreCase)){ $ids+=$e.id }
  }
  return $ids
}
# ТОЛЬКО процессы самого клиента Steam (Steam.exe / steamwebhelper.exe / GameOverlayUI.exe),
# БЕЗ установленных игр: игры тоже лежат в steam_root, но их окно - не диалог Steam, и кликать
# по «акцентной кнопке» внутри окна игры нельзя.
function Get-SteamClientPids{
  $common=Join-Path $steamApps 'common'
  [void](Update-ProcSnap $false)
  $ids=@()
  foreach($e in $script:ProcSnap.Values){
    $pp=$e.path
    if($pp -and $pp.StartsWith($steamRoot,[StringComparison]::OrdinalIgnoreCase) -and
       -not $pp.StartsWith($common,[StringComparison]::OrdinalIgnoreCase)){ $ids+=$e.id }
  }
  return $ids
}
# ---------- FOREIGN (STRAY) WINDOW GATE ----------
# ПРАВИЛО ОПЕРАТОРА: пока идёт цикл, на экране легальны ТОЛЬКО Steam (главное окно, его
# CEF-оверлеи и отдельные диалоги - всё это процессы из каталога Steam), IDE/консоль, с которой
# оператор смотрит лог, и оболочка Windows (рабочий стол/трей). Всё остальное - форс-мажор.
# Живой пример: игра крашится и csrss.exe рисует системный диалог «<game>.exe - Application
# Error» (класс #32770) ровно поверх кнопки «УСТАНОВИТЬ» - наши клики уходят в него, установка
# так и не начинается и круг виснет. Поэтому чужие окна находятся, скриншотятся, заводятся на
# каждый случай строку в data\foreign_windows.csv и закрываются (WM_CLOSE -> Enter -> Esc).
function Get-ForeignWindows{
  $res=@()
  # любое окно процесса из каталога Steam легально (главное окно, steamwebhelper, диалоги, оверлей)
  $steamPids=@(Get-SteamPids)
  foreach($h in [NAT]::Tops()){
    $cls=[NAT]::Cls($h)
    if($allowClass -contains $cls){ continue }
    $t=([NAT]::Txt($h)).Trim()
    if($t.Length -eq 0){ continue }          # безымянные служебные окна не идентифицируем и не трогаем
    if([NAT]::Cloaked($h)){ continue }       # спрятанные UWP-островки (меню Пуск, уведомления)
    $pid_=[NAT]::Pid($h)
    if($steamPids -contains $pid_){ continue }
    # pid мог родиться ПОСЛЕ снимка (только что стартовавшая игра - процесс из steam_root, её окно
    # ЛЕГАЛЬНОЕ и закрывать его нельзя) - переспрашиваем один раз принудительным доснимком
    if(Test-PidFromSteamRoot ([int]$pid_)){ continue }
    $pn='(exited)'
    try{ $pn=(Get-Process -Id $pid_ -ErrorAction Stop).ProcessName }catch{}
    if($allowProc -contains $pn.ToLower()){ continue }
    $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$r)
    $res+=,@{ hwnd=$h; pid=$pid_; proc=$pn; class=$cls; title=$t; rect=(($r.left,$r.top,$r.right,$r.bottom) -join ',') }
  }
  # ВАЖНО: НЕ пишем «return ,$res», как это делают для одного элемента. Когда $res пуст,
  # «,@res» — это массив, внутри которого ЛЕЖИТ пустой массив, и он выдаётся в вывод как один
  # элемент: вызывающая сторона получала Count=1 с полностью пустыми полями и умирала на
  # PostMessage($null). Просто возвращаем коллекцию, а вызывающие оборачивают в @().
  return $res
}
function Record-Foreign($w,[string]$action){
  try{
    if(-not (Test-Path $foreignCsv)){ Add-Content $foreignCsv 'ts,round,appid,class,title,proc,pid,hwnd,action' -Encoding UTF8 }
    $f=@((Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$script:Round,$script:PassAppid,$w.class,$w.title,$w.proc,$w.pid,$w.hwnd,$action)
    Add-Content $foreignCsv ((($f | ForEach-Object { '"'+([string]$_ -replace '"','""')+'"' }) -join ',')) -Encoding UTF8
  }catch{}
}
function Wait-ForeignGone($hwnd){
  $dl=(Get-Date).AddSeconds($strayWaitSec)
  while((Get-Date) -lt $dl){ if(-not [NAT]::IsWindow($hwnd)){ return $true }; Start-Sleep -Milliseconds 300 }
  return (-not [NAT]::IsWindow($hwnd))
}
# Возвращает $true, когда после всех попыток чужих окон не осталось.
function Close-StrayWindows([string]$where){
  # Сначала ОБРАБОТАННЫЕ диалоги, у которых есть своя кнопка: «Компоненты Windows» надо закрывать
  # кликом «Пропустить установку», а не WM_CLOSE/Enter/Esc (отмена валит installscript и игра не стартует).
  Skip-ComponentDialogs $where | Out-Null
  # Отдельные окна-диалоги самого Steam (например «возьмите контроллер» после ИГРАТЬ) — легальны,
  # но блокируют запуск, поэтому жмём их кнопку ДО разбора чужих окон.
  Dismiss-SteamDialogs $where | Out-Null
  $f=@(Get-ForeignWindows | Where-Object { $null -ne $_.hwnd })
  if($f.Count -eq 0){ return $true }
  Log ('  ЧУЖИЕ ОКНА ('+$where+'): найдено '+$f.Count+' - это форс-мажор, закрываю и записываю в '+$foreignCsv)
  try{ $p=Shot 'STRAY'; Log ('  скриншот экрана с чужими окнами: '+$p) }catch{}
  foreach($w in $f){
    Log ('  чужое окно: class='+$w.class+' proc='+$w.proc+' (pid='+$w.pid+') rect='+$w.rect+' title='+$w.title)
    Record-Foreign $w 'seen'
    [void][NAT]::PostMessage($w.hwnd,0x0010,[IntPtr]::Zero,[IntPtr]::Zero)   # WM_CLOSE
    $gone=Wait-ForeignGone $w.hwnd
    if(-not $gone){   # системные диалоги отказов (csrss/#32770) иногда игнорируют WM_CLOSE -> жмём Enter (OK)
      [NAT]::TapKey(0x12); [void][NAT]::ForceForeground($w.hwnd); Start-Sleep -Milliseconds 300; [NAT]::TapKey(0x0D)
      $gone=Wait-ForeignGone $w.hwnd
    }
    if(-not $gone){ [NAT]::TapKey(0x1B); $gone=Wait-ForeignGone $w.hwnd }   # и наконец Esc
    if($gone){ Log ('  ЗАКРЫТО: '+$w.class+' «'+$w.title+'»'); Record-Foreign $w 'closed' }
    else { Log ('  НЕ ЗАКРЫЛОСЬ: hwnd='+$w.hwnd+' '+$w.class+' «'+$w.title+'» proc='+$w.proc+' - окно надо разобрать руками'); Record-Foreign $w 'stuck' }
  }
  return (@(Get-ForeignWindows | Where-Object { $null -ne $_.hwnd }).Count -eq 0)
}
# ---------- ДИАЛОГИ «КОМПОНЕНТЫ WINDOWS» (запрос .NET/DirectX при ЗАПУСКЕ игры) ----------
# Steam по installscript.vdf требует компонент -> Windows рисует СВОЁ окно «Компоненты Windows»
# (класс NativeHWNDHost, процесс НЕ из каталога Steam, поэтому гейт чужих окон его не трогает как
# свой). Таких окон бывает НЕСКОЛЬКО сразу (по одному на компонент) и лежат они ПОД развёрнутым
# Steam. В окне две ссылки и кнопка «Отмена»: нужна ИМЕННО «Пропустить установку» - отмена или
# WM_CLOSE валят installscript, игра не запускается и круг виснет. Синюю кнопку тут искать нельзя
# (фон диалога белый, ссылки синие текстом) - бьём по смещению от угла окна фикс. размера 672x487.
function Get-ComponentDialogs{
  $res=@()
  foreach($h in [NAT]::Tops()){
    if([NAT]::Cls($h) -ne $compClass){ continue }
    $t=([NAT]::Txt($h)).Trim()
    if($t.Length -eq 0){ continue }
    if($compTitle -and $t.IndexOf($compTitle,[StringComparison]::OrdinalIgnoreCase) -lt 0){ continue }
    if([NAT]::Cloaked($h)){ continue }
    $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$r)
    if($r.left -lt 0){ continue }                       # свёрнуто - кликать некуда
    $pid_=[NAT]::Pid($h); $pn='(exited)'
    try{ $pn=(Get-Process -Id $pid_ -ErrorAction Stop).ProcessName }catch{}
    $res+=,@{ hwnd=$h; pid=$pid_; proc=$pn; class=$compClass; title=$t; rect=(($r.left,$r.top,$r.right,$r.bottom) -join ','); left=$r.left; top=$r.top }
  }
  return $res
}
# Возвращает $true, когда после всех проходов таких окон не осталось. Каждый проход заново
# перечисляет окна: следующее может появиться только после закрытия текущего.
function Skip-ComponentDialogs([string]$where){
  for($i=1;$i -le $compRounds;$i++){
    $d=@(Get-ComponentDialogs)
    if($d.Count -eq 0){ return $true }
    Log ('  КОМПОНЕНТЫ WINDOWS ('+$where+'): окон '+$d.Count+' — жму «Пропустить установку» (проход '+$i+')')
    try{ $p=Shot 'PREREQ'; Log ('  скриншот экрана с диалогами: '+$p) }catch{}
    $acted=$false
    foreach($w in $d){
      if(-not [NAT]::IsWindow($w.hwnd)){ continue }
      Record-Foreign $w 'skip_prompt'
      Log ('  окно: class='+$w.class+' proc='+$w.proc+' (pid='+$w.pid+') rect='+$w.rect+' title='+$w.title)
      if(-not (Ensure-OnTop $w.hwnd $w.title)){ Log '  диалог НЕ вышел на передний план — клик был бы потерян'; continue }
      $cx=$w.left+$compSkipX; $cy=$w.top+$compSkipY
      [NAT]::Click($cx,$cy); $acted=$true
      Log ('  действие: клик «Пропустить установку» @'+$cx+','+$cy)
      if(-not (Wait-ForeignGone $w.hwnd)){ [NAT]::TapKey(0x09); [NAT]::TapKey(0x0D); Wait-ForeignGone $w.hwnd | Out-Null }
      if([NAT]::IsWindow($w.hwnd)){
        $hint=if(-not $isAdmin){' — ЦИКЛ БЕЗ ПРАВ АДМИНИСТРАТОРА: Windows режет клик по elevated-окну Fondue'}else{''}
        Log ('  окно НЕ закрылось — повторю в следующем проходе'+$hint); Record-Foreign $w 'skip_stuck'
      }
      else { Log '  ПРОПУЩЕНО: диалог закрылся'; Record-Foreign $w 'skipped' }
    }
    if(-not $acted){ Start-Sleep -Milliseconds 500 }
  }
  return (@(Get-ComponentDialogs).Count -eq 0)
}
# ---------- ОТДЕЛЬНЫЕ ОКНА-ДИАЛОГИ САМОГО STEAM ----------
# Разновидность, пойманная живьём (2026-10-06, appid 4143670): сразу после «ИГРАТЬ» Steam показывает
# СВОЁ окно (заголовок «Диалоговое окно Steam», класс SDL_app, размер 700x480) с текстом про
# контроллер и ЗЕЛЕНОЙ кнопкой OK. Пока оно висит — игра НЕ запускается: процесса игры нет, STEP7
# ждёт 90 с и проваливает круг. В отличие от диалога установки (CEF-оверлей ВНУТРИ главного окна)
# здесь настоящий HWND, поэтому ищем как «Удаление»: класс + признак «процесс клиента Steam»,
# а кнопку бьём по ЦВЕТУ (режим 2 = синий или зелёный), а не по зашитым координатам.
function Get-SteamDialogWindows{
  $res=@()
  $pids=@(Get-SteamClientPids)
  $uninst=@($ui.uninstall_dialog.title)
  foreach($h in [NAT]::Tops()){
    if([NAT]::Cls($h) -ne $sdgClass){ continue }
    $t=([NAT]::Txt($h)).Trim()
    if($t.Length -eq 0){ continue }
    if($sdgExclude -contains $t){ continue }                       # главное окно / меню, не диалог
    $skip=$false
    foreach($u in $uninst){ if($u -and $t.IndexOf([string]$u,[StringComparison]::OrdinalIgnoreCase) -ge 0){ $skip=$true } }
    if($skip){ continue }                                          # «Удаление» подтверждает Do-Uninstall
    if([NAT]::Cloaked($h)){ continue }
    $pid_=[NAT]::Pid($h)
    if($pids -notcontains $pid_){ continue }                        # окно не от клиента Steam
    $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$r)
    if($r.left -lt 0){ continue }                                   # свёрнуто - кликать некуда
    $cw=$r.right-$r.left; $cht=$r.bottom-$r.top
    if($cw -lt 200 -or $cht -lt 150){ continue }
    $pn='(exited)'; try{ $pn=(Get-Process -Id $pid_ -ErrorAction Stop).ProcessName }catch{}
    $res+=,@{ hwnd=$h; pid=$pid_; proc=$pn; class=$sdgClass; title=$t; left=$r.left; top=$r.top; w=$cw; h=$cht; rect=(($r.left,$r.top,$r.right,$r.bottom) -join ',') }
  }
  return $res
}
# Ключ окна в списке НЕубиваемых: hwnd + размер. Размер в ключе обязателен: системой HWND
# переиспользуется, и новое окно с тем же hwnd, но другого размера - это ДРУГОЙ диалог, его трогать надо.
function SdgKey($w){ return ([string]$w.hwnd.ToInt64()+'|'+$w.w+'x'+$w.h) }
function Test-SdgDead([string]$k){ $e=$script:SdgFail[$k]; return ($null -ne $e -and [int]$e.n -ge $sdgDeadAfter) }
function Add-SdgFail($w,[string]$why){
  $k=SdgKey $w
  $e=$script:SdgFail[$k]; $n=if($e){[int]$e.n}else{0}; $n++
  $script:SdgFail[$k]=@{n=$n;why=$why}
  if($n -ge $sdgDeadAfter){
    Record-Foreign $w 'steam_dlg_dead'
    Log ('  помечаю диалог «'+$w.title+'» ('+$w.w+'x'+$w.h+') НЕУБИВАЕМЫМ после '+$n+' неудач ('+$why+') — в этом прогоне больше к нему не кликаю')
  }
}
# Возвращает $true, когда после всех проходов таких окон не осталось (новое может появиться после
# закрытия текущего - поэтому крутим проходы, как Skip-ComponentDialogs). вслепую НЕ кликаем:
# либо кнопка найдена по цвету, либо размер окна есть в accept_sizes (тогда работает смещение).
function Dismiss-SteamDialogs([string]$where){
  for($i=1;$i -le $sdgRounds;$i++){
    $d=@(Get-SteamDialogWindows)
    if($d.Count -eq 0){ return $true }
    # отсеиваем помеченные НЕубиваемыми ДО всяких кликов: иначе одно намертво висящее окно
    # (нет кнопки по цвету и размер не из accept_sizes) съедало Ensure-OnTop+скан на каждом тике
    $live=@(); $nDead=0
    foreach($w in $d){ if(Test-SdgDead (SdgKey $w)){ $nDead++ } else { $live+=$w } }
    if($live.Count -eq 0){
      if(-not $script:SdgDeadNoted){ $script:SdgDeadNoted=$true; Log ('  диалоги Steam трогать нечего: '+$nDead+' помечены НЕУБИВАЕМЫМИ (строки steam_dlg_dead в '+$foreignCsv+')') }
      return $true
    }
    Log ('  ДИАЛОГ STEAM ('+$where+'): отдельных окон '+$d.Count+' (живых '+$live.Count+', неубиваемых '+$nDead+') — жму подтверждающую кнопку (проход '+$i+')')
    $acted=$false
    foreach($w in $live){
      if(-not [NAT]::IsWindow($w.hwnd)){ continue }
      Record-Foreign $w 'steam_dlg'
      Log ('  окно: «'+$w.title+'» class='+$w.class+' proc='+$w.proc+' (pid='+$w.pid+') size='+$w.w+'x'+$w.h+' rect='+$w.rect)
      if(-not (Ensure-OnTop $w.hwnd $w.title)){ Log '  диалог НЕ вышел на передний план — клик был бы потерян'; Add-SdgFail $w 'не вышел на передний план'; continue }
      $b=Find-AccentButtonInRect $w.left $w.top $w.w $w.h $sdgWmin $sdgWmax $sdgMode 14 $w.hwnd
      $known=$false
      foreach($s in $sdgSizes){ if(@($s).Count -ge 2 -and $w.w -eq [int]$s[0] -and $w.h -eq [int]$s[1]){ $known=$true } }
      $cx=0; $cy=0; $how=''
      if($b){ $cx=$b.x; $cy=$b.y; $how='кнопка найдена по цвету ('+$b.w+'x'+$b.h+')' }
      elseif($known){ $cx=$w.left+$sdgOkX; $cy=$w.top+$sdgOkY; $how='смещение ok_offset (размер '+$w.w+'x'+$w.h+' из accept_sizes)' }
      else { Log '  подтверждающей кнопки не видно И размер окна не из accept_sizes — вслепую НЕ кликаю'; Record-Foreign $w 'steam_dlg_unknown'; Add-SdgFail $w 'нет кнопки и размер не из accept_sizes'; continue }
      [NAT]::Click($cx,$cy); $acted=$true
      Log ('  действие: '+$how+' @'+$cx+','+$cy)
      if(-not (Wait-ForeignGone $w.hwnd)){ [NAT]::TapKey(0x0D); Wait-ForeignGone $w.hwnd | Out-Null }
      if([NAT]::IsWindow($w.hwnd)){ Log '  окно НЕ закрылось — повторю в следующем проходе'; Record-Foreign $w 'steam_dlg_stuck'; Add-SdgFail $w 'окно не закрылось после клика' }
      else { Log '  ПОДТВЕРЖДЕНО: диалог Steam закрылся'; Record-Foreign $w 'steam_dlg_ok'; [void]$script:SdgFail.Remove((SdgKey $w)) }
    }
    if(-not $acted){ Start-Sleep -Milliseconds 500 }
  }
  # НЕубиваемое окно больше не считается проблемой: оно легальное (это Steam), просто не нажимается
  $rest=@(Get-SteamDialogWindows | Where-Object { -not (Test-SdgDead (SdgKey $_)) })
  return ($rest.Count -eq 0)
}
# Один вызов на каждую итерацию «жду запуска игры»: и системные диалоги компонентов, и собственные
# окна-диалоги Steam мешают появлению процесса игры, поэтому обрабатываются вместе.
# Каждый вызов ЗАМЕРЯЕТСЯ: «ждём 90 с» уже превращалось в десятки минут, и без цифр в логе
# невозможно узнать, кто тормозит - обход процессов с .Path, перечисление окон или пиксельный скан.
function Handle-LaunchBlockers([string]$where){
  $sa=[System.Diagnostics.Stopwatch]::StartNew(); Skip-ComponentDialogs $where | Out-Null; $sa.Stop()
  $sb=[System.Diagnostics.Stopwatch]::StartNew(); Dismiss-SteamDialogs $where | Out-Null; $sb.Stop()
  $tot=[Math]::Round($sa.Elapsed.TotalMilliseconds+$sb.Elapsed.TotalMilliseconds)
  if($tot -ge $PlaySlowMs){
    Log ('  МЕДЛЕННО ('+$where+'): скан занял '+$tot+' мс (окна компонентов '+[Math]::Round($sa.Elapsed.TotalMilliseconds)+' + диалоги Steam '+[Math]::Round($sb.Elapsed.TotalMilliseconds)+'); зависших окон за таймаут: '+[NAT]::TxtTimeouts+', снимков процессов: '+$script:ProcSnapReads+', последний '+$script:ProcSnapMs+' мс')
  }
  return $tot
}
# The library view can close BY ITSELF (Steam jumps to HOME after updates/notifications or when
# a stray click lands elsewhere) - a STEP2 pass does not guarantee STEP3/4 still see the library.
# EVERY step that works with the filtered list must call this: verify library is still shown,
# re-navigate via steam://open/library when it is not. Returns $true when library view is confirmed.
function Ensure-LibraryView{
  for($t=1;$t -le 3;$t++){
    if((Test-Phase 'library_open').ok){ return $true }
    Log ('  вид БИБЛИОТЕКИ не подтверждён (попытка '+$t+') — действие: открываю steam://open/library')
    Ensure-SteamWindow | Out-Null
    Invoke-SteamUri 'steam://open/library'; Start-Sleep -Milliseconds 1500
    if(Wait-Phase 'library_open'){ return $true }
  }
  return $false
}
# NOTE: install-dialog confirmation lives inline in the STEP5 wait-loop (Find-DialogBlueButton).
# CRITICAL there: never call Ensure-SteamWindow while the CEF overlay is up - it DISMISSES it;
# only a gentle ForceForeground right before the click is safe.
function AcfPath([int]$appid){ Join-Path $steamApps ("appmanifest_"+$appid+".acf") }
function Get-ManifestIds{ $ids=@(); Get-ChildItem $steamApps -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | ForEach-Object { $m=[regex]::Match($_.Name,'appmanifest_(\d+)\.acf'); if($m.Success){ $ids+=[int]$m.Groups[1].Value } }; return $ids }
# Read an appmanifest_*.acf WITHOUT ever throwing on a transient lock. Steam rewrites the .acf the
# instant it starts/finishes a download or flips install state; a plain Get-Content opens with
# FileShare.Read and dies with "файл используется другим процессом" (IOException) exactly then -
# this killed round 33 (appid=361630) at STEP7 (Get-GameProc). Open with FileShare.ReadWrite +
# short retries like Write-LogFile; on total failure return $null and let every caller treat the
# manifest as "unreadable this tick" (poll again) rather than crashing the whole round.
function Read-AcfText([int]$appid){
  $p=AcfPath $appid
  if(-not (Test-Path $p)){ return $null }
  for($t=1;$t -le 5;$t++){
    try{
      $fs=[System.IO.File]::Open($p,'Open','Read','ReadWrite')
      try{ $sr=New-Object System.IO.StreamReader($fs,(New-Object System.Text.UTF8Encoding($false))); $txt=$sr.ReadToEnd(); $sr.Dispose() } finally { $fs.Dispose() }
      return $txt
    } catch { Start-Sleep -Milliseconds 200 }
  }
  return $null
}
function Get-AppManifestState([int]$appid){ if(-not(Test-Path (AcfPath $appid))){ return @{exists=$false;flags=-1;size=0} }; $c=Read-AcfText $appid; if($null -eq $c){ return @{exists=$true;flags=-1;size=0} }; $mf=[regex]::Match($c,'"StateFlags"\s+"(\d+)"'); $ms=[regex]::Match($c,'"SizeOnDisk"\s+"(\d+)"'); $fl=if($mf.Success){[int]$mf.Groups[1].Value}else{-1}; $sz=if($ms.Success){[int64]$ms.Groups[1].Value}else{0}; return @{exists=$true;flags=$fl;size=$sz} }
# StateFlags - это БИТМАСКА, а не одно из «правильных» чисел. Бит 0x04 = Fully Installed,
# после НЕУДАЧНОГО запуска Steam дописывает 0x20 Files Missing (36 = 4|32) - игра на диске, ей
# чинят путь, а не перекачивают. Бит 0x40 Shared Only дописывает 68 = 4|64 (проверено 10.10 на
# appid=16030: манифест лежал с 68, а content_log в ту же секунду писал
# «AppID 16030 state changed : Fully Installed,Shared Only»). Прежняя проверка «flags -eq 4» на
# таких приложениях ВЕЧНО отвечала «не установлено» -> STEP5 возобновлял установку -> STEP6
# сжигал 1800 с -> круг за кругом (17 повторов за ночь). Поэтому проверяем именно бит 0x04
# (и не верим 0x01 Invalid). Битые/недокачанные загрузки остаются отвергнутыми: у них бита 4 нет
# (2, 514, 1026 и т.п.).
# SHARED-DEPOT EXCEPTION: демонстрационная оболочка, чьи байты примонтированы от приложения-
# владельца, законно показывает StateFlags=4 при SizeOnDisk=0 и ПУСТОМ InstalledDepots (проверено
# на 16032: «SharedDepots { "16031" "16030" }»). Старый критерий «size -gt 0» считал такую игру
# неустановленной, STEP5 звал steam://install, Steam качать было нечего, Wait-Install умирал по
# таймауту (круг 9, appid=1201780 «39 Days to Mars Demo»). Принимаем её установленной, если
# каталог установки реально наполнен (Get-AppInstallRoot читает UTF-8 installdir).
function Test-SharedDepotInstalled([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return $false }
  $c=Read-AcfText $appid
  if($null -eq $c){ return $false }
  if($c -notmatch '"SharedDepots"\s*\{\s*"'){ return $false }
  $root=Get-AppInstallRoot $appid
  if(-not $root -or -not (Test-Path -LiteralPath $root)){ return $false }
  return (@(Get-ChildItem -LiteralPath $root -File -Recurse -Force -ErrorAction SilentlyContinue | Select-Object -First 1).Count -gt 0)
}
# ВТОРОЙ сорт таких приложений (13.10, appid=2856010 «九条命 Demo»): StateFlags=4, SizeOnDisk=0,
# InstalledDepots ПУСТО, SharedDepots -> 228980 (Steamworks Common Redistributables), а каталог
# установки СУЩЕСТВУЕТ, НО СОВЕРШЕННО ПУСТОЙ (0 файлов). У приложения нет ни одного СВОЕГО депота:
# качать ему нечего и в свой каталог Steam не кладёт ничего. Прежнее правило «каталог наполнен» такую
# игру ВЕЧНО считало неустановленной -> STEP5 звал «УСТАНОВИТЬ» (кнопки на странице нет) -> STEP6
# сжигал 1800 с на каждом круге, лист библиотеки не двигался. Признак «установлена, потому что качать
# нечего»: своих депотов ноль, общие есть, и КАЖДЫЙ app-владелец общего депота сам полностью
# установлен (бит 0x04).
function Test-SharedDepotShell([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return $false }
  $c=Read-AcfText $appid
  if($null -eq $c){ return $false }
  if($c -notmatch '"SharedDepots"\s*\{\s*"'){ return $false }
  # есть СВОИ депоты -> байты обязаны лежать у неё в каталоге, оболочкой это не является
  if($c -match '"InstalledDepots"\s*\{\s*"'){ return $false }
  $owners=@()
  foreach($m in [regex]::Matches($c,'"SharedDepots"\s*\{([^}]*)\}')){
    foreach($mm in [regex]::Matches($m.Groups[1].Value,'"(\d+)"\s+"(\d+)"')){ $owners+=[int]$mm.Groups[2].Value }
  }
  $owners=@($owners | Select-Object -Unique)
  if($owners.Count -eq 0){ return $false }
  foreach($o in $owners){
    if(-not (Test-Path (AcfPath $o))){ return $false }
    $so=Get-AppManifestState $o
    if(($so.flags -band 4) -ne 4){ return $false }
  }
  return $true
}
function Test-Installed([int]$appid){
  $s=Get-AppManifestState $appid
  if(-not $s.exists -or $s.flags -lt 0){ return $false }
  if(($s.flags -band 1) -eq 1){ return $false }
  if(($s.flags -band 4) -ne 4){ return $false }
  return ($s.size -gt 0 -or (Test-SharedDepotInstalled $appid) -or (Test-SharedDepotShell $appid))
}
# Приложение-оболочка общего депота (бит 0x40 Shared Only): контент принадлежит ДРУГОМУ app, сама
# она никогда не бывает той игрой, чью страницу кликнули в библиотеке, и никогда не дойдёт до
# «чистых» флагов. Её нельзя ни ждать как установку, ни ставить отдельной командой - только
# чистить на диске вместе с реальным продуктом.
function Test-SharedOnlyApp([int]$appid){
  $s=Get-AppManifestState $appid
  if(-not $s.exists -or $s.flags -lt 0){ return $false }
  return (($s.flags -band 64) -eq 64)
}
# Из кучи манифестов выбираем «игру прогона»: сначала самостоятельные приложения, оболочки общего
# депота - только как владельцев контента (их удалим в STEP8). Ранее брался $ids[0], а
# Get-ManifestIds перебирает файлы по имени, то есть 16030 (оригинал) шёл ПЕРЕД 16032 (демо) -
# круг отслеживал не то приложение и вечно не дожидался установки.
function Select-TargetAppid($ids){
  $own=@(); $shells=@()
  foreach($id in @($ids)){ if(Test-SharedOnlyApp ([int]$id)){ $shells+=[int]$id } else { $own+=[int]$id } }
  if($own.Count -gt 0){
    # 24.10: на диске может висеть НЕСКОЛЬКО остаточных манифестов прошлых кругов, и младший appid
    # вовсе не обязан быть той игрой, что открыта на странице. Признак открытой игры — ЗЕЛЁНАЯ
    # «ИГРАТЬ», то есть она ПОЛНОСТЬЮ установлена (бит 0x04). Битый остаток Corrupt disk
    # (2438150 «A Void Hope Demo»: StateFlags=1538, SizeOnDisk=0, 430 МБ мёртвого staging) бита 4
    # не имеет и кнопки на странице не даёт — а старый $own[0] брал именно его (младший appid), и
    # круг вечно падал «нет синей кнопки УСТАНОВИТЬ», хотя на экране стояла установленная
    # «A Wonder» (683930) с зелёной «ИГРАТЬ». Поэтому среди своих приложений сначала пробуем
    # полностью установленные (они и есть игра на странице), и лишь если таких нет — прежний $own[0].
    $instl=@($own | Where-Object { Test-Installed ([int]$_) })
    if($instl.Count -gt 0){ return @{ appid=[int]$instl[0]; shells=$shells } }
    return @{ appid=[int]$own[0]; shells=$shells }
  }
  if($shells.Count -gt 0){ return @{ appid=$shells[0]; shells=@() } }
  return @{ appid=0; shells=@() }
}
# «Приложения того же продукта»: у демо байты лежат в манифесте владельца (SharedDepots
# "<depot>" "<owner>"; для 16032 это 16031 -> 16030), плюс любой Shared Only манифест с тем же
# каталогом установки. После удаления демо надо удалить и их, иначе на диске остаётся
# ОРИГИНАЛЬНАЯ игра с полностью скачанным контентом.
function Get-ProductAppids([int]$appid){
  $res=@()
  $c=Read-AcfText $appid
  if($null -ne $c){
    $mi=[regex]::Match($c,'"SharedDepots"\s*\{([^}]*)\}')
    if($mi.Success){
      foreach($m in [regex]::Matches($mi.Groups[1].Value,'"(\d+)"\s+"(\d+)"')){
        $own=[int]$m.Groups[2].Value
        if($own -ne $appid){ $res+=$own }
      }
    }
  }
  $d1=Get-AppInstallRoot $appid
  if($d1){
    $d1l=$d1.ToLowerInvariant().TrimEnd('\')
    foreach($id in @(Get-ManifestIds)){
      if($id -eq $appid){ continue }
      if(-not (Test-SharedOnlyApp $id)){ continue }
      $d2=Get-AppInstallRoot $id
      if($d2 -and $d2.ToLowerInvariant().TrimEnd('\') -eq $d1l){ $res+=$id }
    }
  }
  return @($res | Select-Object -Unique)
}
function Invoke-SteamUri([string]$uri){ Start-Process $uri }
# ---------- ОБСЛУЖИВАНИЕ ДИСКА: свободное место, кэш Steam, осиротевшие каталоги ----------
# Что тут важно, помимо очевидного «освободить место»:
#   * НИКОГДА не трогаем steamapps\downloading (идущая закачка), appmanifest_*.acf, appcache\stats
#     и appcache\librarycache\assetcache.vdf. Последние два нужны build_queue.ps1: по stats
#     вычитается наигранное, по assetcache берётся владение appid. Снёс их - очередь не построить.
#   * сбой чистки не имеет права валить круг: живой Steam держит файлы кэша, поэтому всё через
#     try/catch, занятое молча пропускается, а не удаляется «как получится».
#   * неумение померить место НЕ останавливает работу: в этом случае считаем, что место есть.
function Get-SteamDriveLetter{ try{ return ([string]$steamApps).Substring(0,1) }catch{ return 'C' } }
function Get-FreeGB{
  try{ $di=New-Object System.IO.DriveInfo(((Get-SteamDriveLetter)+':\')); return [Math]::Round($di.AvailableFreeSpace/1GB,1) }catch{ return 999 }
}
# Обход каталога БЕЗ захода в репарс-поинты. Это не косметика: Materialize-LaunchDir (пункт 11)
# кладёт в каталог запуска джанкшены, ведущие в соседний каталог той же игры, а рекурсивный обход
# PS 5.1 залезает ВНУТРЬ ссылки и сносит оригинал по ту сторону. Списки собираем ручным обходом,
# ссылки потом снимаем точечно - саму ссылку, а не её цель.
function Gather-PurgeLists([string]$dir,[int]$depth){
  foreach($f in @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)){ [void]$script:purgeFiles.Add($f) }
  foreach($d in @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)){
    if($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint){ [void]$script:purgeLinks.Add($d.FullName); continue }
    [void]$script:purgeDirs.Add(@{ p=$d.FullName; d=$depth })
    if($depth -lt 24){ Gather-PurgeLists $d.FullName ($depth+1) }
  }
}
# Сносит дерево и возвращает ЧИСЛО ОСВОБОЖДЁННЫХ байт (не «найдено»): файлы, которые держит Steam,
# остаются, и каталог вместе с ними - вернёмся к нему в следующий раз.
function Purge-DirTree([string]$rootDir){
  if(-not (Test-Path -LiteralPath $rootDir)){ return [int64]0 }
  $script:purgeFiles=New-Object System.Collections.ArrayList
  $script:purgeDirs=New-Object System.Collections.ArrayList
  $script:purgeLinks=New-Object System.Collections.ArrayList
  Gather-PurgeLists $rootDir 0
  $freed=[int64]0
  foreach($f in $script:purgeFiles){
    $b=[int64]0; try{ $b=[int64]$f.Length }catch{}
    try{ $f.IsReadOnly=$false }catch{}
    try{ $f.Delete(); $freed+=$b }catch{}
  }
  foreach($l in $script:purgeLinks){ try{ [System.IO.Directory]::Delete($l) }catch{ try{ Remove-Item -LiteralPath $l -Force -ErrorAction SilentlyContinue }catch{} } }
  # каталоги - от глубоких к мелким и только те, что успели опустеть
  foreach($e in ($script:purgeDirs | Sort-Object { $_.d } -Descending)){
    try{ if(@(Get-ChildItem -LiteralPath $e.p -Force -ErrorAction SilentlyContinue).Count -eq 0){ [System.IO.Directory]::Delete($e.p) } }catch{}
  }
  try{ if(@(Get-ChildItem -LiteralPath $rootDir -Force -ErrorAction SilentlyContinue).Count -eq 0){ [System.IO.Directory]::Delete($rootDir) } }catch{}
  return $freed
}
# installdir ЖИВЫХ манифестов = то, что удалять нельзя. Считаем число непрочитанных манифестов:
# Read-AcfText молча вернёт $null, если Steam в эту секунду перпишет .acf, а без installdir живой
# игры её каталог выглядел бы осиротевшим. Вызов обязан посмотреть на $script:AcfUnresolved.
function Get-LiveInstallInfo{
  $ids=@(Get-ManifestIds)
  $dirs=New-Object System.Collections.Generic.HashSet[string]
  foreach($id in $ids){
    $d=Get-AppInstallRoot ([int]$id)
    if($d){ [void]$dirs.Add($d.ToLowerInvariant().TrimEnd('\')) } else { $script:AcfUnresolved=$script:AcfUnresolved+1 }
  }
  return @{ ids=$ids; dirs=$dirs }
}
function Test-DirHasRunningProc([string]$dir){
  [void](Update-ProcSnap $false)
  $key=$dir.ToLowerInvariant().TrimEnd('\')+'\'
  foreach($e in $script:ProcSnap.Values){ if($e.path -and $e.path.ToLowerInvariant().StartsWith($key)){ return $true } }
  return $false
}
# Каталог steamapps\common без «своего» манифеста = мусор уже удалённой игры: Steam сносит свои
# файлы, но папку оставляет, а после починки пути запуска (пункт 11) там ещё и джанкшены/жёсткие
# ссылки, которые его удалитель не ведает. Проверка «удалено» по одному исчезновению .acf этого не
# ловила: 12.10 в common висело 91 каталог при ДВУХ манифестах (0.28 GB, и это только наработки
# первых сотен кругов). Осиротевшим считается каталог, который не назван ни в одном installdir, -
# а недокачанная остаточная установка и игра в разгаре ВСЕГДА имеют манифест, значит защищены.
function Remove-OrphanInstallDirs([string]$where){
  $res=@{ dirs=0; mb=0 }
  if(-not $dgPurgeOrphans){ return $res }
  $common=Join-Path $steamApps 'common'
  if(-not (Test-Path -LiteralPath $common)){ return $res }
  $script:AcfUnresolved=0
  $live=Get-LiveInstallInfo
  if($script:AcfUnresolved -gt 0){
    Log ('  orphan ('+$where+'): '+$script:AcfUnresolved+' манифест(ов) не прочитано — осиротевшие каталоги НЕ трогаю (под угрозой живая игра)')
    return $res
  }
  $n=0; $freed=[int64]0
  foreach($d in @(Get-ChildItem -LiteralPath $common -Directory -Force -ErrorAction SilentlyContinue)){
    $key=$d.FullName.ToLowerInvariant().TrimEnd('\')
    if($live.dirs.Contains($key)){ continue }
    if(Test-DirHasRunningProc $d.FullName){ Log ('  orphan: под '+$d.Name+' живёт процесс — НЕ трогаю'); continue }
    $b=Purge-DirTree $d.FullName
    $n++; $freed+=$b
    $left=if(Test-Path -LiteralPath $d.FullName){' (часть держит Steam, каталог остался)'}else{''}
    Log ('  orphan: сносим каталог уже удалённой игры '+$d.Name+' — освобождено '+[Math]::Round($b/1MB,1)+' MB'+$left)
  }
  if($n -gt 0){ Log ('  orphan ('+$where+'): каталогов '+$n+', освобождено '+[Math]::Round($freed/1MB,1)+' MB') }
  $res=@{ dirs=$n; mb=[Math]::Round($freed/1MB,1) }
  return $res
}
# Что чистим и почему именно это:
#   1) appcache\appinfo.vdf.temp*, appcache\*~RF*.TMP, steamapps\*~RF*.TMP — осколки незавершённых
#      пересборок кэша метаданных: Steam бросает их, если умер посреди записи, и сам обратно НЕ
#      удаляет никогда (12.10 — 461 MB такого хлама рядом с живым appinfo.vdf на 186 MB);
#   2) appcache\librarycache\<appid> — кэш арта и метаданных библиотеки. Растёт ровно из-за нашей
#      задачи: у клиента по каталогу на приложение библиотеки (51 793 appid => 21.79 GB на 12.10).
#      Берём только каталоги с ИМЕНЕМ-ЧИСЛОМ, только старше librarycache_age_days и только без
#      живого манифеста; плоские файлы вида <appid>_logo.jpg — тем же правилом. assetcache.vdf и
#       прочее НЕ по маске чисел — не трогаем.
function Invoke-CacheTrim([string]$where,[double]$ageDays=-1,[switch]$Force,[switch]$NoLibCache){
  if($ageDays -lt 0){ $ageDays=$dgLibCacheAgeDays }
  $ac=Join-Path $steamRoot 'appcache'
  $freed=[int64]0; $tmpN=0; $libN=0
  foreach($pat in @((Join-Path $ac 'appinfo.vdf.temp*'),(Join-Path $ac '*~RF*.TMP'),(Join-Path $steamApps '*~RF*.TMP'))){
    foreach($f in @(Get-ChildItem -Path $pat -File -Force -ErrorAction SilentlyContinue)){
      $b=[int64]0; try{ $b=[int64]$f.Length }catch{}
      try{ $f.Delete(); $freed+=$b; $tmpN++ }catch{}
    }
  }
  # обход 54 131 каталогов librarycache - ДОРОГОЙ, поэтому в цикле он включается только при реальном
  # давлении диска (см. Rounds-цикл); в аварийной чистке и в ручном -TrimNow он обязателен.
  # -Force ОТМЕНЯЕТ только ограничение по возрасту, а не запрет из конфига: оператор, сказавший
  # trim_librarycache=false, не должен получать снос библиотеки в аварийной чистке (проверено офлайн
  # test_disk_guard.ps1, сценарий «запрет из конфига сильнее -Force»).
  if($dgTrimLibCache -and -not $NoLibCache){
    $lc=Join-Path $ac 'librarycache'
    if(Test-Path -LiteralPath $lc){
      $cut=(Get-Date).AddDays(-$ageDays)
      $live=@{}; foreach($id in @(Get-ManifestIds)){ $live[[string]$id]=$true }
      foreach($d in @(Get-ChildItem -LiteralPath $lc -Directory -Force -ErrorAction SilentlyContinue)){
        if($d.Name -notmatch '^\d+$'){ continue }
        if($live.ContainsKey($d.Name)){ continue }
        if(-not $Force -and $d.LastWriteTime -gt $cut){ continue }
        $b=Purge-DirTree $d.FullName
        if($b -gt 0){ $freed+=$b; $libN++ }
      }
      foreach($f in @(Get-ChildItem -LiteralPath $lc -File -Force -ErrorAction SilentlyContinue)){
        if($f.Name -notmatch '^\d+'){ continue }
        if(-not $Force -and $f.LastWriteTime -gt $cut){ continue }
        $b=[int64]0; try{ $b=[int64]$f.Length }catch{}
        try{ $f.Delete(); $freed+=$b; $libN++ }catch{}
      }
    }
  }
  $mb=[Math]::Round($freed/1MB,1)
  $t1=[string]$tmpN; $t2=[string]$libN
  Log ('  trim ('+$where+'): temp-осколков '+$t1+', каталогов/файлов библиотеки '+$t2+', освобождено '+$mb+' MB; свободно '+[string](Get-FreeGB)+' GB')
  return @{ mb=$mb; tmp=$tmpN; lib=$libN }
}
# ТОЧЕЧНАЯ ЧИСТКА ПОСЛЕ УДАЛЕНИЯ ИГРЫ (13.10, требование оператора: «очистка должна работать при/
# после удаления игры, чтобы чистить кэш и прочий мусор»). Полный обход 54 258 каталогов librarycache
# для этого не нужен: за круг удаляется ОДИН appid (плюс его оболочки), поэтому сносим ЕГО кэш
# точечно — каталог appcache\librarycache\<appid> и плоские файлы <appid>_<что-то>. Безопасность:
# appid приходит только списком удалённых, имя проверяется на «только цифры», живой манифест — повод
# НЕ чистить (игра ещё установлена), а assetcache.vdf и прочие плоские файлы под маску не попадают.
function Remove-LibCacheFor($appids){
  $res=@{ objs=0; mb=0 }
  $lc=Join-Path (Join-Path $steamRoot 'appcache') 'librarycache'
  if(-not (Test-Path -LiteralPath $lc)){ return $res }
  $total=[int64]0
  foreach($id in @($appids)){
    $s=[string]$id
    if($s -notmatch '^\d+$'){ continue }
    if(Test-Path (AcfPath ([int]$s))){ continue }   # манифест жив - игра ещё на диске, её арт не трогаем
    $freed=[int64]0; $n=0
    $d=Join-Path $lc $s
    if(Test-Path -LiteralPath $d){ $freed+=[int64](Purge-DirTree $d); $n++ }
    foreach($f in @(Get-ChildItem -LiteralPath $lc -File -Force -Filter ($s+'_*') -ErrorAction SilentlyContinue)){
      $b=[int64]0; try{ $b=[int64]$f.Length }catch{}
      try{ $f.Delete(); $freed+=$b; $n++ }catch{}
    }
    if($n -gt 0){
      $res.objs+=$n; $total+=$freed
      Log ('  libcache: снесён кэш appid='+$s+' — '+[string]$n+' объект(ов) на '+[Math]::Round($freed/1MB,1)+' MB')
    }
  }
  $res.mb=[Math]::Round($total/1MB,1)
  return $res
}
# Уборка сразу после удаления: кэш удалённых appid + temp-осколки метаданных. Осиротевшие каталоги
# common сносит сам STEP8 (Remove-OrphanInstallDirs), дорогой обход всей библиотеки остаётся
# плановому trim_every_rounds / давлению диска. Ничего из этого не имеет права валить круг.
function Invoke-PostUninstallClean([string]$where,$appids){
  if(-not $dgCleanAfterUninstall){ Log ('  диск ('+$where+'): ui.disk_guard.clean_after_uninstall=false — после удаления не убираю'); return }
  try{
    $c=Remove-LibCacheFor $appids
    $t=Invoke-CacheTrim ($where+' — temp-осколки') (-1) -NoLibCache
    Log ('  диск ('+$where+'): убрано кэша библиотеки '+[string]$c.objs+' объект(ов) на '+[string]$c.mb+' MB + temp-осколков '+[string]$t.tmp+'; свободно '+[string](Get-FreeGB)+' GB')
  } catch { Log ('  диск ('+$where+'): чистка после удаления не удалась ('+$_.Exception.Message+') — круг НЕ валим') }
}
# Ворота ПЕРЕД закачкой. Мало места — пробуем освободить (агрессивно, без ограничения по возрасту),
# и только если не помогло — возвращаем $false. Сообщение всегда помечается маркером «МАЛО МЕСТА»:
# по нему цикл отличает нехватку диска от поломки Steam и НЕ жжёт эскалацию (перезапуск клиента
# место не освободит, а три попытки прогона съедят полчаса впустую).
function Test-DiskRoom([string]$where){
  $free=Get-FreeGB
  if(-not $dgEnabled){
    Log ('  диск ('+$where+'): свободно '+[string]$free+' GB — гейт по месту ОТКЛЮЧЁН (ui.disk_guard.enabled=false), цикл не останавливаю; следи за диском сам')
    return $true
  }
  if($free -ge $dgMinFreeGB){ return $true }
  Log ('  диск ('+$where+'): свободно '+[string]$free+' GB, порога '+[string]$dgMinFreeGB+' GB нет — пробую аварийную чистку кэша')
  Invoke-CacheTrim ('аварийная чистка: '+$where) 0 -Force | Out-Null
  $free=Get-FreeGB
  if($free -ge $dgMinFreeGB){ Log ('  аварийная чистка помогла: снова '+[string]$free+' GB'); return $true }
  Log ('  МАЛО МЕСТА ('+$where+'): свободно '+[string]$free+' GB, нужно '+[string]$dgMinFreeGB+' GB. Живой Steam держит кэш руками, поэтому полное освобождение возможно только с закрытым клиентом: killcycle.ps1, закрыть Steam, затем disk_trim.ps1 -Do')
  return $false
}
# Отчёт «где место» ТЕМ ЖЕ кодом, которым цикл чистит, но БЕЗ удалений. Рекурсивные размеры не
# мерим: 54 131 каталог — это минуты, а считать надо быстро.
function Report-DiskState([string]$where){
  $ac=Join-Path $steamRoot 'appcache'; $lc=Join-Path $ac 'librarycache'; $common=Join-Path $steamApps 'common'
  $free=Get-FreeGB
  Log ('ДИСК ('+$where+'): том '+[string](Get-SteamDriveLetter)+': свободно '+[string]$free+' GB, порог цикла '+[string]$dgMinFreeGB+' GB (ui.disk_guard.min_free_gb)')
  $tmp=@(Get-ChildItem -Path (Join-Path $ac '*') -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '~RF|\.temp\d+$' })
  $tmpmb=[Math]::Round((($tmp | Measure-Object Length -Sum).Sum)/1MB,1)
  Log ('  appcache: temp-осколков '+[string]$tmp.Count+' на '+[string]$tmpmb+' MB (берёт аварийная чистка)')
  if(Test-Path -LiteralPath $lc){
    $dirs=@(Get-ChildItem -LiteralPath $lc -Directory -Force -ErrorAction SilentlyContinue)
    $cut=(Get-Date).AddDays(-$dgLibCacheAgeDays)
    $old=@($dirs | Where-Object { $_.LastWriteTime -le $cut -and $_.Name -match '^\d+$' })
    Log ('  librarycache: каталогов appid '+[string]$dirs.Count+', кандидатов на снос (старше '+[string]$dgLibCacheAgeDays+' дн.) '+[string]$old.Count+'; assetcache.vdf не трогаем')
  }
  if(Test-Path -LiteralPath $common){
    $script:AcfUnresolved=0
    $live=Get-LiveInstallInfo
    $orph=@(foreach($d in @(Get-ChildItem -LiteralPath $common -Directory -Force -ErrorAction SilentlyContinue)){ $k=$d.FullName.ToLowerInvariant().TrimEnd('\'); if(-not $live.dirs.Contains($k)){ $d.Name } })
    $show=(($orph | Select-Object -First 12) -join '; ')
    $warn=if($script:AcfUnresolved -gt 0){' — ВНИМАНИЕ: '+[string]$script:AcfUnresolved+' манифест(ов) не прочитано, чистка молчит'}else{''}
    Log ('  steamapps\common: живых манифестов '+[string]$live.ids.Count+', каталогов-сирот '+[string]$orph.Count+$warn+' :: '+$show)
  }
  Log ('  правила: downloading/appmanifest_*.acf/appcache\stats/assetcache.vdf НЕ трогаются никогда')
  $vh=Get-VolumeHealth ([string](Get-SteamDriveLetter))
  if($vh){ Log ('  здоровье тома '+[string](Get-SteamDriveLetter)+': HealthStatus='+$vh.health+' OperationalStatus='+$vh.op+$(if($dgVolumeHealth){''}else{' (гейт volume_health ВЫКЛЮЧЕН в конфиге)'})) }
  else { Log ('  здоровье тома '+[string](Get-SteamDriveLetter)+': Get-Volume не ответил (на системном томе требует прав) - гейт молчит') }
  $nt=Get-NtfsDamageEvidence $dgNtfsHours
  if($nt){ Log $nt }
}
# ---------- ЗДОРОВЬЕ ТОМА (23.10) ----------
# Повреждение NTFS на томе ВМ Steam показывает той же строкой, что и битый depot: 'File commit
# failed: ... (Corrupt disk)'. Разница принципиальная: тут виноват НЕ контент, а диск, и перекачкой
# или удалением игры это НЕ лечится (в skip-list такую игру писать нельзя - иначе в «навсегда битые»
# ушла бы вся БИБЛИОТЕКА). ОС знает о проблеме ЗАРАНЕЕ: Get-Volume по такому тому даёт
# HealthStatus=Warning и OperationalStatus='Full Repair Needed', а в System-логе лежат записи
# Ntfs id=55/132 (23.10: повреждение с 00:35, а цикл крутился и ждал установки до 20:30). Поэтому
# гейт стоит ДО первой закачки. Не сумел померить = НЕ останавливаю (нет измерения - не авария).
function Get-VolumeHealth([string]$driveLetter){
  try{
    $v=@(Get-Volume -DriveLetter $driveLetter -ErrorAction SilentlyContinue)
    if($v.Count -eq 0){ return $null }
    return @{ health=[string]$v[0].HealthStatus; op=[string]$v[0].OperationalStatus }
  } catch { return $null }
}
function Test-VolumeHealthy([string]$where){
  if(-not $dgVolumeHealth){ return $true }
  $d=[string](Get-SteamDriveLetter)
  $v=Get-VolumeHealth $d
  if(-not $v){ Log ('  том ('+$where+'): здоровье тома '+$d+': не измерить (Get-Volume недоступен) — НЕ останавливаю'); return $true }
  if((-not $v.health -or $v.health -eq 'Healthy') -and -not ($v.op -match '(?i)repair')){ return $true }
  $script:EnvStopNote='том '+$d+': HealthStatus='+$v.health+', OperationalStatus='+$v.op
  Log ('  ТОМ ПОВРЕЖДЁН ('+$where+'): '+$script:EnvStopNote+' — установка будет падать на коммите с «Corrupt disk», и это НЕ вина игры')
  return $false
}
# Признания самой ОС в повреждении файловой системы, которых Get-Volume УЖЕ не видит. Дело вот в
# чём: NTFS чинит метаданные на лету, после этого том снова «Healthy», а установка всё равно падает,
# потому что для полного восстановления Windows сам просит офлайн-проверку. 23.10 по этому тому:
# 00:35 id=55 «Обнаружено повреждение в структуре файловой системы на томе C:», 07:10 id=98 «том
# необходимо перевести в автономный режим для полной проверки диска — запустите CHKDSK /F», и шторм
# id=130 «структура восстановлена» + id=132 «за короткий период слишком много событий восстановления»
# в 19:56:56 — за 27 секунд до того, как Steam не смог закоммитить файл с (Corrupt disk). Поэтому
# ЭТО СПРАВКА, А НЕ ГЕЙТ: вставать по одной записи в логе нельзя (том может быть уже вылечен, а
# флаг id=98 живёт до первой офлайн-проверки), но оператор обязан видеть её в отчёте -DiskNow
# и в тексте остановки, иначе он будет лечить Steam вместо диска. Функция ВСЕГДА возвращает строку
# (пустую, если мерить нечем или находок нет), поэтому зовущий её обязан сам проверить непустоту.
function Get-NtfsDamageEvidence([int]$hours){
  if($hours -le 0){ return '' }
  $ids=@{ 55='повреждение структуры ФС'; 98='просит офлайн CHKDSK /F'; 132='слишком много событий восстановления' }
  $since=(Get-Date).AddHours(-$hours)
  $rows=@()
  foreach($p in @('Ntfs','Microsoft-Windows-Ntfs')){
    try{
      $ev=@(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName=$p; StartTime=$since; Level=1,2,3} -ErrorAction SilentlyContinue |
            Where-Object { $ids.Keys -contains $_.Id })
      foreach($e in $ev){ $rows+=$e }
    } catch {}
  }
  if($rows.Count -eq 0){ return '' }
  $newest=$rows[0]; foreach($e in $rows){ if($e.TimeCreated -gt $newest.TimeCreated){ $newest=$e } }
  $cnt=@{}
  foreach($e in $rows){ $k=[string]$e.Id; if($cnt.ContainsKey($k)){ $cnt[$k]=[int]$cnt[$k]+1 } else { $cnt[$k]=1 } }
  $parts=@(foreach($k in ($cnt.Keys | Sort-Object {[int]$k})){ $k+' x'+[string]$cnt[$k]+$(if($ids[[int]$k]){' ('+$ids[[int]$k]+')'}else{''}) })
  return ('  NTFS за '+[string]$hours+' ч: '+($parts -join ', ')+' — последняя запись '+[string]$newest.TimeCreated+': '+(((([string]$newest.Message) -split "`r?`n") | Where-Object { $_.Trim() } | Select-Object -First 1))+' — сам по себе круг НЕ валит, но если коммиты падают с «Corrupt disk», чинить надо том (chkdsk), а не Steam')
}
# ---------- СПИСОК ПРОПУЩЕННЫХ ИГР (требование задачи: «игру с ошибкой загрузки пропускать и
# ЗАПОМИНАТЬ», пункт 6 AGENTS.md) ----------
# Файл data\steam_skip_list.csv — уже формат проекта: его читает build_queue.ps1 и исключает эти
# appid из очереди. Живой UI-цикл файл раньше НЕ трогал вовсе, поэтому игра, у которой Steam не
# качает ни байта (или качать нечего, но и запускать нечего), вставала ПЕРВОЙ строкой фильтра
# «Незапущенные» и круги по ней повторялись до бесконечности — запоминать было негде.
$skipCsvPath=Join-Path $PSScriptRoot 'data\steam_skip_list.csv'
function Read-SkipList{
  $map=@{}
  if(-not (Test-Path -LiteralPath $skipCsvPath)){ return $map }
  $rows=@()
  try{ $rows=@(Import-Csv -LiteralPath $skipCsvPath -ErrorAction Stop) }
  catch{ Log ('  skip-список не прочитан ('+$skipCsvPath+'): '+$_.Exception.Message); return $map }
  foreach($r in $rows){
    $a=0
    if([int]::TryParse(([string]$r.appid).Trim(),[ref]$a)){ $map[[string]$a]=[string]$r.reason }
  }
  return $map
}
function Get-AppName([int]$appid){
  $c=Read-AcfText $appid
  if($null -eq $c){ return '' }
  return [regex]::Match($c,'"name"\s+"([^"]*)"').Groups[1].Value
}
# Добавить/обновить строку. Перезаписываем весь файл (он маленький, формат ровно тот же, что у
# Export-Csv), поэтому «times_seen» честный счётник попыток, а first_seen никогда не теряется.
function Add-ToSkipList([int]$appid,[string]$reason){
  if($appid -le 0){ return }
  if($sharedIds -contains $appid){ Log ('  skip-список: appid='+$appid+' — клиентское общее приложение, НЕ записываю'); return }
  $rows=@()
  if(Test-Path -LiteralPath $skipCsvPath){ try{ $rows=@(Import-Csv -LiteralPath $skipCsvPath -ErrorAction Stop) }catch{ $rows=@() } }
  $found=$null
  foreach($r in $rows){ if(([string]$r.appid).Trim() -eq [string]$appid){ $found=$r; break } }
  if($found){
    $ts=0; [void]([int]::TryParse([string]$found.times_seen,[ref]$ts))
    $found.times_seen=[string]($ts+1)
    if($reason -and -not $found.reason){ $found.reason=$reason }
  } else {
    $rows+=([pscustomobject]@{ appid=[string]$appid; name=(Get-AppName $appid); reason=$reason; first_seen=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); times_seen='1' })
  }
  for($t=1;$t -le 3;$t++){
    try{
      $rows | Select-Object appid,name,reason,first_seen,times_seen | Export-Csv -LiteralPath $skipCsvPath -NoTypeInformation -Encoding utf8
      Log ('  skip-список: записан appid='+$appid+' ('+$reason+') — всего строк '+[string]@($rows).Count+' в '+$skipCsvPath)
      return
    } catch{ Start-Sleep -Milliseconds 300 }
  }
  Log ('  skip-список: НЕ удалось записать appid='+$appid+' (файл занят: '+$skipCsvPath+')')
}
# Есть ли в каталоге установки ЧТО-ТО ЗАПУСКАЕМОЕ. Нужно ДО STEP7: игра вида 2856010 формально
# «установлена» (бит 0x04), но каталог её пуст (0 файлов), потому что СВОИХ депотов нет — запускать
# её Steamу принципиально нечем, и прогон по такой игре не может завершиться никогда. Джанкшены и
# жёсткие ссылки (пункт 11) считаем признаком содержимого: их цель проверяет починка пути запуска.
function Test-HasExeContent([int]$appid){
  $root=Get-AppInstallRoot $appid
  if(-not $root){ return $true }
  if(-not (Test-Path -LiteralPath $root)){ return $true }   # каталога нет — это решает STEP7/repair
  $stack=New-Object System.Collections.Stack
  $stack.Push($root); $seen=0
  while($stack.Count -gt 0){
    if($seen -ge 3000){ return $true }   # обход упёрся в потолок — содержимое есть, не рискуем
    $d=[string]$stack.Pop(); $seen++
    foreach($f in @(Get-ChildItem -LiteralPath $d -File -Filter *.exe -Force -ErrorAction SilentlyContinue)){ return $true }
    foreach($s in @(Get-ChildItem -LiteralPath $d -Directory -Force -ErrorAction SilentlyContinue)){
      if($s.Attributes -band [IO.FileAttributes]::ReparsePoint){ return $true }
      $stack.Push($s.FullName)
    }
  }
  return $false
}
# ---------- ЗДОРОВЬЕ КЛИЕНТА STEAM ----------
# Процесс steam.exe может ЖИТЬ, а UI уже нет: после убийства/краха игры (или рендера
# steamwebhelper) главное окно исчезает, в трее остаётся иконка. Клиент при этом честно принимает
# steam://uninstall/<id> (строка в console_log), но модалку «Удаление» не показывает — ожидатель
# сжигает 3x30 с плюс таймаут ожидания удаления, и круг висит впустую. Поэтому перед ЛЮБЫМ
# диалогом проверяется именно UI, а не только наличие процесса.
function Test-SteamProcess{ return [bool](Get-Process steam -ErrorAction SilentlyContinue) }
function Test-SteamUi{
  $h=[NAT]::Find(@('Steam'))
  return @{ proc=(Test-SteamProcess); hwnd=$h; win=($h -ne [IntPtr]::Zero) }
}
# Принял ли клиент URI: 'ExecuteSteamURL: "steam://uninstall/123"' в console_log. $null — лог
# недоступен/не читается, $true/$false — принял/нет. Разделяет «клиенту всё равно» и
# «клиент принял, но окно не показал».
function Test-SteamUriAccepted([string]$uri,[long]$fromLen){
  if(-not (Test-Path $consoleLog)){ return $null }
  $txt=''
  try{
    $fs=[System.IO.File]::Open($consoleLog,'Open','Read','ReadWrite')
    try{ if($fromLen -gt $fs.Length){ $fromLen=0 }; [void]$fs.Seek($fromLen,'Begin'); $sr=New-Object System.IO.StreamReader($fs); $txt=$sr.ReadToEnd(); $sr.Dispose() } finally { $fs.Dispose() }
  }catch{ return $null }
  foreach($line in ($txt -split "`n")){
    if($line -match 'ExecuteSteamURL' -and $line.IndexOf($uri,[StringComparison]::OrdinalIgnoreCase) -ge 0){ return $true }
  }
  return $false
}
# ДЕШЕВЛЕ ПОДТВЕРЖДЕНИЯ ЗАПУСКА НЕ БЫВАЕТ: в момент старта игры Steam сам пишет в console_log
# строку «Game process added : AppID <id> "<exe>", ProcID <n>, IP ...». Проверить её - это чтение
# хвоста файла за миллисекунды, которое НЕ может зависнуть на чужом процессе (в отличие от перебора
# процессов с .Path). Замерено 09.10 на appid=4185120: строка датирована 12:03:00, то есть игра
# стартовала через секунду после steam://run, а цикл «увидел» её процесс лишь в 12:10:01.
# $fromLen - размер console_log ДО вызова steam://run, чтобы не подтвердить запуск ПРОШЛОЙ игры.
function Get-LaunchProcId([int]$appid,[long]$fromLen){
  if(-not (Test-Path $consoleLog)){ return 0 }
  $txt=''
  try{
    $fs=[System.IO.File]::Open($consoleLog,'Open','Read','ReadWrite')
    try{ if($fromLen -gt $fs.Length){ $fromLen=0 }; [void]$fs.Seek($fromLen,'Begin'); $sr=New-Object System.IO.StreamReader($fs); $txt=$sr.ReadToEnd(); $sr.Dispose() } finally { $fs.Dispose() }
  }catch{ return 0 }
  foreach($line in ($txt -split "`n")){
    if($line.IndexOf('Game process added',[StringComparison]::OrdinalIgnoreCase) -lt 0){ continue }
    if($line -notmatch ('AppID '+$appid+'\b')){ continue }
    $m=[regex]::Match($line,'ProcID\s+(\d+)')
    if($m.Success){ return [int]$m.Groups[1].Value }
  }
  return 0
}
# Ворота перед любым диалогом Steam. Ensure-SteamWindow сам поднимает Steam.exe, если процесса нет,
# и сам зовёт steam://open/library, если процесс жив, но окна нет. Если после трёх попыток окна нет —
# один раз перезапускаем клиент (последнее средство) и проверяем снова.
function Ensure-SteamUi([string]$where){
  if(Ensure-SteamWindow){ return $true }
  $s=Test-SteamUi
  $ps='НЕТ'; if($s.proc){ $ps='жив' }
  $ws='НЕТ'; if($s.win){ $ws='есть' }
  Log ('  UI STEAM недоступен ('+$where+'): процесс='+$ps+', окно='+$ws+' — без окна Steam не покажет ни один диалог')
  Log '  действие: перезапускаю Steam, чтобы вернуть UI'
  if(Restart-Steam){ return Ensure-SteamWindow }
  return $false
}
# The UNINSTALL dialog is a SEPARATE top-level window (verified: title 'Удаление', class SDL_app,
# same pid as Steam), unlike the install dialog which is an in-window CEF overlay.
function Find-UninstallWindow{ return [NAT]::Find($ui.uninstall_dialog.title) }
# Закрыть висящие окна «Удаление», оставшиеся от прошлых попыток. WM_CLOSE/Esc для этого диалога =
# «Отмена» (проверено test_esc.ps1), то есть ровно то, что нужно: убрать модалку, НЕ подтверждая
# удаление. Иначе на следующий steam://uninstall Steam рисует ЕЩЁ ОДНО окно (14.10 — каскад из трёх
# со сдвигом +10 px), и клик попытки уходит не в тот диалог.
function Close-StaleUninstallDialogs([string]$where){
  $n=0
  for($i=1;$i -le 5;$i++){
    $h=Find-UninstallWindow
    if($h -eq [IntPtr]::Zero){ break }
    [void][NAT]::PostMessage($h,0x0010,[IntPtr]::Zero,[IntPtr]::Zero)   # WM_CLOSE = отмена
    Start-Sleep -Milliseconds 400
    if([NAT]::IsWindow($h)){ [NAT]::TapKey(0x1B); Start-Sleep -Milliseconds 400 }   # Esc
    if([NAT]::IsWindow($h)){ break }
    $n++
  }
  if($n -gt 0){ Log ('  действие: закрыто старых диалогов «Удаление» ('+$where+'): '+$n) }
  return $n
}
# 02.12: Steam пишет в content_log 'AppID X finished uninstall (No Error)' и 'state changed : ... Uninstalled',
# но .acf может ОСТАТЬСЯ пустой оболочкой (StateFlags=38 = Fully Installed + Files Missing + Update
# Required, SizeOnDisk=0, каталог игры пуст). Раньше цикл этого не замечал: ждал модалку «Удаление»
# (её уже нет — удалять нечего), перезапускал Steam, потом висел uninstall_timeout_sec и валил круг
# (02.12, appid 3103760 «Animals»: удаление прошло в 09:44:35, а цикл в 09:45:57 «завис» на 240 с).
function Test-UninstallReported([int]$appid,[long]$fromLen){
  if(-not (Test-Path $contentLog)){ return $false }
  $txt=''
  try{
    $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite')
    try{ $from=[Math]::Max(0,[Math]::Min($fromLen,$fs.Length)); [void]$fs.Seek($from,'Begin'); $rd=New-Object System.IO.StreamReader($fs); $txt=$rd.ReadToEnd(); $rd.Dispose() } finally { $fs.Dispose() }
  } catch { return $false }
  if(-not $txt){ return $false }
  if($txt -match ('AppID '+$appid+' finished uninstall')){ return $true }
  if($txt -match ('AppID '+$appid+' state changed : [^\r\n]*Uninstalled')){ return $true }
  return $false
}
function Test-UninstallShell([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return $true }
  $st=Get-AppManifestState $appid
  if(($st.flags -band 32) -ne 32){ return $false }      # нет бита «Files Missing» — обычная установка
  if(Test-HasExeContent $appid){ return $false }        # .exe на месте — это не оболочка
  return $true
}
function Clear-UninstallShell([int]$appid){
  # Steam модалку «Удаление» для пустой оболочки НЕ рисует, поэтому .acf сам не исчезнет, а строка
  # остаётся первой в фильтре: круг за кругом «ПРОПУЩЕННЫЙ» на той же игре (02.12, круги 1-4).
  # Снимаем манифест-оболочку и пустой каталог — это ровно то, что сделало бы удаление.
  $acfP=AcfPath $appid
  try{ Remove-Item -LiteralPath $acfP -Force -ErrorAction Stop; Log ('  снят манифест-оболочка: '+$acfP) }catch{ Log ('  снять манифест-оболочку не удалось: '+$_.Exception.Message) }
  $dirU=Resolve-GameInstallDirRaw $appid
  if($dirU -and (Test-Path -LiteralPath $dirU)){
    $real=@(Get-ChildItem -LiteralPath $dirU -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\SavesDir\\|steam_autocloud\.vdf$' })
    if($real.Count -eq 0){
      try{ Remove-Item -LiteralPath $dirU -Recurse -Force -ErrorAction Stop; Log ('  пустой каталог игры снесён: '+$dirU) }catch{ Log ('  пустой каталог снести не удалось: '+$_.Exception.Message) }
    } else { Log ('  каталог игры не пустой ('+$real.Count+' файл(ов)) — не трогаю: '+$dirU) }
  }
}
function Do-Uninstall([int]$appid){
  Log ('  удаление игры appid='+$appid)
  if(-not (Test-Path (AcfPath $appid))){ Log '  манифеста уже нет — удалять нечего'; return $true }
  # 02.12: ПУСТАЯ ОБОЛОЧКА. Steam снял контент, но .acf остался с битом Files Missing, а в каталоге
  # лежит только SavesDir\steam_autocloud.vdf (appid 3103760 «Animals»). Модалку «Удаление» Steam уже
  # не рисует — удалять нечего, — а старый код читал это как «UI завис»: перезапускал Steam, ждал
  # uninstall_timeout_sec и валил круг. Контента нет — считаем удалённым.
  if(Test-UninstallShell $appid){
    Log ('  appid='+$appid+' — пустая оболочка (Files Missing, ни одного .exe в каталоге): контент уже снят')
    Clear-UninstallShell $appid
    return $true
  }  # ГЕЙТ ПО ЗАПУЩЕННОЙ ИГРЕ. Steam подтверждает диалог «Удаление» кликом и МОЛЧА не удаляет то, что
  # ещё работает (14.10, appid=4791120: 3 подтверждённых диалога за 5 минут, манифест цел). Дешевле
  # снять процессы и проверить СЕЙЧАС, чем жечь 3 попытки по 30 с + uninstall_timeout_sec.
  if(@(Get-GameProcAll $appid @()).Count -gt 0){
    Log ('  действие: игра ещё ЗАПУЩЕНА (pid '+(Get-GamePidList $appid @())+') — убиваю всё её дерево ДО удаления')
    if(-not (Stop-GameProcs $appid @() ('STEP8: appid='+$appid))){
      throw ('STEP8: appid='+$appid+' всё ещё запущен (pid '+(Get-GamePidList $appid @())+') — удаление не начинаю, Steam отклонит его молча')
    }
    Start-Sleep -Seconds 3
  }
  $off=@($ui.uninstall_dialog.confirm_offset); $offX=[int]$off[0]; $offY=[int]$off[1]
  # ВОРОТА: модалку «Удаление» рисует КЛИЕНТ Steam. Если его UI мёртв (процесс жив, окна нет),
  # steam://uninstall уйдёт «в пустоту»: три попытки по 30 с + 240 с ожидания удаления впустую.
  if(-not (Ensure-SteamUi ('STEP8: удаление appid='+$appid))){
    throw ('STEP8: UI Steam не поднят (окно не вернулось даже после перезапуска клиента) — удаление appid='+$appid+' не начать')
  }
  $restarted=$false; $confirmed=$false
  for($t=1;$t -le 3;$t++){
    if(-not (Test-Path (AcfPath $appid))){ Log '  манифест исчез — игра удалена'; return $true }
    $cpos=0; if(Test-Path $consoleLog){ try{ $cpos=(Get-Item $consoleLog).Length }catch{} }
    $clpos=[int64]0; if(Test-Path $contentLog){ try{ $clpos=[int64](Get-Item $contentLog).Length }catch{} }
    [void](Close-StaleUninstallDialogs ('appid='+$appid+' перед попыткой '+$t))
    Log ('  действие: вызываю удаление steam://uninstall/'+$appid+' (попытка '+$t+')')
    Invoke-SteamUri ("steam://uninstall/"+$appid)
    # wait for the SEPARATE dialog window to appear (it can take a while if Steam is busy)
    Log '  жду: появления отдельного окна диалога «Удаление» (до 30 с)...'
    $dh=[IntPtr]::Zero; $dl=(Get-Date).AddSeconds(30)
    while((Get-Date) -lt $dl){
      $dh=Find-UninstallWindow
      if($dh -ne [IntPtr]::Zero){ break }
      # Steam уже отрапортовал 'finished uninstall' — модалки не будет, ждать 30 с незачем
      if(Test-UninstallReported $appid $clpos){ break }
      # клиент мог сдохнуть ПОСЛЕ нашего URI — досидеть до конца 30 с было бы потерей времени
      if(-not (Test-SteamProcess)){ Log '  процесс Steam ИСЧЕЗ, пока ждали диалог — прекращаю ожидание'; break }
      Start-Sleep -Milliseconds 500
    }
    if($dh -eq [IntPtr]::Zero -and (Test-UninstallReported $appid $clpos)){
      Log ('  УДАЛЕНО: Steam сообщил «finished uninstall» для appid='+$appid+' (модалка не нужна, контент снят)')
      return $true
    }
    if($dh -ne [IntPtr]::Zero){
      Log '  дождался: окно «Удаление» на экране'
      $onTop=Ensure-OnTop $dh 'Удаление'
      $onTopTxt=if($onTop){'да'}else{'НЕТ'}
      $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($dh,[ref]$r)
      # primary: blue affirmative button located by COLOR inside the dialog window itself;
      # fallback: fixed offset from the dialog window's top-left (window position varies, size doesn't)
      $b=Find-AccentButtonInWindow $dh
      if($b){ [NAT]::Click($b.x,$b.y); Log ('  действие: подтверждаю удаление — клик по синей кнопке @'+$b.x+','+$b.y+' (кнопка '+$b.w+'x'+$b.h+', окно @'+$r.left+','+$r.top+', наверху='+$onTopTxt+')') }
      else { [NAT]::Click($r.left+$offX,$r.top+$offY); Log ('  действие: синюю кнопку не нашёл — кликаю по смещению @'+($r.left+$offX)+','+($r.top+$offY)+' (окно @'+$r.left+','+$r.top+', наверху='+$onTopTxt+')') }
      $confirmed=$true
      Log '  жду: исчезновения манифеста игры (до 20 с)...'
      $dl2=(Get-Date).AddSeconds(20)
      while((Get-Date) -lt $dl2){ if(-not (Test-Path (AcfPath $appid))){ break }; if(Test-UninstallReported $appid $clpos){ break }; Start-Sleep -Milliseconds 500 }
      # 02.12: Steam снял контент и написал 'finished uninstall (No Error)', но .acf остался пустой
      # оболочкой (StateFlags=38, SizeOnDisk=0). Это УСПЕХ, а не повод перезапускать Steam и висеть
      # uninstall_timeout_sec: пустой каталог уберёт Remove-OrphanInstallDirs.
      if(Test-UninstallReported $appid $clpos){
        $stU=Get-AppManifestState $appid
        Log ('  УДАЛЕНО: Steam сообщил «finished uninstall» для appid='+$appid+' (манифест-оболочка: StateFlags='+$stU.flags+', SizeOnDisk='+$stU.size+')')
        return $true
      }
      # клик прошёл, а манифест на месте — чаще всего именно «приложение ещё запущено». Разделить
      # «Steam не успел» и «Steam отказывает» надо здесь, иначе следующая попытка снимет тот же ноль
      if(Test-Path (AcfPath $appid)){
        $still=@(Get-GameProcAll $appid @())
        if($still.Count -gt 0){
          Log ('  ВНИМАНИЕ: удаление подтверждено, но игра ВСЁ ЕЩЁ ЗАПУЩЕНА (pid '+(Get-GamePidList $appid @())+') — Steam не удаляет запущенное, снимаю процессы')
          [void](Stop-GameProcs $appid @() ('STEP8: после подтверждённого диалога appid='+$appid))
        } else {
          Log '  манифест пока на месте, процессов игры нет — Steam ещё не доделал снятие файлов (это НЕ «запущенная игра»), ждём дальше'
        }
      }
      continue
    }
    # диалога нет. чем именно плох стим? разделяем «клиент не взял команду» и «взял, но UI не показал»
    $acc=Test-SteamUriAccepted ("steam://uninstall/"+$appid) $cpos
    $why='console_log недоступен — не видно, принял ли клиент URI'
    if($acc -eq $true){ $why='клиент URI ПРИНЯЛ (console_log), но модалку не показал — UI завис/окно потеряно' }
    if($acc -eq $false){ $why='клиент URI НЕ принял — не обслуживает команды (завис или только что перезапустился)' }
    Log ('  окно диалога удаления НЕ появилось: '+$why)
    if(Test-UninstallShell $appid){ Log ('  appid='+$appid+' — пустая оболочка: модалки нет, потому что удалять нечего; снимаю манифест-оболочку'); Clear-UninstallShell $appid; return $true }
    if($restarted){ Log '  перезапуск Steam не помог — диалог по-прежнему не появляется; прекращаю попытки и сообщаю о проблеме'; continue }
    Log '  действие: поднимаю UI заново (перезапуск Steam) и пробую ещё раз'
    $restarted=$true
    if(-not (Ensure-SteamUi ('STEP8: после неудачи appid='+$appid))){
      throw ('STEP8: после перезапуска Steam UI всё равно недоступен — удаление appid='+$appid+' невозможно')
    }
  }
  # если ни разу не подтвердили модалку — ждать полный таймаут удаления бессмысленно, ругаемся сразу
  $tw=20; if($confirmed){ $tw=$UninstallTimeoutSec }
  if(Wait-Uninstall $appid $tw){ Log ('  УДАЛЕНО: appid='+$appid); return $true }
  $note=''
  if(-not $confirmed){ $note=' — диалог «Удаление» ни разу не подтверждался, виноват UI Steam, а не игра' }
  throw ("удаление не завершено: appid="+$appid+$note)
}
function Get-NewLogTail([long]$fromLen){ if(-not(Test-Path $contentLog)){ return '' }; $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite'); try{ if($fromLen -gt $fs.Length){$fromLen=0}; [void]$fs.Seek($fromLen,'Begin'); $sr=New-Object System.IO.StreamReader($fs);$t=$sr.ReadToEnd();$sr.Dispose();return $t } finally { $fs.Dispose() } }
# Качается ли ЭТОТ appid прямо сейчас. Каталоги steamapps\downloading называются по appid, а
# общие депоты закачиваются под appid ВЛАДЕЛЬЦА контента (2856010 -> 228980), поэтому смотрим и на
# связанные приложения. Пустой downloading = Steam не качает НИЧЕГО, ждать установки бессмысленно.
# ВНИМАНИЕ (23.10): одного «каталог существует» МАЛО - после неудачного коммита он висит мёртвым
# грузом, поэтому живым считается только каталог с СВЕЖИМИ записями (ui.install_wait.staging_fresh_sec).
function Get-StagingFreshness([int]$appid){
  $dl=Join-Path $steamApps 'downloading'
  if(-not (Test-Path -LiteralPath $dl)){ return @{ ageSec=-1; dir='' } }
  $cand=@([string]$appid)
  foreach($o in @(Get-ProductAppids $appid)){ $cand+=[string]$o }
  $best=-1; $bestDir=''
  foreach($n in ($cand | Select-Object -Unique)){
    $d=Join-Path $dl $n
    if(-not (Test-Path -LiteralPath $d)){ continue }
    # время изменения самого каталога и его записей ВЕРХНЕГО уровня: при реальной закачке/распаковке
    # они обновляются постоянно, а глубокий обход каталога огромной игры на каждый тик - дорогой
    $new=(Get-Item -LiteralPath $d -Force).LastWriteTime
    foreach($e in @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue)){
      if($e.LastWriteTime -gt $new){ $new=$e.LastWriteTime }
    }
    # 02.12: крупная закачка пишется ГЛУБЖЕ верхнего уровня (файлы внутри ANIMALLICA_Data), поэтому
    # mtime самого каталога и его прямых детей может стоять минутами, хотя Steam качает на 66 Мбит/с.
    # Из-за этого Wait-Install видел «downloading\638850 молчит 420 с» при живой закачке и валил круг.
    # Надёжный и дешёвый признак движения — патч состояния депота: downloading\state_<appid>_<depot>.patch
    # обновляется каждые несколько секунд, пока идёт закачка.
    foreach($pf in @(Get-ChildItem -LiteralPath $dl -Filter ('state_'+$n+'_*.patch') -File -Force -ErrorAction SilentlyContinue)){
      if($pf.LastWriteTime -gt $new){ $new=$pf.LastWriteTime }
    }
    $age=[Math]::Round(((Get-Date)-$new).TotalSeconds)
    if($best -lt 0 -or $age -lt $best){ $best=$age; $bestDir=$d }
  }
  return @{ ageSec=$best; dir=$bestDir }
}
function Test-DownloadActive([int]$appid){
  $f=Get-StagingFreshness $appid
  if($f.ageSec -ge 0 -and $f.ageSec -le $DlFreshSec){ return $true }
  return (Test-SteamBusy $appid)
}
# 02.12: Steam качает крупные депоты ПАЧКАМИ: между стадиями файлы на диске не меняются минутами,
# хотя закачка идёт на 66 Мбит/с (в content_log при этом есть только строка 'Current download rate').
# mtime-признак в такие окна слепнет, и Wait-Install объявлял 'stalled' живой закачке — Animallica
# (24.5 ГБ) получила два ложных провала за утро, а провал круга в старом коде удалял скачанное.
# Второй признак жизни — собственный счётчик скорости Steam плюс последнее состояние НАШЕГО appid:
# 'Verifying Staged'/'Committing' — это уже коммит (его клик по кнопке сорвёт!), 'Downloading' с
# живым rate — идёт закачка. Пауза выглядит как 'App update changed : None' и rate 0 — её НЕ считаем
# занятостью, иначе цикл никогда не снимет паузу.
function Test-SteamBusy([int]$appid){
  if(-not (Test-Path $contentLog)){ return $false }
  $txt=''
  try{
    $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite')
    try{ $from=[Math]::Max(0,$fs.Length-300000); [void]$fs.Seek($from,'Begin'); $rd=New-Object System.IO.StreamReader($fs); $txt=$rd.ReadToEnd(); $rd.Dispose() } finally { $fs.Dispose() }
  } catch { return $false }
  if(-not $txt){ return $false }
  $rate=0.0; $rateTs=[datetime]::MinValue; $state=''; $stateTs=[datetime]::MinValue
  foreach($l in @($txt -split "`n")){
    $t=[regex]::Match($l,'\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\]')
    $ts=[datetime]::MinValue
    if($t.Success){ try{ $ts=[datetime]::ParseExact($t.Groups[1].Value,'yyyy-MM-dd HH:mm:ss',$null) }catch{} }
    $m=[regex]::Match($l,'Current download rate: ([\d.]+) Mbps')
    if($m.Success){ $rate=[double]$m.Groups[1].Value; if($ts -ne [datetime]::MinValue){ $rateTs=$ts } }
    $a=[regex]::Match($l,'AppID '+$appid+' App update changed : ([^\r\n]*)')
    if($a.Success){ $state=$a.Groups[1].Value.Trim(); if($ts -ne [datetime]::MinValue){ $stateTs=$ts } }
  }
  $now=Get-Date
  if($state -match 'Verifying|Committing|Preallocating' -and $stateTs -ne [datetime]::MinValue -and ($now-$stateTs).TotalSeconds -le 900){ return $true }
  if($rate -gt 1 -and $rateTs -ne [datetime]::MinValue -and ($now-$rateTs).TotalSeconds -le 240 -and $state -match 'Downloading|Staging'){ return $true }
  return $false
}
# ---------------- ЧАСТИЧНАЯ ЗАКАЧКА: ХРАНИТЬ, А НЕ УДАЛЯТЬ ----------------
# 02.12 appid 638850 (Animallica, 24.5 GB download / 48 GB staging): каждая неудачная попытка
# заканчивалась Do-Uninstall, то есть удалением уже скачанного, и следующий круг стартовал с 0 байт.
# Функция ниже отвечает на вопрос «эту недокачанную игру оставить?» и ведёт счётчик кругов подряд,
# чтобы фильтр «Незапущенные» не залип на одной игре навсегда.
function Get-PartialStatePath{ Join-Path $PSScriptRoot 'data\partial_install_state.json' }
function Reset-PartialState{
  $p=Get-PartialStatePath
  if(Test-Path -LiteralPath $p){ try{ Remove-Item -LiteralPath $p -Force -ErrorAction Stop }catch{} }
}
function Save-PartialInstall([int]$appid){
  if(-not $KeepPartial){ Log '  cleanup: ui.keep_partial выключен — удаляю игру как раньше'; return $false }
  if($appid -le 0){ Log '  cleanup: appid круга неизвестен — удалять нечего'; return $false }
  $st=Get-AppManifestState $appid
  if(($st.flags -band 4) -eq 4){ Log ('  cleanup: appid='+$appid+' установлена полностью — удаляю штатно'); return $false }
  $fresh=Get-StagingFreshness $appid
  if($fresh.ageSec -lt 0){
    # Каталога закачки нет, но и бита «установлена» нет: возможно, Steam уже скоммитил файлы в common
    # и убрал staging. Удалять в этом состоянии нечего, а манифест ещё пригодится — оставляем.
    Log ('  cleanup: у appid='+$appid+' нет каталога steamapps\downloading, но бита 4 тоже нет — манифест оставляю, удалять нечего')
    return $true
  }
  $p=Get-PartialStatePath; $prev=0; $rounds=0
  if(Test-Path -LiteralPath $p){
    try{ $j=Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json; $prev=[int]$j.appid; $rounds=[int]$j.rounds }catch{ $prev=0; $rounds=0 }
  }
  if($prev -ne $appid){ $rounds=0 }
  $rounds++
  if($rounds -gt $KeepPartialMaxRounds){
    Log ('  cleanup: appid='+$appid+' не докачался за '+$KeepPartialMaxRounds+' круга подряд — держать больше нечего, удаляю и иду дальше')
    Reset-PartialState
    return $false
  }
  try{ ([pscustomobject]@{ appid=$appid; rounds=$rounds; updated=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') } | ConvertTo-Json) | Set-Content -LiteralPath $p -Encoding UTF8 }catch{}
  Log ('  cleanup: частичная закачка appid='+$appid+' СОХРАНЕНА (круг '+$rounds+' из '+$KeepPartialMaxRounds+') — следующий круг продолжит с этого места, а не с нуля')
  return $true
}
# Последнее СЛОВО планировщика Steam об этом appid. Успешная установка ВСЕГДА заканчивается
# 'scheduler finished : removed from schedule (result No Error, state 0xc)'; ЛЮБОЙ другой result
# означает «Steam сам снял приложение с расписания»: пока его не поставят туда снова, на диске не
# появится НИ одного байта. Ищем по хвосту лога, а не по приросту за время нашего ожидания: фатальная
# строка могла появиться ДО его старта (23.10: цикл звал URI в 19:58, а Steam написал
# 'result Corrupt disk' ещё в 19:57:23) - ждать тогда нечего.
# Если ПОСЛЕ этой строки для того же appid есть новая постановка в очередь ('scheduler update' либо
# 'state changed : ...Update Queued/Running'), слово уже устарело - возвращаем $null.
function Get-LastScheduleResult([int]$appid,[int]$maxBytes=400000){
  if(-not (Test-Path $contentLog)){ return $null }
  $txt=''
  try{
    $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite')
    try{
      $from=[Math]::Max(0,$fs.Length-$maxBytes); [void]$fs.Seek($from,'Begin')
      $rd=New-Object System.IO.StreamReader($fs); $txt=$rd.ReadToEnd(); $rd.Dispose()
    } finally { $fs.Dispose() }
  } catch { return $null }
  if(-not $txt){ return $null }
  $rxFin='AppID '+$appid+' scheduler finished : removed from schedule \(result ([^,]+), state (0x[0-9a-fA-F]+)\)'
  $rxAct='AppID '+$appid+' (scheduler update|state changed : [^\r\n]*Update (Queued|Running))'
  $finIdx=-1; $actIdx=-1; $res=''; $state=''; $finLine=''; $i=0
  foreach($l in @($txt -split "`n")){
    if($l -match $rxFin){ $finIdx=$i; $res=$matches[1].Trim(); $state=$matches[2]; $finLine=$l }
    elseif($l -match $rxAct){ $actIdx=$i }
    $i++
  }
  if($finIdx -lt 0){ return $null }
  if($actIdx -gt $finIdx){ return $null }
  $ts=[datetime]::MinValue
  $mt=[regex]::Match([string]$finLine,'\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\]')
  if($mt.Success){ try{ $ts=[datetime]::Parse($mt.Groups[1].Value,[System.Globalization.CultureInfo]::InvariantCulture) }catch{} }
  return [pscustomobject]@{ result=$res; state=$state; ts=$ts; line=([string]$finLine).Trim() }
}
# Результат, который чинит НЕ игра, а машина (повреждённый том, севший диск).
function Test-EnvFailResult([string]$result){
  if(-not $result){ return $false }
  foreach($s in $envFailSig){ if($result -match $s){ return $true } }
  return $false
}
# Одна точка, где «установка мертва» превращается в текст с ПРАВИЛЬНЫМ виновником: 'envfail:' -
# вина диска/ОС (цикл обязан встать, а не пропускать игру), 'failed:' - вина конкретного контента
# (существующий путь: пропуск и запоминание).
function Format-InstallDeadEnd([string]$line,[string]$extra){
  $txt=(($line -replace '^\s*\[[^\]]*\]\s*','').Trim())
  if($extra){ $txt=$txt+' '+$extra }
  if(Test-EnvFailResult $txt){ return ('envfail: '+$txt) }
  return ('failed: '+$txt)
}
function Get-AcfScalar([string]$text,[string]$key){
  $m=[regex]::Match($text,'"'+[regex]::Escape($key)+'"\s+"([^"]*)"')
  if($m.Success){ return $m.Groups[1].Value }
  return ''
}
# Real progress snapshot for Wait-Install. Do NOT treat any "AppID..." log line or mtime-only
# update as progress. A no-update period resets only when actual install state moves.
function Get-InstallProgressSnapshot([int]$appid){
  $st=Get-AppManifestState $appid
  $raw=''
  if(Test-Path -LiteralPath (AcfPath $appid)){ try{ $raw=Read-AcfText $appid }catch{} }
  $fresh=Get-StagingFreshness $appid
  $downloading=$false
  try{ $downloading=Test-DownloadActive $appid }catch{}
  $parts=@(
    ('flags=' + [string]$st.flags),
    ('size=' + [string]$st.size),
    ('bytesToDownload=' + (Get-AcfScalar $raw 'BytesToDownload')),
    ('bytesDownloaded=' + (Get-AcfScalar $raw 'BytesDownloaded')),
    ('bytesToStage=' + (Get-AcfScalar $raw 'BytesToStage')),
    ('bytesStaged=' + (Get-AcfScalar $raw 'BytesStaged')),
    ('stagingSize=' + (Get-AcfScalar $raw 'StagingSize')),
    ('updateResult=' + (Get-AcfScalar $raw 'UpdateResult')),
    ('buildid=' + (Get-AcfScalar $raw 'buildid')),
    ('targetBuildID=' + (Get-AcfScalar $raw 'TargetBuildID')),
    ('installedDepots=' + (Get-AcfScalar $raw 'InstalledDepots')),
    ('stagedDepots=' + (Get-AcfScalar $raw 'StagedDepots')),
    ('freshDir=' + [string]$fresh.dir)
  )
  $signature=($parts -join '|')
  return @{ signature=$signature; active=$downloading; stateFlags=[string]$st.flags; fresh=$fresh; size=[int64]$st.size; bytesDownloaded=(Get-AcfScalar $raw 'BytesDownloaded'); bytesStaged=(Get-AcfScalar $raw 'BytesStaged') }
}
function Get-StagingBytes([int]$appid){
  # 07.12: реальный объём уже закачанного = размер каталога steamapps\downloading\<appid>.
  # Манифест до коммита держит СТАРЫЕ BytesDownloaded/BytesStaged, поэтому на 71-ГБ закачке
  # heartbeat показывал замершие 971/1266 МБ и выглядел как «скачивание встало».
  # Обход рекурсивный, но дешёвый: файлов в staging тысячи, а не миллионы, и это раз в 30 с.
  $dl=Join-Path $steamApps 'downloading'
  if(-not (Test-Path -LiteralPath $dl)){ return [int64]0 }
  $cand=@([string]$appid)
  foreach($o in @(Get-ProductAppids $appid)){ $cand+=[string]$o }
  $sum=[int64]0
  foreach($n in ($cand | Select-Object -Unique)){
    $d=Join-Path $dl $n
    if(-not (Test-Path -LiteralPath $d)){ continue }
    try{
      $s=(Get-ChildItem -LiteralPath $d -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
      if($s){ $sum+=[int64]$s }
    }catch{}
  }
  return $sum
}
function Wait-Install([int]$appid,[int]$timeoutSec){
  $start=(Get-Date)
  $fromLen=if(Test-Path $contentLog){(Get-Item $contentLog).Length}else{0}
  # Движение засчитывается ТОЛЬКО когда оно ПРО НАС: строка content_log об этом appid (или о
  # владельце общего депота), смена StateFlags либо СВЕЖИЕ записи в steamapps\downloading. Прежнее
  # «content_log вообще вырос» сбивалось на любую чужую строку Steam, а мёртвый каталог закачки
  # считался живым - 23.10 круг ждал 1800 с установку appid=2438150, которую Steam сам же снял с
  # планировщика в 19:57:23 (result Corrupt disk).
  $ours=@([string]$appid)
  foreach($o in @(Get-ProductAppids $appid)){ $ours+=[string]$o }
  $oursRx='AppID '+(($ours | Select-Object -Unique) -join '|')+'\b'
  $markLen=$fromLen; $lastAct=(Get-Date); $lastFlags=[string](Get-AppManifestState $appid).flags; $lastProgressSig=$null
  $suspCount=0; $lastResume=(Get-Date).AddSeconds(-$ResumeEverySec); $deadResumes=0; $lastRealAct=(Get-Date)
  # 02.12: HEARTBEAT. Раньше STEP6 молчал от старта до 'Fully Installed': на 1.8 ГБ это 40+ секунд,
  # на 24 ГБ — час, и оператор читал пустой лог как «завис» (ровно этот вопрос и задал). Пишем
  # строку раз в InstallBeatSec: сколько уже ждём, какие байты, и жива ли закачка.
  $beatSec=[int]$InstallBeatSec; if($beatSec -le 0){ $beatSec=30 }
  $nextBeat=(Get-Date).AddSeconds($beatSec); $lastBeatNote=''
  while(((Get-Date)-$start).TotalSeconds -lt $timeoutSec){
    if(Test-Installed $appid){ return 'installed' }
    $sawOurs=$false; $suspSeen=$false
    foreach($line in (@(Get-NewLogTail $markLen) -split "`n")){
      if($line -notmatch $oursRx){ continue }
      # 02.12: ПАУЗА STEAM — НЕ ПРОГРЕСС И НЕ ПРОВАЛ. 'update canceled : ... (Suspended)' и
      # 'state changed : ... Update Paused' пишет планировщик клиента; 'update canceled' есть в
      # fail_signatures, поэтому паузу перехватываем ДО проверки сигнатур, иначе круг умирает
      # мгновенно и удаляет уже скачанные гигабайты.
      if($line -match 'update canceled : [^\r\n]*\(Suspended\)|state changed : [^\r\n]*Update Paused'){ $suspSeen=$true; continue }
      $sawOurs=$true
      # СНЯТО С ПЛАНИРОВЩИКА = Steam закончил сам. Успех ('result No Error') пропускаем: после него
      # файлы либо уже на диске (Test-Installed выше вернул 'installed'), либо их допишет следующий
      # appid из очереди, и ждать именно эту установку незачем.
      $mf=[regex]::Match($line,'scheduler finished : removed from schedule \(result ([^,]+), state (0x[0-9a-fA-F]+)\)')
      if($mf.Success -and $mf.Groups[1].Value.Trim() -notmatch $schedOkResult){ return (Format-InstallDeadEnd $line '') }
      foreach($sig in $failSig){ if($line -match $sig){ return (Format-InstallDeadEnd $line '') } }
    }
    $cur=[int64]0; if(Test-Path $contentLog){ try{ $cur=[int64](Get-Item $contentLog).Length }catch{} }
    # 02.12: возобновление после паузы Steam. Счётчик тишины сдвигаем только когда пауза реально
    # лечится: если после возобновления в staging так и нет свежих записей, паузы идут подряд и
    # клиент качать не даёт — тогда выходим, а не жжём timeout.
    if($suspSeen -and $ResumeOnSuspend){
      $nowS=Get-Date
      if(($nowS-$lastRealAct).TotalSeconds -ge ($DlFreshSec*3)){ $deadResumes++ } else { $deadResumes=0 }
      if($deadResumes -ge $DeadResumesMax){
        return ('stalled: Steam снова и снова ставит закачку на паузу (Suspended), возобновлений '+$suspCount+', свежих записей в staging нет уже '+[Math]::Round(($nowS-$lastRealAct).TotalSeconds)+' с — клиент качать не даёт, ждать нечего')
      }
      # 02.12: пауза снимается ТОЛЬКО повторным кликом по большой кнопке страницы (на паузе она
      # называется «ЗАГРУЗИТЬ»/«ПРОДОЛЖИТЬ»). steam://install/<appid> на приостановленное обновление
      # Steam ИГНОРИРУЕТ — проверено вживую в 08:52:26 (команда принята, в content_log ни строки).
      if($suspCount -lt $MaxResumes -and ($nowS-$lastResume).TotalSeconds -ge $ResumeEverySec -and -not (Test-DownloadActive $appid)){
        $suspCount++; $lastResume=$nowS
        Log ('  STEP6: Steam поставил закачку appid='+$appid+' на паузу (Suspended) — жму кнопку возобновления на странице игры ('+$suspCount+' из '+$MaxResumes+')')
        try{ [void](Start-InstallByClick @() $false $appid) } catch { Log ('  STEP6: возобновление кликом не удалось: '+$_.Exception.Message) }
        $lastAct=Get-Date
        if(Test-Path $contentLog){ try{ $markLen=[int64](Get-Item $contentLog).Length }catch{} }
      }
    }
    $flagsNow=[string](Get-AppManifestState $appid).flags
    $fresh=Get-StagingFreshness $appid
    # РЕАЛЬНЫЙ снимок прогресса установки (StateFlags + размеры байтов + свежесть staging-файлов +
    # факт активной закачки). Сигнатура = снимок состояния: изменился ли хоть байт качанного/стейджированного
    # контента - значит Steam реально двигается, и ждать «тишины» не надо.
    $snap=Get-InstallProgressSnapshot $appid
    $act=($sawOurs -or $flagsNow -ne $lastFlags -or $snap.active -or ($fresh.ageSec -ge 0 -and $fresh.ageSec -le $DlFreshSec) -or ($snap.signature -ne $lastProgressSig))
    if($act){ $markLen=$cur; $lastFlags=$flagsNow; $lastAct=(Get-Date); $lastProgressSig=$snap.signature; $lastRealAct=$lastAct }
    if(-not $act -and ((Get-Date)-$lastAct).TotalSeconds -ge $InstallStallSec){
      $stage=if($fresh.ageSec -lt 0){ 'downloading пуст' }else{ 'downloading\'+(Split-Path $fresh.dir -Leaf)+' молчит '+$fresh.ageSec+' с' }
      $word=''
      $sr=Get-LastScheduleResult $appid
      if($sr){
        if(Test-EnvFailResult $sr.result){ return (Format-InstallDeadEnd $sr.line '') }
        $word=', Steam сам снял appid с планировщика: result '+$sr.result+' (state '+$sr.state+', '+$sr.ts+')'
      }
      return ('stalled: Steam ничего не качает ('+$InstallStallSec+' с тишины: '+$stage+', content_log молчит про этот appid, StateFlags='+$flagsNow+$word+')')
    }
    # 02.12: heartbeat ожидания установки. Пишется ДАЖЕ когда всё хорошо (иначе тишина = «завис»),
    # с реальными цифрами прогресса и с моментом последнего движения — по нему видно, качает Steam
    # или стоит и ждёт нашей тишины.
    $nowB=Get-Date
    if($nowB -ge $nextBeat){
      $elapsed=[Math]::Round(($nowB-$start).TotalSeconds)
      $quiet=[Math]::Round(($nowB-$lastAct).TotalSeconds)
      $mbDl=[Math]::Round(([double]($snap.bytesDownloaded) / 1MB),1)
      $mbStage=[Math]::Round(([double]($snap.bytesStaged) / 1MB),1)
      $dlNote=if($snap.active){ 'идёт загрузка' } else { 'Steam не сообщает о загрузке' }
      # 07.12: манифест НЕ обновляет BytesDownloaded/BytesStaged до самого коммита, поэтому на
      # большой закачке (Apex 71 ГБ) эти цифры замирали на 971/1266 МБ, хотя Steam качал 66 Мбит/с -
      # оператор читал это как «скачивание встало». Реальный объём считаем по staging-каталогу,
      # а целевой - по StageSize из того же манифеста (он пишется при старте загрузки).
      $stgOnDisk=Get-StagingBytes $appid
      $mbStgDisk=[Math]::Round(([double]$stgOnDisk / 1MB),1)
      $stgTarget=[int64]0
      try{ $stgTarget=[int64](Get-AcfScalar (Read-AcfText $appid) 'BytesToStage') }catch{}
      $stgPct=''
      if($stgTarget -gt 0){ $stgPct=' ('+[Math]::Round(100.0*$stgOnDisk/$stgTarget,1)+'% из '+[Math]::Round($stgTarget/1GB,1)+' ГБ)' }
      # 07.12: ВАЖНО — PowerShell 5.1 НЕ поддерживает инлайновый `if` как выражение внутри
      # конкатенации строк ('a'+(if($x){'b'}else{'c'})). Такая строка парсится, но ПАДАЕТ В РАНТАЙМЕ
      # («Имя "if" не распознано как имя командлета»), и это убивало Wait-Install через ~30 с после
      # старта STEP6 — ровно на первом heartbeat. Из-за этого КАЖДАЯ установка считалась проваленной,
      # круг удалял игру, следующий круг начинал качать её заново с нуля (Apex 1172470, 7 декабря).
      $stallNote=''
      if($quiet -ge [Math]::Floor($InstallStallSec/2)){ $stallNote=' — ВНИМАНИЕ: близко к сходу по тишине '+$InstallStallSec+' с' }
      Log ('  STEP6: ждём установку appid='+$appid+' — прошло '+$elapsed+' с (лимит '+$timeoutSec+' с), '+$dlNote+', на диске в staging '+$mbStgDisk+' МБ'+$stgPct+' (манифест: скачано '+$mbDl+' МБ, застейджено '+$mbStage+' МБ - до коммита он не обновляется), StateFlags='+$flagsNow+', движение '+$quiet+' с назад'+$stallNote)
      $nextBeat=$nowB.AddSeconds($beatSec)
    }
    Start-Sleep -Seconds $PollSec
  }
  return 'timeout'
}
# 'stalled' — это НЕ обязательно провал. Если клиент сам уже пишет «Fully Installed» (бит 0x04), а
# качать нечего, то установка СОСТОЯЛАСЬ: ждать больше не за что, идём игру ЗАПУСКАТЬ. Настоящая
# недокачанная установка (бита 4 нет) так и остаётся ошибкой.
# 02.12: замер длительности шага круга. Каждый Mark-Step закрывает предыдущий отрезок и открывает
# следующий, поэтому в конце прогона видно, ГДЕ именно ушли минуты (ожидание установки, ожидание
# процесса игры, удаление) — без ручного подсчёта по двум строкам лога.
function Mark-Step([string]$name){
  if(-not $script:StepMarks){ return }
  $now=Get-Date
  $prev=$script:StepStart
  if($prev){ $script:StepMarks[$name]=[Math]::Round(($now-$prev).TotalSeconds,1) }
  $script:StepStart=$now
}
function Print-StepTimings(){
  if(-not $script:StepMarks -or $script:StepMarks.Count -eq 0){ return }
  $parts=@(); foreach($k in $script:StepMarks.Keys){ $parts+=($k+' '+[string]$script:StepMarks[$k]+' с') }
  $tail=[Math]::Round(((Get-Date)-$script:StepStart).TotalSeconds,1)
  $total=if($script:RoundStart){ [Math]::Round(((Get-Date)-$script:RoundStart).TotalSeconds,1) } else { 0 }
  Log ('  ТАЙМИНГ КРУГА (сек): '+($parts -join ' | ')+' | STEP8 (удаление) '+[string]$tail+' с | ВСЕГО '+[string]$total+' с')
  $top=$script:StepMarks.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
  if($top -and $top.Value -ge 30){
    Log ('  ТАЙМИНГ: дольше всего ждал '+$top.Key+' — '+[string]$top.Value+' с (это нормально для установки; если шаг «завис», см. heartbeat-строки выше)')
  }
}
function Resolve-InstallWait([int]$appid,[string]$res,[string]$tag){
  if($res -eq 'installed'){ return 'installed' }
  # 'envfail:' - Steam САМ снял этот appid с планировщика из-за диска. Ни эскалация (перезапуск
  # клиента), ни запись в skip-list, ни 1800 с ожидания тут не помогут: цикл обязан встать и
  # позвать оператора (23.10: appid=2438150, result 'Corrupt disk', а STEP6 ждал 30 мин x3 попытки)
  if($res -like 'envfail*'){
    $script:EnvStop=$true
    $script:EnvStopNote=($res -replace '^envfail:\s*','')
    throw ('ОШИБКА ДИСКА: '+$res+' appid='+$appid)
  }
  if($res -like 'stalled*'){
    $st=Get-AppManifestState $appid
    if(($st.flags -band 4) -eq 4 -and ($st.flags -band 1) -ne 1){
      Log ('  '+$tag+': установки ЖДАТЬ НЕЧЕГО — Steam ничего не качает, а манифест уже говорит «Fully Installed» (StateFlags='+$st.flags+', SizeOnDisk='+$st.size+') — игра на диске, иду к запуску')
      return 'installed'
    }
  }
  return $res
}
# IMPORTANT: the ACF is UTF-8 WITHOUT a BOM, so it must be read with -Encoding UTF8. With the
# default (ANSI) codepage a non-ASCII installdir (e.g. a Japanese game folder name) comes back as
# mojibake, the resulting $dir does not exist and Get-GameProc never sees the game process - the
# launch of such a game could never be confirmed.
function Resolve-GameInstallDirRaw([int]$appid){ if(-not(Test-Path (AcfPath $appid))){ return '' }; $c=Read-AcfText $appid; if($null -eq $c){ return '' }; $inst=[regex]::Match($c,'"installdir"\s+"([^"]*)"').Groups[1].Value; if(-not $inst){ return '' }; Join-Path (Join-Path $steamApps 'common') $inst }
# Каталог установки игры меняется редко, а читать и парсить манифест приходится на КАЖДЫЙ тик
# ожидания (проверка «жива ли игра»). Читаем его один раз за прогон: старый Get-GameProc дёргал
# Read-AcfText + regex на каждый получсекундный тик, и на фоне запускающейся игры это заметная
# добавка к длительности тика. Кеш сбрасывается в начале каждого прогона (Run-Pass).
$script:InstDirCache=@{}
function Get-GameInstallDir([int]$appid){
  if($script:InstDirCache.ContainsKey($appid)){ return $script:InstDirCache[$appid] }
  $d=Resolve-GameInstallDirRaw $appid
  $script:InstDirCache[$appid]=$d
  return $d
}
function Get-GameProc([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return @() }
  $dir=Get-GameInstallDir $appid
  if(-not $dir){ return @() }
  # пути берутся из снимка процессов (Update-ProcSnap): раньше на этот вызов уходили минуты,
  # потому что .Path у зависшего процесса блокировался до ответа его потока
  [void](Update-ProcSnap $false)
  $res=@()
  foreach($e in $script:ProcSnap.Values){
    if($e.path -and $e.path.StartsWith($dir,[StringComparison]::OrdinalIgnoreCase)){
      $res+=[pscustomobject]@{ Id=$e.id; ProcessName=$e.name; Path=$e.path }
    }
  }
  return $res
}
# ---------- «ЖИВА ЛИ ИГРА»: ВСЕ процессы приложения, а не один pid ----------
# Steam подтверждает запуск ОДНИМ pid — тем, что создал сам (строка «Game process added : AppID
# <id> "<exe>", ProcID <n>» в console_log). У игр-лаунчеров это заглушка: проверено 14.10 на
# appid=4791120 (Road Of Life Demo) — Steam заводит steamapps\common\RoadOfLifeDemo\RoadOfLife.exe
# (pid 336), а настоящий движок поднимается ВНУТРИ неё:
# ...\RoadOfLife\Binaries\Win64\RoadOfLife-Win64-Shipping.exe. Убийство одного 336 оставляет движок
# живым, клиент считает приложение «App Running» и МОЛЧА отклоняет удаление: диалог «Удаление»
# подтверждён трижды за 5 минут, манифест на месте, круг провален. Поэтому ищем ВСЕ процессы игры:
# лежащие в каталоге установки + потомки известных pid (движок мог распаковаться глубже или
# скопировать себя в TEMP). Процессы самого клиента Steam по потомству НЕ убиваем.
function Get-GameProcAll([int]$appid,[int[]]$seedPids=@()){
  [void](Update-ProcSnap $true)                      # решаем, кого убивать — по свежему снимку
  $dir=[string](Get-GameInstallDir $appid)
  $common=Join-Path $steamApps 'common'
  $found=@{}
  if($dir){
    foreach($e in $script:ProcSnap.Values){
      if($e.path -and $e.path.StartsWith($dir,[StringComparison]::OrdinalIgnoreCase)){ $found[[int]$e.id]=[string]$e.name }
    }
  }
  # потомки вглубь до 5 поколений: лаунчер -> движок -> его помощники
  $front=@(foreach($sp in @($seedPids)){ if($sp -gt 0){ [int]$sp } })
  for($gen=0;$gen -lt 5 -and $front.Count -gt 0;$gen++){
    $next=@()
    foreach($e in $script:ProcSnap.Values){
      $id=[int]$e.id
      if($found.ContainsKey($id)){ continue }
      if($id -eq $PID){ continue }
      if($front -notcontains [int]$e.ppid){ continue }
      $pp=[string]$e.path
      # процесс клиента Steam (он вне steamapps\common) — не дитя игры, не трогаем
      if($pp -and $pp.StartsWith($steamRoot,[StringComparison]::OrdinalIgnoreCase) -and
         -not $pp.StartsWith($common,[StringComparison]::OrdinalIgnoreCase)){ continue }
      $found[$id]=[string]$e.name; $next+=$id
    }
    $front=@($next)
  }
  $out=@()
  foreach($k in $found.Keys){ $out+=[pscustomobject]@{ Id=[int]$k; ProcessName=$found[$k] } }
  # НЕ «return ,$out»: на пустом массиве это даёт один фантомный элемент (см. AGENTS.md, пункт 7)
  return $out
}
function Get-GamePidList([int]$appid,[int[]]$seedPids=@()){
  return (@(Get-GameProcAll $appid $seedPids) | ForEach-Object { [string]$_.Id }) -join ','
}
# Убить игру ЦЕЛИКОМ и ДОКАЗАТЬ, что она мертва. $true — процессов игры нет, можно удалять;
# $false — что-то упорно живёт: удалять запущенное Steam не станет, и круг надо валить СРАЗУ, а не
# сжигать три подтверждения диалога и таймаут удаления.
function Stop-GameProcs([int]$appid,[int[]]$seedPids,[string]$where){
  $left=@()
  for($r=1;$r -le $KillRounds;$r++){
    $t=@(Get-GameProcAll $appid $seedPids)
    if($t.Count -eq 0){ if($r -gt 1){ Log ('  '+$where+': процессов игры больше нет (раунд '+$r+')') }; return $true }
    Log ('  '+$where+': живых процессов игры '+$t.Count+' (pid '+(Get-GamePidList $appid $seedPids)+': '+((@($t | ForEach-Object { $_.ProcessName })) -join ',')+') — убиваю всё дерево, раунд '+$r+'/'+$KillRounds)
    foreach($p in $t){
      $pr=$null; try{ $pr=Get-Process -Id $p.Id -ErrorAction SilentlyContinue }catch{}
      if(-not $pr){ continue }
      try{ $pr.Kill(); Log ('  действие: убиваю pid='+$p.Id+' ('+$p.ProcessName+')') }
      catch{ Log ('  pid '+$p.Id+' НЕ убивается: '+$_.Exception.Message) }
    }
    $dl=(Get-Date).AddSeconds($KillVerifySec)
    while((Get-Date) -lt $dl){
      $t=@(Get-GameProcAll $appid $seedPids)
      if($t.Count -eq 0){ Log '  процессов игры больше нет'; return $true }
      Start-Sleep -Milliseconds 500
    }
    $left=$t
  }
  Log ('  '+$where+': ИГРА ВСЁ ЕЩЁ ЗАПУЩЕНА (pid '+(Get-GamePidList $appid $seedPids)+') — Steam удалять запущенное отказывается молча')
  return $false
}
function Wait-Uninstall([int]$appid,[int]$timeoutSec){ $start=(Get-Date); while(((Get-Date)-$start).TotalSeconds -lt $timeoutSec){ if(-not(Test-Path (AcfPath $appid))){ return $true }; Start-Sleep -Seconds $PollSec }; return (-not(Test-Path (AcfPath $appid))) }
# NOTE: there is deliberately NO "clear leftovers" step: an already-installed game must still
# be RUN before it may be deleted (operator-mandated order: install -> run-verified -> delete).
# Last-resort recovery: kill Steam completely, relaunch, wait for window, re-maximize
function Restart-Steam{
  Log '  ПЕРЕЗАПУСК STEAM: убиваю все процессы steam'
  Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(steam|GameOverlayUI)' } | ForEach-Object { try{ Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }catch{} }
  Start-Sleep -Seconds 5
  if(-not (Test-Path $steamExe)){ throw ('не найден Steam.exe: '+$steamExe) }
  Log ('  действие: запускаю '+$steamExe)
  Start-Process $steamExe
  Log '  жду: Steam поднялся и окно появилось (до 120 с)...'
  $dl=(Get-Date).AddSeconds(120)
  while((Get-Date) -lt $dl){
    Start-Sleep -Seconds 5
    if([NAT]::Find(@('Steam')) -ne [IntPtr]::Zero){
      Start-Sleep -Seconds 10                                        # let the client settle/login
      if(Ensure-SteamWindow){ Log '  ПЕРЕЗАПУСК STEAM: окно вернулось и развернуто'; return $true }
    }
  }
  Log '  ПЕРЕЗАПУСК STEAM: окно так и не появилось за 120 с'
  return $false
}

# ---------- LAUNCH REPAIR: steam://run dies with "missing executable" ----------
# Steam собирает путь запуска как <installdir из манифеста> + <executable из appinfo>, и обе
# части могут врать. Два реальных случая, один универсальный механизм:
#   (a) appid 3071220 «10秒ルール Demo»: ИМЯ exe в пути изуродовано (лишний японский суффикс),
#       настоящий exe лежит ТУТ ЖЕ, называется чуть иначе;
#   (b) appid 2238290 «150 Floors Demo»: депо распаковалось на папку ГЛУБЖЕ, Steam ждёт
#       «<installdir>\150 Floors.exe», а игра живёт в «<installdir>\150floors_v2.2.3_demo\».
# Ожидаемый путь всегда берётся ИЗ content_log ('Failed running app <id> (missing executable
# "<path>")'), чтобы не печатать не-ASCII руками. Дальше настоящий exe ищется РЕКУРСИВНО по
# каталогу установки и в каталоге запуска РАЗМЕЩАЕТСЯ ВСЁ ЕГО СОСЕДСТВО: просто скопировать один
# .exe нельзя — движок (Unity) обязан видеть <Имя>_Data и MonoBleedingEdge СВОИМИ СОСЕДЯМИ, поэтому
# файлы кладутся жёсткими ссылками NTFS, каталоги — джанкшенами (ни гигабайтов копий, ни перевгрузки).
# После этого Steam сам запускает СВОЙ путь: игра реально работает и игровое время считается честно.
function Get-AppInstallRoot([int]$appid){
  if(-not (Test-Path (AcfPath $appid))){ return '' }
  $c=Read-AcfText $appid
  if(-not $c){ return '' }
  $inst=[regex]::Match($c,'"installdir"\s+"([^"]*)"').Groups[1].Value
  if(-not $inst){ return '' }
  return (Join-Path (Join-Path $steamApps 'common') $inst)
}
# Рекурсивный сбор .exe под каталогом. Джанкшены НЕ обходим (свои ссылки могли бы зациклить обход),
# каталоги из skip_dir_regex отбрасываем, глубина и потолок файлов ограничены конфигом.
function Collect-ExeList([string]$dir,[int]$depth){
  if($depth -gt $lrDepth -or $script:exeHit.Count -ge $lrMaxFiles){ return }
  foreach($f in @(Get-ChildItem -LiteralPath $dir -File -Filter *.exe -ErrorAction SilentlyContinue)){
    [void]$script:exeHit.Add($f); if($script:exeHit.Count -ge $lrMaxFiles){ return } }
  foreach($d in @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)){
    if($d.Attributes -band [IO.FileAttributes]::ReparsePoint){ continue }
    if($d.Name -match $lrSkipDir){ continue }
    Collect-ExeList $d.FullName ($depth+1)
  }
}
# Лучший кандидат на «главный exe игры» под $root. Баллы: точное имя, как хочет Steam > то же имя без
# расширения > общий префикс (случай изуродованного имени) > соседний каталог <Имя>_Data (верный
# признак игроцкого exe у Unity) > вес файла; вложенность штрафует кандидатов «в глубине».
function Find-GameExeUnder([string]$root,[string]$wantedName){
  if(-not (Test-Path -LiteralPath $root)){ return $null }
  $script:exeHit=New-Object System.Collections.ArrayList
  Collect-ExeList $root 0
  $wn=$wantedName.ToLowerInvariant()
  $cands=@($script:exeHit | Where-Object { $_.Name -notmatch $lrNoise -or $_.Name.ToLowerInvariant() -eq $wn })
  if($cands.Count -eq 0){ return $null }
  $wb=[IO.Path]::GetFileNameWithoutExtension($wantedName).ToLowerInvariant()
  $best=$null; $bestScore=[int]::MinValue
  foreach($f in $cands){
    $s=0; $fn=$f.Name.ToLowerInvariant(); $fb=$f.BaseName.ToLowerInvariant()
    if($fn -eq $wn){ $s+=1000 } elseif($fb -eq $wb){ $s+=600 } elseif($wb.StartsWith($fb) -or $fb.StartsWith($wb)){ $s+=300 }
    if(Test-Path -LiteralPath (Join-Path $f.DirectoryName ($f.BaseName+'_Data'))){ $s+=200 }
    $s+=[Math]::Min(150,[int]($f.Length/1MB))
    $s-=20*([regex]::Matches($f.FullName.Substring($root.Length),'[\\/]')).Count
    if($s -gt $bestScore){ $bestScore=$s; $best=$f }
  }
  return $best
}
# Раскладывает содержимое каталога настоящего exe в каталог запуска Steam: каталоги — джанкшенами,
# файлы — жёсткими ссылками (тот же том, ноль копий); уже существующего не трогаем. Если ссылку
# создать не удалось, файл копируем, а для каталога копирование гигабайтов запрещено — лучше остановиться.
function Materialize-LaunchDir([string]$wanted,[string]$srcDir,[string]$realExe){
  $wdir=[IO.Path]::GetDirectoryName($wanted)
  if(-not (Test-Path -LiteralPath $wdir)){
    try{ New-Item -ItemType Directory -Force -Path $wdir | Out-Null; Log ('  repair: создаю отсутствующий каталог запуска '+$wdir) }
    catch{ Log ('  repair: каталог запуска не создать: '+$_.Exception.Message); return $false }
  }
  $hard=0; $junk=0; $cop=0
  foreach($it in @(Get-ChildItem -LiteralPath $srcDir -Force -ErrorAction SilentlyContinue)){
    $t=Join-Path $wdir $it.Name
    if($it.FullName -ieq $t){ continue }
    if(Test-Path -LiteralPath $t){ continue }
    $ok=$false
    if($it.PSIsContainer){
      try{ New-Item -ItemType Junction -Path $t -Target $it.FullName | Out-Null; $junk++; $ok=$true }
      catch{ Log ('  repair: джанкшен '+$it.Name+' не создан: '+$_.Exception.Message+' (каталог НЕ копирую — это гигабайты)'); return $false }
    } else {
      try{ New-Item -ItemType HardLink -Path $t -Target $it.FullName | Out-Null; $hard++; $ok=$true }catch{}
      if(-not $ok){ try{ Copy-Item -LiteralPath $it.FullName -Destination $t -Force; $cop++; $ok=$true }catch{ Log ('  repair: '+$it.Name+' положить не удалось: '+$_.Exception.Message) } }
    }
    if(-not $ok){ return $false }
  }
  # имя файла может отличаться от того, что ожидает Steam (уродливый путь в манифесте) — добиваем точно в $wanted
  if(-not (Test-Path -LiteralPath $wanted)){
    try{ New-Item -ItemType HardLink -Path $wanted -Target $realExe | Out-Null; $hard++ }
    catch{ try{ Copy-Item -LiteralPath $realExe -Destination $wanted -Force; $cop++ } catch { Log ('  repair: сам exe положить не удалось: '+$_.Exception.Message); return $false } }
  }
  Log ('  repair: в каталоге запуска размещено: жёстких ссылок '+$hard+', джанкшенов '+$junk+', копий '+$cop)
  return (Test-Path -LiteralPath $wanted)
}
# Диалог «При запуске игры произошла ошибка: Не найден исполняемый файл игры — <path>» Steam рисует
# НЕ отдельным окном, а CEF-оверлеем внутри главного окна (синяя кнопка «Закрыть»). Пока он висит,
# любое последующее подтверждение диалога кликало бы не туда, поэтому после починки закрываем его
# тем же поиском синей кнопки, которым пользуется STEP5. Вызывается ТОЛЬКО когда ошибка реально
# была в логе — вслепую по странице игры мы не кликаем.
function Close-LaunchErrorDialog([string]$where){
  Ensure-SteamWindow | Out-Null
  $b=Find-DialogBlueButton
  if(-not $b){ Log ('  repair: ('+$where+') синей кнопки диалога ошибки в зоне поиска не вижу — закрывать нечего'); return $false }
  Log ('  repair: ('+$where+') жму синюю кнопку диалога ошибки @'+$b.x+','+$b.y+' ('+$b.w+'x'+$b.h+')')
  [NAT]::Click($b.x,$b.y)
  Start-Sleep -Milliseconds 1200
  $a=Find-DialogBlueButton
  if($a -and [Math]::Abs($a.x-$b.x) -lt 8 -and [Math]::Abs($a.y-$b.y) -lt 8){
    Log '  repair: диалог ошибки НЕ закрылся — та же кнопка на месте, пробую Esc'
    [NAT]::TapKey(0x1B); Start-Sleep -Milliseconds 800
  } else { Log '  repair: диалог ошибки закрыт' }
  return $true
}
function Find-WantedExeFromLog([int]$appid,[long]$fromLen){
  if(-not (Test-Path $contentLog)){ return '' }
  $txt=Get-NewLogTail $fromLen
  if(-not $txt){ return '' }
  $wanted=''
  foreach($line in ($txt -split "`n")){
    # 'Failed running app 3071220 (missing executable "C:\...exe")' - Steam's own wording
    if($line -match ('Failed running app '+$appid+'\b')){
      $m=[regex]::Match($line,'"([A-Za-z]:[^"]+)"'); if($m.Success){ $wanted=$m.Groups[1].Value }
    }
  }
  return $wanted
}
function Repair-BrokenExePath([int]$appid,[string]$wanted){
  if(-not $wanted){ Log '  repair: в content_log нет свежей строки "Failed running app" — чинить нечего'; return $false }
  Log ('  repair: Steam жалуется на отсутствующий exe: '+$wanted)
  if(Test-Path -LiteralPath $wanted){ Log '  repair: файл уже существует — повторю запуск без починки'; return $true }
  # Путь из лога — UTF-8, это РОВНО тот путь, по которому Steam сделает CreateProcess, поэтому ему
  # верим больше, чем манифесту (нестандартный installdir читается с оговорками, см. Get-GameProc).
  $wdir=[IO.Path]::GetDirectoryName($wanted)
  $common=Join-Path $steamApps 'common'
  if(-not $wdir.StartsWith($common,[StringComparison]::OrdinalIgnoreCase)){ Log ('  repair: путь из лога вне каталога установки — не трогаю: '+$wdir); return $false }
  $wantedName=[IO.Path]::GetFileName($wanted)
  # Где искать настоящий exe: каталог установки из манифеста; если его нет — ближайший существующий
  # предок пути Steam (бывает, что и самого каталога запуска нет на диске).
  $root=Get-AppInstallRoot $appid
  if(-not $root -or -not (Test-Path -LiteralPath $root)){
    $root=$wdir
    while($root -and -not (Test-Path -LiteralPath $root)){ $root=[IO.Path]::GetDirectoryName($root) }
  }
  if(-not $root -or -not $root.StartsWith($common,[StringComparison]::OrdinalIgnoreCase) -or $root -ieq $common){
    Log '  repair: внятного каталога установки нет; искать выше common я не буду'; return $false }
  $real=Find-GameExeUnder $root $wantedName
  if(-not $real){ Log ('  repair: в '+$root+' (рекурсивно) нет ни одного подходящего .exe'); return $false }
  $rdir=[IO.Path]::GetDirectoryName($real.FullName)
  Log ('  repair: настоящий exe: '+$real.FullName+' ('+$real.Length+' байт)')
  if($rdir -ieq $wdir){
    # тот же каталог, только имя файла битое — достаточно копии рядом (случай 3071220)
    try{
      Copy-Item -LiteralPath $real.FullName -Destination $wanted -Force
      Log ('  repair: скопирован '+$real.Name+' -> '+$wantedName+' (Steam запускает свой путь, время игры считается честно)')
      return $true
    }catch{ Log ('  repair: копирование не удалось: '+$_.Exception.Message); return $false }
  }
  # exe лежит ГЛУБЖЕ, чем ожидает Steam (случай 2238290) — материализуем каталог запуска целиком
  if(Materialize-LaunchDir $wanted $rdir $real.FullName){
    Log ('  repair: '+$wantedName+' готов в каталоге запуска (Steam запускает свой путь, время игры считается честно)')
    return $true
  }
  return $false
}

# ---------- calibration / inspect modes ----------
if ($ShowColor) { $sp = $ShowColor -split '[x, ]'; $c = Get-ColorAt ([int]$sp[0]) ([int]$sp[1]); Log ('цвет в {0},{1} = {2}  rgb={3},{4},{5}' -f $sp[0],$sp[1],$c.hex,$c.r,$c.g,$c.b); return }
if ($TestPhase) { Ensure-SteamWindow | Out-Null; Start-Sleep -Milliseconds 800; $r = Test-Phase $TestPhase; Log ('ПРОВЕРКА ФАЗЫ ' + $TestPhase + ' ok=' + $r.ok + ' :: ' + $r.detail); return }
if ($StrayNow) {
  # диагностика гейта по окнам ТЕМ ЖЕ кодом, которым пользуется цикл:
  #   powershell -File SteamOnceUI.ps1 -StrayNow          -> только показать чужие окна
  #   powershell -File SteamOnceUI.ps1 -StrayNow -FixStray -> показать и закрыть
  $f=@(Get-ForeignWindows)
  Log ('чужих окон: '+$f.Count)
  foreach($w in $f){ Log ('  hwnd='+$w.hwnd+' class='+$w.class+' proc='+$w.proc+' (pid='+$w.pid+') rect='+$w.rect+' title='+$w.title) }
  if($f.Count -eq 0){ Log 'экран чист: легальные окна (Steam/IDE/оболочка), можно запускать цикл' }
  if($FixStray){ Close-StrayWindows 'ручной режим -StrayNow -FixStray' | Out-Null }
  return
}
if ($SkipPrereq) {
  # ручная проверка/обработка диалогов «Компоненты Windows» ТЕМ ЖЕ кодом, которым пользуется цикл:
  #   powershell -File SteamOnceUI.ps1 -SkipPrereq
  $r=Skip-ComponentDialogs 'ручной режим -SkipPrereq'
  Log ('=== -SkipPrereq ГОТОВО: диалогов «Компоненты Windows» не осталось = '+$r+' ===')
  return
}
if ($ShotDlg) {
  # ТОЛЬКО показать, какие отдельные окна-диалоги Steam видит цикл и куда бы кликнул (без кликов):
  #   powershell -File SteamOnceUI.ps1 -ShotDlg
  $d=@(Get-SteamDialogWindows)
  Log ('-ShotDlg: отдельных окон-диалогов Steam: '+$d.Count)
  foreach($w in $d){
    # ПОРЯДОК ВАЖЕН: сначала вывести окно на передний план, иначе пиксели в его rect принадлежат
    # тому, что стоит сверху (IDE/терминал), и кнопка «не находится» — ровно как в живой проверке.
    Ensure-OnTop $w.hwnd $w.title | Out-Null
    Start-Sleep -Milliseconds 400
    $b=Find-AccentButtonInRect $w.left $w.top $w.w $w.h $sdgWmin $sdgWmax $sdgMode 14 $w.hwnd
    $bt=if($b){'кнопка по цвету @'+$b.x+','+$b.y+' ('+$b.w+'x'+$b.h+')'}else{'кнопка по цвету НЕ найдена'}
    Log ('  «'+$w.title+'» class='+$w.class+' proc='+$w.proc+' pid='+$w.pid+' size='+$w.w+'x'+$w.h+' rect='+$w.rect+' -> '+$bt)
    try{
      $bmp=Get-RegionBmp $w.left $w.top $w.w $w.h
      $p=Join-Path $shotsDir ((Get-Date -Format 'yyyyMMdd_HHmmss_')+'STEAMDLG.png')
      $bmp.Save($p,[System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
      Log ('  скриншот окна: '+$p)
    }catch{ Log ('  скриншот не вышел: '+$_.Exception.Message) }
  }
  if($d.Count -eq 0){ Log '  таких окон нет (ни одно не подходит под признаки диалога Steam)' }
  return
}
if ($SteamDlg) {
  # ручная проверка ТЕМ ЖЕ кодом, которым пользуется STEP7/гейт:
  #   powershell -File SteamOnceUI.ps1 -SteamDlg
  $r=Dismiss-SteamDialogs 'ручной режим -SteamDlg'
  Log ('=== -SteamDlg ГОТОВО: отдельных диалогов Steam не осталось = '+$r+' ===')
  return
}
if ($GameProcs -gt 0) {
  # ручная проверка «кого цикл считает процессами игры» — ТЕМ ЖЕ кодом, которым стоит гейт STEP8:
  #   powershell -File SteamOnceUI.ps1 -GameProcs 4791120
  # Нужен ровно для тех случаев, когда Steam «подтвердил запуск», а игра на экране всё ещё жива:
  # у игр-лаунчеров pid из console_log — заглушка, движок ищется по дереву потомков.
  $script:InstDirCache=@{}
  $t=@(Get-GameProcAll $GameProcs @())
  Log ('-GameProcs: appid='+$GameProcs+' каталог установки='+[string](Get-GameInstallDir $GameProcs))
  if($t.Count -eq 0){ Log '  процессов ЭТОЙ игры нет — удалять можно' }
  else {
    Log ('  ИГРА ЗАПУЩЕНА, живых процессов '+$t.Count+' (pid '+(Get-GamePidList $GameProcs @())+') — Steam такое не удалит')
    foreach($p in $t){ Log ('    pid='+$p.Id+' name='+$p.ProcessName) }
  }
  return
}
if ($FixLaunch -gt 0) {
  # ручная починка сломанного пути exe ТЕМ ЖЕ кодом, которым пользуется STEP7:
  #   powershell -File SteamOnceUI.ps1 -FixLaunch 3071220
  # Берём путь из СВЕЖЕЙ строки "Failed running app" (если её нет — читаем весь лог),
  # чиним и повторяю steam://run, дальше цикл подхватит сам.
  $appid=$FixLaunch
  $wanted=Find-WantedExeFromLog $appid 0
  if(-not $wanted){ Log ('-FixLaunch: в '+$contentLog+' нет строки "Failed running app '+$appid+'" — запуск не падал по этой причине?'); return }
  if(Repair-BrokenExePath $appid $wanted){
    Close-LaunchErrorDialog '-FixLaunch' | Out-Null
    Log '-FixLaunch: действие: повторяю запуск steam://run'
    Invoke-SteamUri ("steam://run/"+$appid)
    $dl=(Get-Date).AddSeconds($LaunchSettle); $launched=$false
    while((Get-Date) -lt $dl){ if(@(Get-GameProc $appid).Count -gt 0){ $launched=$true; break }; Start-Sleep -Milliseconds 500 }
    if($launched){ Log ('-FixLaunch OK: appid='+$appid+' запущен, процесс игры появился') } else { Log ('-FixLaunch: процесс appid='+$appid+' так и не появился — смотри data\shots и '+$contentLog) }
  } else { Log ('-FixLaunch: починить не удалось — подробности в логе выше') }
  return
}
if ($DiskNow) {
  # ручная ОТЧЕТНОСТЬ по месту ТЕМ ЖЕ кодом, которым пользуется цикл (ничего не удаляет):
  #   powershell -File SteamOnceUI.ps1 -DiskNow
  Report-DiskState 'ручной режим -DiskNow'
  return
}
if ($TrimNow) {
  # ручная чистка кэша ТЕМ ЖЕ кодом, которым пользуется цикл (удаление!):
  #   powershell -File SteamOnceUI.ps1 -TrimNow          -> temp-осколки + librarycache старше age
  #   powershell -File SteamOnceUI.ps1 -TrimNow -Deep    -> librarycache ВЕСЬ, без ограничения по возрасту
  # Живой Steam держит часть файлов, поэтому максимум эффекта даёт disk_trim.ps1 -Do с закрытым
  # клиентом; здесь же - ровно то, что отпускает клиент в эту секунду.
  Report-DiskState 'ручной режим -TrimNow (до)'
  $r=Invoke-CacheTrim ('ручной режим -TrimNow'+$(if($Deep){' -Deep'}else{''})) (-1) -Force:$Deep
  $o=Remove-OrphanInstallDirs 'ручной режим -TrimNow'
  Log ('=== -TrimNow ГОТОВО: освобождено '+[string]$r.mb+' MB (temp '+[string]$r.tmp+', библиотека '+[string]$r.lib+'), каталогов-сирот снесено '+[string]$o.dirs+' на '+[string]$o.mb+' MB; свободно '+[string](Get-FreeGB)+' GB ===')
  return
}
if ($ConfirmNow) {
  Log 'режим ПОДТВЕРДИТЬ: ищу синюю кнопку открытого диалога...'
  Ensure-SteamWindow | Out-Null
  $b=Find-DialogBlueButton
  if($b){ [NAT]::Click($b.x,$b.y); Log ('КНОПКА НАЙДЕНА и нажата @'+$b.x+','+$b.y) }
  else { Log 'синяя кнопка диалога НЕ найдена в зоне поиска (открыт ли вообще диалог?)' }
  return
}
if ($FindInstall) {
  # только показать, что увидит поисковик кнопки «УСТАНОВИТЬ» (никаких кликов):
  #   powershell -File SteamOnceUI.ps1 -FindInstall
  Ensure-SteamWindow | Out-Null
  $b=Find-InstallButton
  if($b){ Log ('кнопка «УСТАНОВИТЬ» найдена по цвету @'+$b.x+','+$b.y+' размером '+$b.w+'x'+$b.h+' (фикс. точка была @'+$inX+','+$inY+')') }
  else { Log ('кнопка «УСТАНОВИТЬ» по цвету НЕ найдена вокруг @'+$inX+','+$inY+' — STEP5 по фиксированной точке теперь НЕ бьёт вовсе (иначе клик уходит в «Страница в магазине»/«ДОСТИЖЕНИЯ»); установка не начнётся, откроется второй способ только при достоверном appid') }
  return
}
if ($Capture) {
  if(-not $uiPhases.PSObject.Properties[$Capture]){ throw "неизвестная фаза '$Capture'" }
  Ensure-SteamWindow | Out-Null; Start-Sleep -Milliseconds 800   # эталон снимаем только когда Steam реально на переднем плане
  $ph=$uiPhases.$Capture
  if($ph.check -eq 'region'){ $rc=@($ph.rect); $bmp=Get-RegionBmp ([int]$rc[0]) ([int]$rc[1]) ([int]$rc[2]) ([int]$rc[3]); $path=Join-Path $refsDir ([string]$ph.ref); $bmp.Save($path,[System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); Log ('эталон захвачен '+$ph.ref+' из rect '+($rc -join ',')+' -> '+$path) }
  elseif($ph.check -eq 'color'){ $c=Get-ColorAt ([int]$ph.x) ([int]$ph.y); Log ('цвет фазы @'+$ph.x+','+$ph.y+' = '+$c.hex+' -> поставь в конфиге "expect": "'+$c.hex+'"') }
  else { Log 'захват: для pixelSearch сохранять нечего (поправь "expect" вручную)' }
  Log 'ЗАХВАТ ГОТОВ. Убедись, что в момент захвата на экране был нужный вид.'
  return
}
if ($Shot) {
  if(-not (Ensure-SteamWindow)){ throw 'нет окна Steam для скриншота -Shot' }
  Start-Sleep -Milliseconds 1500
  $p=Shot 'calib'
  Log ('калибровочный скриншот: '+$p)
  return
}

# ---------------- STEP5: установка = КЛИК по «УСТАНОВИТЬ»; второй способ — команда по достоверному appid ----------------
# Единственный способ установить РОВНО то, что выбрано в библиотеке, - нажать кнопку на открытой
# странице: Steam сам решает, какие приложения и депоты для этого нужны. steam://install/<appid>
# называет Steam ОДИН appid, и Steam ставит именно его, даже если страница относилась к другому
# приложению того же продукта. Проверено 09-10.10: страница «7 Wonders - The Treasures of Seven
# Demo» (16032), цикл же звал steam://install/16030 - Steam скачал ОРИГИНАЛ (147 МБ), его манифест
# навсегда остался StateFlags=68 (4|Shared Only), STEP5 считал игру «не установленной» и круг за
# кругом повторял ту же команду по 1800 с. Поэтому команда разрешена только когда appid известен
# ДОСТОВЕРНО (Start-InstallByUri) и только как ВТОРОЙ способ — когда клик не дал результата.
# Вызов с $allowBlind=$false - когда установка уже
# идёт и на странице кнопки нет: тогда кликать некуда, просто ждём. Возвращает
# @{ started=; new=@(appID); fromLog=@(appID) } - хештабл, чтобы пустой массив не развернулся
# в «фантомный элемент» (см. AGENTS.md, пункт 7). fromLog — appid-ы, которые поставил в очередь
# сам Steam: манифест у них мог уже лежать на диске (недокачка), одних манифестов мало.
# ---------- ПРИЗНАК «Steam ВЗЯЛ УСТАНОВКУ», ИЗМЕРИМЫЙ И НА ДОКАЧКЕ ----------
# Раньше успех мерился ОДНИМ способом: «появился НОВЫЙ appmanifest». При возобновлении недокачанной
# установки манифест УЖЕ лежит на диске, поэтому признак не мог сработать НИКОГДА: 23.10 06:29
# (appid=2438150, StateFlags=1026) круг сжёг 45 с x2, затем 1800 с в STEP6 и был убит супервизором -
# и так по кругу. Честный источник истины - собственный content_log.txt Steam, строки сняты с живого
# лога 22-23.10:
#   [2026-10-22 17:30:28] AppID 2438150 state changed : Update Required,Update Queued,Update Running,Update Started,
#   [2026-10-22 17:30:28] AppID 2438150 update started : download 0/118796528, store 0/0, reuse 0/0, ...
#   [2026-10-23 06:52:09] AppID 1507480 scheduler update : Priority First, not played for 0 seconds, ...
#   [2026-10-23 06:52:15] AppID 1507480 App update changed : Running Update,Reconfiguring,
#   [2026-10-23 07:01:04] AppID 1507480 starting commit from "...\downloading\1507480" to "...\common\A Wake Inn Demo"
# «state changed : Update Required,» БЕЗ Queued/Running НЕ считается: так выглядит недокачанный
# ОСТАТОК на диске, а не принятое сейчас решение что-то ставить.
# content_log ротируется (23.10: 3.1 MB / 24930 строк, начало - 21.10), поэтому хвост читаем строго
# от отметки, а при укорочении файла отдаём ПУСТО (не весь файл): иначе строки прошлых кругов дали бы
# ложное «установка началась».
function Get-LogTailSince([long]$fromLen){
  if(-not (Test-Path $contentLog)){ return '' }
  try{
    $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite')
    try{
      if($fromLen -gt $fs.Length){ return '' }
      [void]$fs.Seek($fromLen,'Begin')
      $sr=New-Object System.IO.StreamReader($fs); $t=$sr.ReadToEnd(); $sr.Dispose(); return $t
    } finally { $fs.Dispose() }
  }catch{ return '' }
}
# appid-ы, которые Steam ПОСТАВИЛ в очередь обновлений/закачки после отметки $fromLen.
# $expect пусто = принимаем любой, но уже установленную игру (бит 0x04) отвергаем: её очередь - это
# автообновление клиента, а не наша установка.
function Get-QueuedAppids([long]$fromLen,[int[]]$expect=@()){
  $ids=@()
  foreach($line in ((Get-LogTailSince $fromLen) -split "`n")){
    if($line -notmatch 'AppID\s+(\d+)'){ continue }
    if($line -notmatch 'Update Queued|Update Running|Update Started|App update changed|update started|scheduler update|starting commit'){ continue }
    $id=[int]([regex]::Match($line,'AppID\s+(\d+)').Groups[1].Value)
    if($id -le 0){ continue }
    if($sharedIds -contains $id){ continue }
    if($expect.Count -gt 0){ if($expect -notcontains $id){ continue } }
    elseif(Test-Installed $id){ continue }
    if($ids -notcontains $id){ $ids+=$id }
  }
  return $ids
}
# Ждём ДОКАЗАТЕЛЬСТВА, что установка идёт: новый манифест ИЛИ очередь в content_log. Попутно
# подтверждаем модальные диалоги Steam, но БОЛЬШЕ НЕ кликаем вслепую: один и тот же найденный блок
# не трогаем чаще ui.install_wait.dialog_max_clicks_same - 23.10 06:29:13 и 06:29:15 цикл бил по
# @748,668 дважды без всякого эффекта, значит это НЕ подтверждающая кнопка.
# Возвращает @{ started=$bool; new=@(appid); fromLog=@(appid) }.
function Wait-InstallStart($before,[long]$logPos,[int[]]$expect,[int]$sec,[string]$tag){
  $new=@(); $fromLog=@(); $started=$false
  $dl=(Get-Date).AddSeconds($sec); $tick=0
  $clicks=@{}; $notedSame=$false; $notedOwn=$false
  while((Get-Date) -lt $dl){
    # при чужом экране пиксельный клик по «диалогу» уходит в произвольный элемент страницы, поэтому
    # здесь СТОИМ и ждём (требование оператора), а после возврата разрешения отсчёт начинаем заново
    if(-not (Test-ScreenCalibrated).ok){
      [void](Wait-ScreenCalibrated ('ожидание установки: '+$tag))
      $dl=(Get-Date).AddSeconds($sec)
    }
    $new=@(Get-ManifestIds | Where-Object { $before -notcontains $_ -and $sharedIds -notcontains $_ })
    $fromLog=@(Get-QueuedAppids $logPos $expect)
    if($new.Count -gt 0){ Log ('  дождался: установка началась, новые манифесты appid='+($new -join ',')); $started=$true; break }
    if($fromLog.Count -gt 0){ Log ('  дождался по логу Steam ('+$tag+'): appid='+($fromLog -join ',')+' поставлен в очередь обновлений'); $started=$true; break }
    $b=Find-DialogBlueButton
    if($b){
      $key=[string]$b.x+','+[string]$b.y
      $n=if($clicks.ContainsKey($key)){ [int]$clicks[$key] }else{ 0 }
      # 03.12: ГЛАВНАЯ ПРОВЕРКА. Круг 2 (21:16:48 и 21:17:38) кликнул @1007,465 97x52 дважды и
      # оба раза в ПУСТОТУ: под этой точкой была синяя гиперссылка в тексте СОБСТВЕННОЙ консоли
      # цикла (см. data\shots\20261203_211821_R2P1_FAIL.png), а не кнопка Steam. Поэтому найденный
      # блок проверяем: (1) принадлежит ли он НАШЕМУ окну консоли - тогда это не кнопка; (2) кто
      # реально владеет точкой - если не Steam, клик уйдёт чужому окну.
      if(Test-RectIsOwnConsole $b.x $b.y $b.w $b.h){
        if(-not $notedOwn){ Log ('  блок @'+$key+' размером '+$b.w+'x'+$b.h+' - это МОЁ окно консоли, а не кнопка диалога: сворачиваю консоль и больше по нему не кликаю'); $notedOwn=$true }
        Ensure-CycleConsoleHidden ('ожидание установки: '+$tag)
      } else {
      $owner=Get-OwnerWindowAt $b.x $b.y
      if($n -ge $DlgMaxSameClicks){
        if(-not $notedSame){
          Log ('  блок @'+$key+' размером '+$b.w+'x'+$b.h+' бит уже '+$n+' раз, а реакции Steam нет — больше по нему НЕ кликаю: это элемент страницы, а не кнопка диалога (под точкой: '+$owner+')')
          $notedSame=$true
        }
      } else {
        $clicks[$key]=$n+1
        $h=[NAT]::Find(@('Steam')); $onTopTxt=if(Ensure-OnTop $h 'Steam'){'да'}else{'НЕТ'}
        [NAT]::Click($b.x,$b.y)
        Log ('  действие: диалог (подтверждение установки / EULA «Принять») — кликаю синюю кнопку @'+$b.x+','+$b.y+' размером '+$b.w+'x'+$b.h+' (наверху='+$onTopTxt+', клик '+($n+1)+' по этому месту, под точкой: '+$owner+')')
      }
      }
    } elseif(($tick % 5) -eq 0){
      Log '  жду: диалога ИЛИ очереди установки в content_log/нового манифеста...'
    }
    $tick++; Start-Sleep -Milliseconds 1000
  }
  return @{ started=$started; new=@($new); fromLog=@($fromLog) }
}
# Какое приложение считать игрой прогона после начала установки: предпочтительный appid (если Steam
# назвал именно его), иначе первый названный логом, иначе первый новый манифест.
function Pick-StartedAppid($r,[int]$prefer){
  $c=@()
  foreach($id in @(@($r.fromLog)+@($r.new))){ if($id -gt 0 -and ($sharedIds -notcontains [int]$id)){ $c+=[int]$id } }
  $c=@($c | Select-Object -Unique)
  if($prefer -gt 0 -and $c -contains $prefer){ return $prefer }
  if($c.Count -gt 0){ return [int]$c[0] }
  return 0
}
function Start-InstallByClick($before,[bool]$allowBlind=$true,[int]$knownAppid=0){
  $started=$false; $new=@(); $fromLog=@()
  $expect=@()
  if($knownAppid -gt 0){ $expect=@(@(@($knownAppid)+@(Get-ProductAppids $knownAppid)) | Select-Object -Unique | ForEach-Object { [int]$_ }) }
  for($t=1;$t -le 2 -and -not $started;$t++){
    # ВОРОТА ПО МЕСТУ: недокачанная на полном диске игра — это 'Disk write failure' из
    # fail_signatures, то есть круг сжигается целиком (плюс битый остаток в common).
    if(-not (Test-DiskRoom ('STEP5: перед кликом УСТАНОВИТЬ, попытка '+$t))){
      throw ('МАЛО МЕСТА: STEP5 не начинает установку appid='+$knownAppid+' — освободи диск (см. строку «МАЛО МЕСТА» выше)')
    }
    # чужое окно (например диалог отказа упавшей игры) садится ровно поверх «УСТАНОВИТЬ» -
    # убираем его ДО клика, иначе клик уходит в чужой window и установка не начинается
    Close-StrayWindows ('STEP5: перед кликом УСТАНОВИТЬ, попытка '+$t) | Out-Null
    Ensure-SteamWindow | Out-Null
    $ib=Find-InstallButton
    if(-not $ib){
      # ГЛАВНАЯ ПРИЧИНА «проваливаемся в саму игру»: раньше при кнопке, не найденной по цвету, цикл
      # бил по ФИКСИРОВАННОЙ точке ui.install_button (388,421). Под ней на странице игры лежит
      # ссылка «Страница в магазине», а при чужом разрешении (22.10 09:09, экран 800x600) в эту точку
      # попадала строка «ДОСТИЖЕНИЯ» - клик уводит со страницы игры, установка не начинается.
      # Теперь без найденной кнопки НЕ кликаем вообще: пусть своё слово скажет второй способ.
      Log ('  STEP5: синей кнопки «УСТАНОВИТЬ» по цвету нет (попытка '+$t+') — по фиксированной точке НЕ бью, это чужой элемент страницы')
      # доказательство в студию: чаще всего кнопку не видит не сканер, а чужое окно ПОВЕРХ страницы
      # (23.10: IDE стоит ровно по центру развёрнутого Steam). Без скрина спор «кнопки нет / кнопка есть"
      # неразрешим
      try{ [void](Shot ('NO_INSTALL_BTN_p'+$t)) }catch{ Log ('  скриншот места не снялся: '+$_.Exception.Message) }
      if(-not $allowBlind){
        Log '  STEP5: кликать некуда — установка либо уже идёт сама, либо открыта НЕ та страница'
        return @{ started=$false; new=@(); fromLog=@() }
      }
      continue
    }
    Log ('STEP5: действие: кликаю «УСТАНОВИТЬ» на странице игры (попытка '+$t+')')
    Log ('  нашёл синюю «УСТАНОВИТЬ» по цвету @'+$ib.x+','+$ib.y+' размером '+$ib.w+'x'+$ib.h)
    # отметка content_log БЕРЁТСЯ ДО КЛИКА: Steam может написать очередь через миллисекунды
    $logPos=if(Test-Path $contentLog){ (Get-Item $contentLog).Length } else { 0 }
    Click-InSteam $ib.x $ib.y
    # Два возможных исхода (проверены вживую): Steam показывает CEF-диалог (надо кликнуть
    # синюю кнопку) ЛИБО установка сразу начинается БЕЗ диалога. Диалогов может быть ДВА подряд:
    # подтверждение установки, а затем EULA («Пользовательское соглашение» -> «Принять»).
    $w=Wait-InstallStart $before $logPos $expect $InstStartSec ('клик «УСТАНОВИТЬ», попытка '+$t)
    $new=$w.new; $fromLog=$w.fromLog; $started=$w.started
  }
  return @{ started=$started; new=@($new); fromLog=@($fromLog) }
}
# ВТОРОЙ способ начать установку — команда Steam. ПРИМЕНИМ ТОЛЬКО когда appid достоверен: (а) на
# диске висит НЕдокачанный манифест этого appid (что это за игра — известно точно, страница команде
# не нужна), либо (б) сам content_log назвал appid, который Steam уже поставил в очередь.
# Вне этих случаев команда запрещена (AGENTS.md, пункт 17): steam://install/<appid> ставит ИМЕННО
# названный appid, а не продукт открытой страницы — на этом цикл когда-то скачал оригинал 16030
# вместо демо 16032 и сжёг 17 кругов по 30 минут.
function Start-InstallByUri([int]$appid,$before,[string]$whyKnown){
  $out=@{ started=$false; new=@(); fromLog=@() }
  if($appid -le 0){ Log '  STEP5: второй способ НЕ применим: appid открытой страницы неизвестен достоверно (команда поставит чужой продукт)'; return $out }
  $expect=@(@(@($appid)+@(Get-ProductAppids $appid)) | Select-Object -Unique | ForEach-Object { [int]$_ })
  for($t=1;$t -le 2 -and -not $out.started;$t++){
    if(-not (Test-DiskRoom ('STEP5: второй способ appid='+$appid+', попытка '+$t))){
      throw ('МАЛО МЕСТА: STEP5 не начинает установку appid='+$appid+' — освободи диск')
    }
    Close-StrayWindows ('STEP5: второй способ, попытка '+$t) | Out-Null
    # диалог «Установить» рисует КЛИЕНТ: при мёртвом UI (процесс жив, окна нет) команда уйдёт
    # «в пустоту», поэтому ворота Ensure-SteamUi обязательны (см. пункт 13 AGENTS.md)
    if(-not (Ensure-SteamUi ('STEP5: второй способ appid='+$appid+', попытка '+$t))){
      Log '  STEP5: второй способ: UI Steam не поднят — команда не покажет диалог, прекращаю попытки'
      break
    }
    $logPos=if(Test-Path $contentLog){ (Get-Item $contentLog).Length } else { 0 }
    $cpos=0; if(Test-Path $consoleLog){ try{ $cpos=(Get-Item $consoleLog).Length }catch{} }
    Log ('STEP5: действие (второй способ): вызываю steam://install/'+$appid+' (попытка '+$t+') — appid известен достоверно: '+$whyKnown)
    Invoke-SteamUri ("steam://install/"+$appid)
    $out=Wait-InstallStart $before $logPos $expect $UriStartSec ('steam://install/'+$appid)
    if($out.started){ break }
    $acc=Test-SteamUriAccepted ("steam://install/"+$appid) $cpos
    $why='console_log недоступен — не видно, принял ли клиент команду'
    if($acc -eq $true){ $why='клиент URI ПРИНЯЛ (console_log), но appid='+$appid+' в очередь НЕ поставил — чаще всего качать нечего (идёт другая установка) либо манифест битый' }
    if($acc -eq $false){ $why='клиент URI НЕ принял — не обслуживает команды (завис или только что перезапустился)' }
    Log ('  STEP5: второй способ без результата (попытка '+$t+'): '+$why)
  }
  return $out
}

# ---------------- one PASS: STEP 1-8, every step verify -> act -> verify ----------------
function Run-Pass{
  # новый прогон = новые манифесты: кеш каталога игры протух; кэш путей процессов и список
  # НЕубиваемых диалогов Steam тоже начинают с чистого листа
  $script:InstDirCache=@{}
  $script:ProcSnapAt=$null; $script:ProcSnapForceAt=$null; $script:ProcSnapReads=0
  $script:SdgFail=@{}; $script:SdgDeadNoted=$false
  $script:PassAppid=0
  # приложения того же продукта (общий депот), появившиеся из-за установки игры: их чистит STEP8
  $script:ExtraAppids=@()
  # 02.12: ЗАМЕР ШАГОВ. Вопрос оператора «почему после установки так долго ждёт» нельзя было
  # проверить глазами: в логе есть только штампы начала шагов, а сколько занял КАЖДЫЙ шаг — надо
  # было считать вручную по двум строкам. Метки ставятся на входе в шаг (Mark-Step) и печатаются
  # одной строкой в конце прогона: STEP6 (ожидание установки) и STEP7 (запуск + тишина) съедают
  # больше всего, но сколько именно и что ждёт внутри — теперь видно сразу.
  $script:StepMarks=[ordered]@{}
  $script:StepStart=Get-Date
  $script:RoundStart=Get-Date
  # STEP 1: environment gate - Steam present, restored, foreground, maximized
  Log 'STEP1: действие: вывожу Steam на передний план и разворачиваю на весь экран'
  if(-not (Ensure-SteamUi 'STEP1')){ throw 'STEP1: окно Steam не найдено / не развернуто даже после перезапуска клиента' }
  Log 'STEP1 OK: Steam активен и развернут (проверено)'
  Mark-Step 'STEP1 (окно Steam)'
  # STEP 2: library view (verify; navigate via URI only if needed - clicking the tab opens a dropdown)
  if(-not (Ensure-LibraryView)){ throw 'STEP2: вид библиотеки не распознан' }
  Log 'STEP2 OK: библиотека открыта (проверено)'
  Mark-Step 'STEP2 (библиотека)'
  # STEP 3: never-launched filter ON (idempotent; re-running the toggle self-corrects an accidental OFF)
  if(-not $SkipFilter){
    $ok=$false
    for($t=1;$t -le 3 -and -not $ok;$t++){
      Ensure-SteamWindow | Out-Null
      # Steam may have slipped back to HOME since STEP2 - re-verify the library BEFORE clicking
      if(-not (Ensure-LibraryView)){ throw 'STEP3: вид БИБЛИОТЕКИ не удаётся открыть/удержать' }
      if((Test-Phase 'never_filter').ok){ $ok=$true; break }
      Log ('STEP3: действие: включаю фильтр «Незапущенные» — клик воронка, галка, воронка (попытка '+$t+')')
      Click-InSteam $funX $funY; Start-Sleep -Milliseconds 2000   # open filter menu (CEF needs render time)
      Click-InSteam $nevX $nevY; Start-Sleep -Milliseconds 1500   # tick Never played
      Click-InSteam $funX $funY; Start-Sleep -Milliseconds 1500   # close menu -> apply
      $ok=Wait-Phase 'never_filter'
      if(-not $ok -and -not (Test-Phase 'library_open').ok){
        Log '  STEP3: фильтр не появился И библиотека закрылась (Steam ушёл на главный экран) - в следующем повторе верну вид'
      }
    }
    if(-not $ok){ throw 'STEP3: фильтр «Незапущенные» не применён' }
  }
  Log 'STEP3 OK: фильтр «Незапущенные» включен (проверено)'
  Mark-Step 'STEP3 (фильтр)'
  # STEP 4: click FIRST game in the filtered list -> its page must load
  $ok=$false
  for($t=1;$t -le 3 -and -not $ok;$t++){
    Ensure-SteamWindow | Out-Null
    # the list only exists in the library view - re-verify it is still open before the click
    if(-not (Ensure-LibraryView)){ throw 'STEP4: вид БИБЛИОТЕКИ не удаётся открыть/удержать' }
    if(-not (Test-Phase 'never_filter').ok){
      Log '  STEP4: фильтр «Незапущенные» слетел (библиотека перезагрузилась?) — включаю заново'
      Click-InSteam $funX $funY; Start-Sleep -Milliseconds 2000
      Click-InSteam $nevX $nevY; Start-Sleep -Milliseconds 1500
      Click-InSteam $funX $funY; Start-Sleep -Milliseconds 1500
      $ok=Wait-Phase 'never_filter'
      if(-not $ok){ continue }
      $ok=$true
    }
    Log ('STEP4: действие: кликаю ПЕРВУЮ игру в отфильтрованном списке (попытка '+$t+')')
    Click-InSteam $fgX $fgY; Start-Sleep -Milliseconds $stepMs
    $ok=Wait-Phase 'game_page'
  }
  if(-not $ok){ throw 'STEP4: страница игры не загрузилась после клика по первой игре' }
  Log 'STEP4 OK: страница игры открыта (проверено)'
  Mark-Step 'STEP4 (страница игры)'
  if($NavOnly){ Log '=== РЕЖИМ НАВИГАЦИИ: шаги 1-4 проверены, останавливаюсь перед установкой ==='; return }
  # STEP 5: install. Если игра УЖЕ на диске (остаток прошлого круга) - это первая игра фильтра
  # (установленная+незапущенная сортируется выше), установку пропускаем, берём сразу на ЗАПУСК.
  $appid=0
  $beforeAll=@(Get-ManifestIds)
  $inst=@($beforeAll | Where-Object { $sharedIds -notcontains $_ })
  if($inst.Count -gt 0){
    # из висящих на диске манифестов прогоном должен управлять НАСТОЯЩИЙ продукт, а не оболочка
    # общего депота: у неё флаги никогда не становятся «чистыми», и круг вечно ждал установку
    # (16030 вместо открытого демо 16032, 09-10.10)
    $sel=Select-TargetAppid $inst
    $appid=$sel.appid
    $st=Get-AppManifestState $appid
    $script:ExtraAppids=Get-ProductAppids $appid
    Log ('STEP5: на диске уже есть манифесты appid=('+($inst -join ',')+'): игрой прогона считаю appid='+$appid+' (StateFlags='+$st.flags+')')
    if($sel.shells.Count -gt 0){ Log ('  appid='+($sel.shells -join ',')+' — оболочки общего депота (Shared Only): их установкой не руководствуюсь и флагов у них не жду') }
    if($script:ExtraAppids.Count -gt 0){ Log ('  приложения того же продукта (общий депот): appid='+($script:ExtraAppids -join ',')+' — их удалит STEP8 вместе с игрой') }
    if(Test-Installed $appid){
      Log ('STEP5: игра appid='+$appid+' уже установлена — пропускаю установку (её всё равно надо ЗАПУСТИТЬ перед удалением)')
      # 13.10 (appid=2856010 «九条命 Demo»): «установлена» бывает и у игры, которую ЗАПУСКАТЬ НЕЧЕМ —
      # каталог установки пуст, своих депотов ноль (весь контент общий с 228980). Прогон по ней не
      # может завершиться НИКОГДА, а она остаётся первой строкой фильтра. Такое запоминаем (прямое
      # требование задачи: «ошибку загрузки пропускать и запоминать»), удаляем и круг считаем
      # отработанным — следующий круг возьмёт следующую строку. Если строка не сдвинется, сработает
      # проверка skip-списка ниже и цикл встанет с внятным текстом, а не будет жечь круги.
      if(-not (Test-HasExeContent $appid)){
        $reason='установлена (StateFlags='+$st.flags+', SizeOnDisk='+$st.size+'), но в каталоге установки нет ни одного .exe — запускать нечего'
        Add-ToSkipList $appid $reason
        Log ('STEP5: appid='+$appid+' — '+$reason+'; удаляю её и считаю круг ПРОПУЩЕННЫМ')
        try{ Do-Uninstall $appid } catch { Log ('  STEP5: удаление appid='+$appid+' не удалось ('+$_.Exception.Message+') — круг не валим') }
        foreach($ex in @($script:ExtraAppids)){
          if(-not (Test-Path (AcfPath $ex))){ continue }
          try{ Do-Uninstall $ex } catch { Log ('  STEP5: доудаление appid='+$ex+' не удалось ('+$_.Exception.Message+')') }
        }
        [void](Remove-OrphanInstallDirs ('STEP5: нечего запускать appid='+$appid))
        Invoke-PostUninstallClean ('STEP5: appid='+$appid+' (пропущенный круг)') (@(@($appid)+@($script:ExtraAppids)) | Select-Object -Unique)
        $script:PassAppid=$appid
        return
      }
    } else {
      # недокачанный остаток (например после аварийного рестарта Steam): установку ВОЗОБНОВЛЯЕМ
      # КЛИКОМ по «УСТАНОВИТЬ» на открытой странице, а не steam://install/<appid> - команда
      # ставит названный appid, а не продукт страницы (именно так цикл скачал оригинал вместо демо).
      Log ('STEP5: игра appid='+$appid+' установлена НЕ полностью (StateFlags='+$st.flags+') — действие: кликаю «УСТАНОВИТЬ» на странице игры, пусть Steam сам решит, что докачивать')
      # 23.10: если Steam УЖЕ снял этот appid с планировщика из-за диска, ни клик, ни URI, ни 1800 с
      # ожидания ничего не дадут - проверяем ДО попыток и встаём, а не жжём круг. 24.10: вердикт
      # устарел, если том СЕЙЧАС здоров (chkdsk уже прошёл) — тогда кликаем и даём Steam шанс.
      $sr0=Get-LastScheduleResult $appid
      if($sr0 -and (Test-EnvFailResult $sr0.result)){
        # Признак берём У ГОТОВОЙ Test-VolumeHealthy (нее в ручное условие здоровья - ровно там я и
        # опечатался: "-$vh.health" это унарный минус на строке "Healthy" = InvalidCastException и
        # провал всего круга). Функция уже умеет и "не измерить = не авария", и тумблер volume_health.
        $script:EnvStopNote=''
        if(Test-VolumeHealthy ('STEP5: вердикт планировщика appid='+$appid+' от '+$sr0.ts)){
          Log ('  STEP5: (result '+$sr0.result+' от '+$sr0.ts+') — том СЕЙЧАС здоров, вердикт УСТАРЕЛ после chkdsk — кликаю «УСТАНОВИТЬ» заново, Steam переставит appid в расписание')
        } else {
          $script:EnvStop=$true
          $script:EnvStopNote=(('том '+[string](Get-SteamDriveLetter)+': '+$script:EnvStopNote+' ; Steam снял appid='+$appid+' со словами: '+$sr0.line.Trim()))
          throw ('ОШИБКА ДИСКА: Steam уже снял appid='+$appid+' с планировщика (result '+$sr0.result+', state '+$sr0.state+' от '+$sr0.ts+') — вина не игра, а том '+[string](Get-SteamDriveLetter)+': '+$sr0.line.Trim())
        }
      }
      $script:PassAppid=$appid
      # 02.12: ЗАКАЧКА УЖЕ ИДЁТ — КНОПКУ НЕ ТРОГАЕМ. Клик по большой синей кнопке страницы во время
      # активной докачки САМ ставит обновление на паузу ('update canceled : Disabled (Suspended)' в
      # content_log, проверено 08:51:59), после чего закачка стоит до конца круга. Именно так appid
      # 638850 (Animallica, 24.5 GB) и не докачался за двое суток: каждый круг начинался с паузы,
      # потом «тишина» 300 с, провал и удаление уже скачанного.
      if(Test-DownloadActive $appid){
        Log ('STEP5: appid='+$appid+' ЗАНЯТ (идёт закачка или проверка staging) — кнопку «УСТАНОВИТЬ» НЕ нажимаю: на живой закачке она ставит паузу, а на коммите срывает его; сразу перехожу к ожиданию')
        $ic=@{ started=$true; new=@(); fromLog=@() }
      } else {
        $ic=Start-InstallByClick $beforeAll $false $appid
      }
      if(-not $ic.started){
        # ВТОРОЙ способ: appid здесь ДОСТОВЕРЕН — его манифест лежит у нас на диске и это ровно тот
        # продукт, чью докачку возобновляем (страница для выбора команды больше не нужна).
        $ic=Start-InstallByUri $appid $beforeAll 'манифест этого appid уже лежит на диске (недокачанный остаток) — это ровно тот продукт, чью докачку возобновляем'
      }
      # 23.10 06:52: круг вёл appid=2438150, а Steam поставил в очередь и докачал 1507480 («A Wake Inn
      # Demo») — игру, чья страница реально открыта. Идти надо ЗА НЕЙ: иначе STEP6 ждал бы бит 0x04
      # от приложения, которое никто не качал, и круг кончался бы ничем (было — бесконечный круг).
      $picked=Pick-StartedAppid $ic $appid
      if($picked -gt 0){ $script:PassAppid=$picked }
      if($picked -gt 0 -and $picked -ne $appid){
        Log ('  STEP5: ПЕРЕКЛЮЧАЮ appid круга: вели '+$appid+', а Steam по факту качает '+$picked+' — решение принимает Steam, страница этому не противоречит')
        $appid=$picked; $st=Get-AppManifestState $appid
        $script:PassAppid=$appid
        $script:ExtraAppids=Get-ProductAppids $appid
        if($script:ExtraAppids.Count -gt 0){ Log ('  приложения того же продукта (общий депот): appid='+($script:ExtraAppids -join ',')+' — их удалит STEP8 вместе с игрой') }
      }
      # 13.10: кнопки «УСТАНОВИТЬ» нет И закачки нет = Steamу качать нечего. Ждать 1800 с нельзя:
      # если клиент сам уже пишет «Fully Installed», игра на диске — идём её запускать.
      if(-not $ic.started -and -not (Test-DownloadActive $appid)){
        $st2=Get-AppManifestState $appid
        if(($st2.flags -band 4) -eq 4 -and ($st2.flags -band 1) -ne 1){
          Log ('STEP6: ждать установки НЕЧЕГО — кнопки «УСТАНОВИТЬ» нет, steamapps\downloading пуст, а манифест уже «Fully Installed» (StateFlags='+$st2.flags+', SizeOnDisk='+$st2.size+') — игра на диске, иду к запуску')
        } else {
          # 24.10: МЁРТВЫЙ ОСТАТОК битой установки. Манифест есть, бита 4 нет, синей «УСТАНОВИТЬ» на
          # странице нет, Steam URI принимает, но в очередь НЕ берёт, закачки нет — сам собой такой
          # appid НИКОГДА не докачается (2438150 «A Void Hope Demo»: 430 МБ staging с mtime 23.10,
          # том уже вылечен chkdsk, но Steam снял его с планировщика). Прежний throw валил круг, а
          # манифест оставался первой строкой фильтра — круг за кругом та же стена. Единственный
          # честный выход: СНЕСТИ манифест и staging (steam://uninstall), чтобы в следующем круге
          # игра вернулась в фильтр ЧИСТОЙ (без манифеста) и встала по рабочей синей кнопке.
          # Круг считаем отработанным (return), skip-list НЕ трогаем — игра не битая, виной был диск.
          Log ('STEP5: appid='+$appid+' — мёртвый остаток (StateFlags='+$st2.flags+', SizeOnDisk='+$st2.size+'): кнопки «УСТАНОВИТЬ» нет, Steam в очередь не берёт, закачки нет. Удаляю манифест, чтобы следующий круг поставил игру заново')
          try{ Do-Uninstall $appid } catch { Log ('  STEP5: удаление мёртвого appid='+$appid+' не удалось ('+$_.Exception.Message+') — круг не валим, но фильтр не сдвинется, пока манифест на диске') }
          foreach($ex in @($script:ExtraAppids)){
            if(-not (Test-Path (AcfPath $ex))){ continue }
            try{ Do-Uninstall $ex } catch { Log ('  STEP5: доудаление appid='+$ex+' не удалось ('+$_.Exception.Message+')') }
          }
          [void](Remove-OrphanInstallDirs ('STEP5: мёртвый остаток appid='+$appid))
          Invoke-PostUninstallClean ('STEP5: appid='+$appid+' (мёртвый остаток)') (@(@($appid)+@($script:ExtraAppids)) | Select-Object -Unique)
          $script:PassAppid=$appid
          return
        }
      } else {
        Log ('STEP6: жду: полной установки appid='+$appid+' (бит StateFlags 4, до '+$InstallTimeoutSec+' с, сход по тишине '+$InstallStallSec+' с)...')
        $script:PassAppid=$appid
        $res=Resolve-InstallWait $appid (Wait-Install $appid $InstallTimeoutSec) 'STEP6'
        if($res -ne 'installed'){ throw ('STEP5: установка не завершилась ('+$res+') appid='+$appid) }
        Log 'STEP6 OK: игра полностью установлена (проверено)'
        Mark-Step 'STEP6 (ожидание установки)'
      }
    }
  } else {
    $script:PassAppid=0
    $r=Start-InstallByClick $beforeAll $true 0
    $idsNew=@($r.new)
    if($idsNew.Count -eq 0){ $idsNew=@($r.fromLog) }
    if(-not $r.started -or $idsNew.Count -eq 0){
      # клик не дал ничего → ВТОРОЙ способ, но ONLY если appid назвал сам Steam в content_log;
      # своего appid у страницы мы не знаем (на диске манифестов нет), поэтому вслепую команду не зовём
      $gid=Pick-StartedAppid $r 0
      if($gid -gt 0){
        $r=Start-InstallByUri $gid $beforeAll ('appid назван самим Steam в content_log сразу после клика: '+$gid)
        $idsNew=@($r.new); if($idsNew.Count -eq 0){ $idsNew=@($r.fromLog) }
      }
    }
    if(-not $r.started -or $idsNew.Count -eq 0){ throw ('STEP5: установка не началась: нет ни нового манифеста, ни очереди установки в content_log за '+$InstStartSec+' с (возможен диалог, чья кнопка не попадает в ui.dialog_scan_rect — смотри data\shots\*FAIL.png)') }
    $sel=Select-TargetAppid $idsNew
    $appid=$sel.appid
    $script:PassAppid=$appid
    $st=Get-AppManifestState $appid
    $shellNote=''
    if($sel.shells.Count -gt 0){ $shellNote='; вместе с ним создан(ы) appid='+($sel.shells -join ',')+' — оболочки общего депота, удалим в STEP8' }
    Log ('STEP5 OK: установка началась, appid='+$appid+' StateFlags='+$st.flags+' (проверено)'+$shellNote)
    Mark-Step 'STEP5 (клик «УСТАНОВИТЬ»)'
    $script:ExtraAppids=Get-ProductAppids $appid
    if($InstallProbe){ Log 'PROBE: определение appid сработало; удаляю игру для очистки'; Do-Uninstall $appid; Log '=== PROBE ГОТОВ ==='; return }
    # STEP 6: ждём полной установки (бит 0x04 Fully Installed; байты могут лежать в чужом манифесте)
    Log ('STEP6: жду: полной установки appid='+$appid+' (бит StateFlags 4, до '+$InstallTimeoutSec+' с, сход по тишине '+$InstallStallSec+' с)...')
    $script:PassAppid=$appid
    $res=Resolve-InstallWait $appid (Wait-Install $appid $InstallTimeoutSec) 'STEP6'
    if($res -ne 'installed'){ throw ('STEP6: установка не завершилась ('+$res+') appid='+$appid) }
    Log 'STEP6 OK: игра полностью установлена (проверено)'
    Mark-Step 'STEP6 (ожидание установки)'
  }
  # 13.10: ВЫБОРА ИГРЫ ИЗ ФИЛЬТРА ЦИКЛ НЕ ИМЕЕТ — STEP4 кликает ПЕРВУЮ строку (фикс. точка
  # ui.first_game). Поэтому, если первой строкой встала игра из списка пропущенных, идти дальше
  # нечем: повторные круги по ней - это часы впустую (именно так 13.10 цикл и сжигал по 30 минут на
  # appid). Встаём честно, с кодом 0 (супервизор НЕ должен поднимать цикл), и говорим, что сделать.
  $skips=Read-SkipList
  if($appid -gt 0 -and $skips.ContainsKey([string]$appid)){
    $script:SkipStop=$true
    throw ('STEP5: первая строка фильтра «Незапущенные» — appid='+$appid+', она УЖЕ в списке пропущенных ('+[string]$skips[[string]$appid]+'). Обойти строку цикл не умеет (клик по ui.first_game), поэтому останавливаюсь: скрой этот appid в Steam (правый клик по игре → Manage → Hide this game) либо разберись с его установкой и запусти цикл снова')
  }
  $script:PassAppid=$appid
  # STEP 7: RUN + VERIFY THE LAUNCH ACTUALLY HAPPENED (process appeared - a later crash is fine,
  # never seeing the game start is NOT) + keep it running RunSeconds + close. Only then STEP8.
  Ensure-SteamWindow | Out-Null
  # ДО ЗАПУСКА игра обязана быть мертва. Иначе «запуск» подтвердится процессом прошлого прогона:
  # 14.10, appid=4791120 прогон 2 — Steam написал WaitingPrevProcess и вообще НЕ стартовал, цикл же
  # «увидел» живой процесс прошлого круга, отсчитал 60 с «игры» и ушёл удалять запущенное.
  $staleNow=@(Get-GameProcAll $appid @())
  if($staleNow.Count -gt 0){
    Log ('STEP7: действие: до запуска снимаю процессы ЭТОЙ игры, оставшиеся с прошлого прогона (pid '+(Get-GamePidList $appid @())+')')
    if(-not (Stop-GameProcs $appid @() ('STEP7: зачистка перед steam://run'))){
      throw ('STEP7: appid='+$appid+' не запускаю: старые процессы игры не умирают (pid '+(Get-GamePidList $appid @())+') — Steam подтвердил бы запуск чужим процессом, а удаление запущенного отклонил бы молча')
    }
    Start-Sleep -Seconds 2
  }
  Log ('STEP7: действие: ЗАПУСКАЮ игру appid='+$appid+' (steam://run)')
  $launchLogPos=if(Test-Path $contentLog){ (Get-Item $contentLog).Length } else { 0 }
  # позиция console_log ДО запуска: по ней Get-LaunchProcId отличит старт ЭТОЙ игры от строк
  # прошлых кругов и подтверждает запуск без единого обращения к списку процессов
  $launchConsolePos=if(Test-Path $consoleLog){ (Get-Item $consoleLog).Length } else { 0 }
  Invoke-SteamUri ("steam://run/"+$appid)
  Log ('STEP7: жду: появления процесса игры — это подтверждение запуска (до '+$LaunchSettle+' с)...')
  $launched=$false; $confirmedPid=0; $dl=(Get-Date).AddSeconds($LaunchSettle); $nextPrereq=(Get-Date); $t0=Get-Date; $nextBeat=$t0.AddSeconds($PlayBeatSec); $prereqStep=3
  while((Get-Date) -lt $dl){
    # ПЕРВОЕ и самое дешёвое - строка Steam в console_log: она появляется в тот же миг, что и
    # реальный старт, и стоит одно чтение файла, а не обход всех процессов системы
    $confirmedPid=Get-LaunchProcId $appid $launchConsolePos
    if($confirmedPid -gt 0){ Log ('  запуск подтверждён логом Steam: console_log ProcID='+$confirmedPid); $launched=$true; break }
    # ЗАПАСНАЯ проверка - снимок процессов (TTL-кэш, не блокируется). Она была единственной и
    # именно она раздувала «до 90 с» до минут: .Path у каждого процесса по очереди.
    $swg=[Diagnostics.Stopwatch]::StartNew(); $gp=@(Get-GameProc $appid); $swg.Stop()
    $cg=[Math]::Round($swg.Elapsed.TotalMilliseconds)
    if($cg -ge $PlaySlowMs){ Log ('  МЕДЛЕННО: проверка процесса игры стоила '+$cg+' мс (снимков процессов с начала прогона: '+$script:ProcSnapReads+', последний '+$script:ProcSnapMs+' мс)') }
    if($gp.Count -gt 0){ $launched=$true; break }
    # Игра может попросить компонент Windows: диалог модальный и процесс игры НЕ появится, пока
    # не нажато «Пропустить установку» - поэтому проверяем прямо здесь, а не только на границе круга.
    # Сюда же относятся собственные окна-диалоги Steam («возьмите контроллер») - они тоже блокируют старт.
    if((Get-Date) -ge $nextPrereq){
      $cb=Handle-LaunchBlockers ('STEP7: запуск appid='+$appid)
      # ДО подтверждения запуска скан нужен часто (диалог реально блокирует старт), но и он не имеет
      # права выжирать окно ожидания: 08.10 один такой скан с НЕубиваемым диалогом раздул ожидание
      # «до 90 с» до минут. Ставший дорогим скан режем вчетверо за проход.
      if($cb -ge $PlayBlockerBanMs){
        $prereqStep=[Math]::Max($PlayBlockerSec,$prereqStep*4)
        Log ('  скан блокировщиков стоил '+$cb+' мс — повторяю его теперь раз в '+$prereqStep+' с, иначе он съедает всё окно ожидания')
      }
      $nextPrereq=(Get-Date).AddSeconds($prereqStep)
    }
    # До подтверждения запуска скан изначально ходит каждые 3 с: здесь диалог реально блокирует
    # появление процесса игры, и терпеть 15 с ради экономии нельзя. Если скан становится дорогим,
    # частота режется (см. $prereqStep выше), а всё дороже $PlaySlowMs печатается строкой
    # МЕДЛЕННО/МЕДЛЕННЫЙ ТИК - молчаливых «ждём» больше быть не должно.
    # heartbeat: ожидание запуска не имеет права быть молчаливым (иначе «90 с» неотличимы от зависшего круга)
    if((Get-Date) -ge $nextBeat){
      Log ('  heartbeat: процесса игры всё ещё нет; прошло '+[Math]::Round(((Get-Date)-$t0).TotalSeconds)+' с, осталось '+[Math]::Round(($dl-(Get-Date)).TotalSeconds)+' с')
      $nextBeat=(Get-Date).AddSeconds($PlayBeatSec)
    }
    Start-Sleep -Milliseconds 300
  }
  if(-not $launched){
    Close-StrayWindows ('STEP7: запуск appid='+$appid+' не подтверждён') | Out-Null
    $dl2=(Get-Date).AddSeconds(20)
    while((Get-Date) -lt $dl2){
      $confirmedPid=Get-LaunchProcId $appid $launchConsolePos
      if($confirmedPid -gt 0){ $launched=$true; break }
      if(@(Get-GameProc $appid).Count -gt 0){ $launched=$true; break }
      Start-Sleep -Milliseconds 500
    }
  }
  # ПОЧИНКА СЛОМАННОГО ПУТИ EXE: Steam мог не найти свой запускаемый файл (в манифесте/депо игры
  # прописан путь, которого нет на диске: битое имя файла либо игра распаковалась на папку глубже).
  # Чиним ТЕМ ЖЕ кодом, что и режим -FixLaunch: ожидаемый путь берём из свежего content_log, настоящий
  # exe ищем рекурсивно по каталогу установки и размещаем его соседнее содержимое в каталоге запуска,
  # затем повторно steam://run — запуск делает Steam, поэтому время игры засчитывается как обычно.
  $repaired=$false
  if(-not $launched){
    $wanted=Find-WantedExeFromLog $appid $launchLogPos
    if($wanted -and (Repair-BrokenExePath $appid $wanted)){
      $repaired=$true
      # модалка «При запуске игры произошла ошибка» висит поверх библиотеки и перехватывает клики —
      # убираем её ДО повторного запуска (вызываем только когда ошибка точно была в логе)
      Close-LaunchErrorDialog ('STEP7: appid='+$appid) | Out-Null
      Log ('STEP7: действие: ПОВТОРНЫЙ ЗАПУСК appid='+$appid+' (после починки пути exe)')
      Invoke-SteamUri ("steam://run/"+$appid)
      $dl3=(Get-Date).AddSeconds($LaunchSettle); $t0=Get-Date; $nextPrereq=$t0; $nextBeat=$t0.AddSeconds($PlayBeatSec)
      while((Get-Date) -lt $dl3){
        $confirmedPid=Get-LaunchProcId $appid $launchConsolePos
        if($confirmedPid -gt 0){ $launched=$true; break }
        if(@(Get-GameProc $appid).Count -gt 0){ $launched=$true; break }
        if((Get-Date) -ge $nextPrereq){ Handle-LaunchBlockers ('STEP7: retry appid='+$appid); $nextPrereq=(Get-Date).AddSeconds($PlayBlockerSec) }
        if((Get-Date) -ge $nextBeat){
          Log ('  heartbeat: после починки пути процесса игры всё ещё нет; прошло '+[Math]::Round(((Get-Date)-$t0).TotalSeconds)+' с, осталось '+[Math]::Round(($dl3-(Get-Date)).TotalSeconds)+' с')
          $nextBeat=(Get-Date).AddSeconds($PlayBeatSec)
        }
        Start-Sleep -Milliseconds 300
      }
    }
  }
  if(-not $launched){
    $tail=if($repaired){' — даже после починки пути exe'}else{''}
    throw ('STEP7: запуск НЕ подтвержден для appid='+$appid+$tail+' — процесс игры так и не появился за '+$LaunchSettle+' с (после этого ещё 20 с после чистки окон); НЕ удаляю')
  }
  Log 'STEP7 OK: запуск подтвержден — процесс игры появился'
  Mark-Step 'STEP7а (запуск: ждём процесс)'
  Log ('STEP7: жду: игра погоняет запущенной '+$RunSeconds+' с...')
  # Запомнить PID подтверждённой игры ДЕШЕВЕ, чем каждый тик пересобирать весь список процессов:
  # запрос `.Path` у занятого/зависшего игрового процесса, как и GetWindowText/DwmGetWindowAttribute
  # по его окнам, блокируется до ответа чужого окна - замерено 08.10: тик ожидания стоил 8-246 с
  # (круг 6: 17:10:22 → 18:39:26 = 82 минуты на 20 тиках «по 3 с»), а убийство игры - 2 минуты на
  # одном @(Get-GameProc). Проверка живости по pid (Get-Process -Id) ничего не ждёт и стоит миллисекунды.
  $playPids=@()
  # pid из console_log точнее и в тысячи раз дешевле, чем пересобирать снимок ради одного имени;
  # дорогие Get-GameProc остаются только как запасной вариант (игра пересоздала себя, лог молчит)
  if($confirmedPid -gt 0 -and (Get-Process -Id $confirmedPid -ErrorAction SilentlyContinue)){ $playPids+=$confirmedPid }
  if($playPids.Count -eq 0){ foreach($p in @(Get-GameProc $appid)){ try{ $playPids+=[int]$p.Id }catch{} } }
  # Считать надо ПО ЧАСАМ (wall-clock), а не суммой пауз. Старый код делал `$waited += $PollSec`, то
  # есть засчитывал только сон: ЛЮБАЯ работа внутри тика (перечисление окон, обход процессов с .Path,
  # скан пикселей, запись в лог) молча удлиняла «60 секунд» без предела. Теперь дедлайн = старт +
  # RunSeconds, а редкий дорогой тик лишь уменьшает ЧИСЛО проверок, но НЕ время ожидания.
  # Вторая причина той же аварии 08.10 16:49 (appid=4748710, 15 минут тишины на 19 тиках): цикл стоял
  # не в коде, а в ВЫВОДЕ - консоль в режиме выделения (QuickEdit) блокирует Write-Host на минуты,
  # и старый Log писал сначала в консоль, поэтому молчал и лог-файл. Снято S40CON+порядком Log'а.
  $playStart=Get-Date; $playEnd=$playStart.AddSeconds($RunSeconds)
  $nextPrereq=$playStart.AddSeconds($PlayBlockerSec); $nextBeat=$playStart.AddSeconds($PlayBeatSec)
  $ticks=0; $costProc=0; $costBlock=0; $slowTicks=0; $worstTickMs=0
  while((Get-Date) -lt $playEnd){
    $ticks++
    $tickStart=Get-Date
    $swp=[Diagnostics.Stopwatch]::StartNew()
    $alivePids=@(foreach($gp in $playPids){ if(Get-Process -Id $gp -ErrorAction SilentlyContinue){ $gp } })
    # игра могла пересоздать себя (лаунчер -> движок): если известные pid погасли, но игра жива,
    # ловим новый процесс ДОРОГОЙ проверкой по каталогу установки, но только в этом случае
    if($alivePids.Count -eq 0 -and $playPids.Count -gt 0){
      $fresh=@(Get-GameProc $appid)
      if($fresh.Count -gt 0){ $playPids=@(foreach($p in $fresh){ try{ [int]$p.Id }catch{} }); $alivePids=$playPids }
    }
    $swp.Stop(); $costProc=[Math]::Round($swp.Elapsed.TotalMilliseconds)
    if($alivePids.Count -eq 0){ Log ('STEP7: игра закрылась сама через '+[Math]::Round(((Get-Date)-$playStart).TotalSeconds)+' с (краш ПОСЛЕ подтвержденного запуска — допустимо)'); break }
    # второй и последующие компоненты могут попроситься уже ПОСЛЕ старта игры - но не каждые 3 с:
    # этот скан дорог, а игра уже запущена и блокировщики старта ей больше не мешают
    if((Get-Date) -ge $nextPrereq){
      $swb=[Diagnostics.Stopwatch]::StartNew()
      Handle-LaunchBlockers ('STEP7: игра appid='+$appid+' запущена')
      $swb.Stop(); $costBlock=[Math]::Round($swb.Elapsed.TotalMilliseconds)
      if($costBlock -ge $PlayBlockerBanMs){
        # скан сам стал причиной простоя: больше его НЕ делаем - запущенной игре блокировщики не мешают,
        # а круг без этого скана доходит до STEP8 за свой таймер, а не за часы
        Log ('  скан блокировщиков стоил '+$costBlock+' мс (порог '+$PlayBlockerBanMs+') - в этом ожидании больше НЕ сканирую: игра уже запущена')
        $nextPrereq=$playEnd
      } else {
        $nextPrereq=(Get-Date).AddSeconds($PlayBlockerSec)
      }
    }
    if((Get-Date) -ge $nextBeat){
      $left=[Math]::Round(($playEnd-(Get-Date)).TotalSeconds)
      Log ('  heartbeat: игра запущена (pid '+(($alivePids | ForEach-Object { [string]$_ }) -join ',')+'), осталось '+$left+' с из '+$RunSeconds+' (тик '+$ticks+', проверка процесса '+$costProc+' мс, скан блокировщиков '+$costBlock+' мс, медленных тиков '+$slowTicks+')')
      $nextBeat=(Get-Date).AddSeconds($PlayBeatSec)
    }
    # спать НЕ больше, чем осталось: иначе последний тик перескочит дедлайн
    $rem=($playEnd-(Get-Date)).TotalSeconds; $sleep=$PlayPollSec; if($rem -lt $sleep){ $sleep=[Math]::Max(0.2,$rem) }
    Start-Sleep -Seconds $sleep
    # тик дороже порога = что-то в нём висло; молча это проходить нельзя (см. 15 минут на appid=4748710)
    $tickMs=[Math]::Round(((Get-Date)-$tickStart).TotalMilliseconds)
    if($tickMs -gt $worstTickMs){ $worstTickMs=$tickMs }
    if($tickMs -ge $PlaySlowMs){ $slowTicks++; Log ('  МЕДЛЕННЫЙ ТИК: '+$tickMs+' мс вместо ~'+([Math]::Round($PlayPollSec*1000))+' (проверка процесса '+$costProc+' мс, скан блокировщиков '+$costBlock+' мс)') }
  }
  Log ('STEP7 OK: игра наиграла '+[Math]::Round(((Get-Date)-$playStart).TotalSeconds)+' с реального времени (просил '+$RunSeconds+' с, тиков '+$ticks+', худший тик '+$worstTickMs+' мс, медленных '+$slowTicks+')')
  Mark-Step 'STEP7б (игра запущена)'
  Log 'STEP7: действие: закрываю игру — убиваю ВСЁ дерево её процессов, а не только pid из лога Steam'
  # Раньше убивали ровно те pid, что подтвердили запуск. Для игр-лаунчеров это заглушка: движок-
  # потомок переживает её смерть, клиент считает приложение запущенным и МОЛЧА отклоняет
  # «Удаление» (14.10, appid=4791120: три подтверждённых диалога, манифест цел, круг провален).
  $gameDead=Stop-GameProcs $appid @($playPids) ('STEP7: закрытие игры appid='+$appid)
  Start-Sleep -Seconds 3   # Steam должен заметить, что приложение больше не Running
  # крах/убийство игры оставляет системный диалог ошибки (csrss, #32770) - он перекроет и кнопку
  # диалога удаления, поэтому вычищаю окна сразу здесь, а не только на границе круга
  Close-StrayWindows ('STEP8: после закрытия игры appid='+$appid) | Out-Null
  # STEP 8: uninstall (ONLY reachable after confirmed launch) + verify removal
  # ГЕЙТ: удалять запущенное бессмысленно — Steam принимает клик «Удалить» и ничего не делает.
  if(-not $gameDead){
    throw ('STEP8: игра appid='+$appid+' всё ещё ЗАПУЩЕНА (pid '+(Get-GamePidList $appid @())+') — удаление не начинаю')
  }
  Log 'STEP8: запуск подтвержден и игра закрыта — можно удалять'
  # список ТОГО, что этот круг снимает с диска (игра + её оболочки общего депота): по нему STEP8
  # потом точечно чистит кэш библиотеки. Берём ДО удаления манифеста - после него связь уже не
  # восстановить (Get-ProductAppids читает именно манифест игры).
  $cleanIds=@(@(@($appid)+@($script:ExtraAppids)) | Select-Object -Unique | Where-Object { [int]$_ -gt 0 })
  Do-Uninstall $appid
  # Steam держит контент демо в манифесте приложения-владельца (16032 -> SharedDepots 16031 -> 16030).
  # Без их удаления на диске остаётся ОРИГИНАЛЬНАЯ игра со всеми скачанными байтами, а следующий круг
  # увидит её первой в списке. Пересчитываю связь прямо сейчас: за установку Steam мог создать ещё
  # один манифест. Не удалось удалить оболочку - не валим круг, сама игра уже удалена.
  $script:ExtraAppids=Get-ProductAppids $appid
  foreach($ex in @($script:ExtraAppids)){
    if(-not (Test-Path (AcfPath $ex))){ continue }
    Log ('STEP8: доудаляю приложение того же продукта appid='+$ex+' (общий депот этой же установки)')
    try{ Do-Uninstall $ex }
    catch { Log ('  STEP8: appid='+$ex+' не удалён ('+$_.Exception.Message+') — игру удалили, круг не валим; проверь disk вручную') }
  }
  # «Удалено» по исчезновению одного .acf — неправда: Steam сносит свои файлы, но каталог установки
  # часто оставляет целым (12.10 в common висело 91 каталог при двух манифестах), а после починки
  # пути запуска (пункт 11) там ещё и джанкшены/жёсткие ссылки, которые его удалитель не ведает.
  # Каталог этого appid манифеста больше не имеет, поэтому для Remove-OrphanInstallDirs он уже сирота.
  # installdir читаем из кэша прогона: после удаления манифеста взять его не откуда.
  $gameDir=''
  if($script:InstDirCache.ContainsKey($appid)){ $gameDir=[string]$script:InstDirCache[$appid] }
  if(-not $gameDir){ $gameDir=[string](Get-AppInstallRoot $appid) }
  [void](Remove-OrphanInstallDirs ('STEP8: после удаления appid='+$appid))
  if($gameDir -and (Test-Path -LiteralPath $gameDir)){ Log ('  STEP8: ВНИМАНИЕ: каталог игры остался на диске (что-то держит): '+$gameDir) }
  elseif($gameDir){ Log ('  STEP8: каталог игры снесён полностью: '+$gameDir) }
  # 13.10, требование оператора: уборка идёт СРАЗУ ПОСЛЕ УДАЛЕНИЯ, а не раз в trim_every_rounds
  # кругов. За круг удаляется один appid плюс его оболочки общего депота — их кэш библиотеки
  # (appcache\librarycache\<appid>) сносится точечно, рядом собираются temp-осколки метаданных.
  Invoke-PostUninstallClean ('STEP8: appid='+(($cleanIds | ForEach-Object { [string]$_ }) -join ',')) $cleanIds
  Log ('=== ПРОГОН ГОТОВ: appid='+$appid+' установлен, запущен, удален ===')
  Print-StepTimings
}

# ---------------- MAIN: rounds loop; inside a round: pass loop with clean-slate escalation ----------------
# Запуск оператором = намерение работать: устаревший стоп-файл (остался от остановки прошлого
# цикла) чистим ОДИН раз на старте, иначе 50 кругов превратились бы в 0. Создать его снова можно
# в любой момент — цикл доделает текущий круг и аккуратно завершится.
if($stopFile -and (Test-Path $stopFile)){ Remove-Item $stopFile -Force -ErrorAction SilentlyContinue; Log ('удалил старый стоп-файл '+$stopFile+' (запуск = работаю до конца)') }
Log ('=== SteamOnceUI: СТАРТ: кругов до '+$maxRounds+' (проверка -> самопочинка -> рестарт Steam при проблемах) ===')
$script:Round=0
$doneRounds=0
# различать «дошёл до лимита кругов» и «прерван стоп-файлом»: и то и другое уходит с кодом 0,
# но оператор обязан видеть в логе супервизора РАЗНЫЕ смыслы.
$script:StopFileHit=$false
# Останов по нехватке места НЕ есть авария: цикл уходит с кодом 0, чтобы супервизор НЕ поднимал
# его снова и снова (перезапуск Steam гигабайты не освобождают, а бюджет перезапусков - 1000).
$script:DiskStop=$false
# 13.10: та же семантика, что у остановки по диску: цикл встал НЕ из-за аварии кода, а потому что
# первая строка фильтра — игра из steam_skip_list.csv, которую циклу не обойти. Код 0, чтобы
# супервизор не поднимал его 1000 раз подряд.
$script:SkipStop=$false
# 23.10: та же семантика штатной остановки, но виновник - ДИСК/ОС, а не игра и не место: повреждённый
# том или 'Corrupt disk' у Steam в логе. Супервизор НЕ должен поднимать цикл: перезапуск клиента
# NTFS не лечит, а круги по битому тому жгут часы и дописывают повреждение.
$script:EnvStop=$false
$script:EnvStopNote=''
Log ('=== диск: свободно '+[string](Get-FreeGB)+' GB на томе '+[string](Get-SteamDriveLetter)+':; '+$(if($dgEnabled){'установка начнётся только если есть '+[string]$dgMinFreeGB+' GB'}else{'ГЕЙТ ПО МЕСТУ ОТКЛЮЧЁН (ui.disk_guard.enabled=false) — цикл не встаёт из-за нехватки места, следи за диском сам'})+'; чистка кэша каждые '+[string]$dgTrimEvery+' круг(ов) при давлении диска (<'+[string]([Math]::Round($dgMinFreeGB*$dgPressureFactor,1))+' GB); '+$(if($dgCleanAfterUninstall){'после КАЖДОГО удаления — точечная чистка кэша appid + temp-мусор'}else{'точечная чистка после удаления выключена'})+' ===')
for($round=1;$round -le $maxRounds;$round++){
  $script:Round=$round
  if($stopFile -and (Test-Path $stopFile)){ $script:StopFileHit=$true; Log ('стоп-файл '+$stopFile+' — остановка после '+$doneRounds+' круг(ов)'); break }
  # нет супервизора - нет и смысла кружиться вслепую: выйти ДО того, как нас догонит второй цикл
  if($AlreadyElevated -and -not (Test-SupervisorAlive)){
    Log ('родитель-супервизор pid='+$ParentPid+' умер - выхожу, чтобы НЕ остаться бесконтрольным кругом (перезапуск цикла за оператором)')
    $global:S40ExitStatus=1
    try{ [IO.File]::WriteAllText($doneFile,'1') }catch{}
    exit 1
  }
  Log ('######## КРУГ '+$round+' из '+$maxRounds+' ########')
  Log ('  СТЕМ-СТАТУС: старт круга appid='+[string]$script:PassAppid+' StateFlags='+[string]$(if($script:PassAppid -gt 0){'см. ниже STEP5'}))
  # appid обнуляем на границе круга: ошибка STEP1/STEP4 до выбора игры не должна чистить appid прошлого круга.
  $script:PassAppid=0
  $script:ExtraAppids=@()
  # ГЕЙТ ПО РАЗРЕШЕНИЮ ЭКРАНА ДО начала круга: ВСЕ точки кликов откалиброваны под ui.screen_size, при
  # чужом экране они уходят в произвольные элементы страницы (22.10 09:09, экран 800x600: клик по
  # «УСТАНОВИТЬ» прилетел в «ДОСТИЖЕНИЯ», круг сгорел вслепую). По требованию оператора ничего сам НЕ
  # чиню и НЕ пересчитываю координаты: алерт «разрешение должно быть другим» и ждём, пока его вернут.
  [void](Wait-ScreenCalibrated ('старт круга '+$round))
  # ГЕЙТ ПО ОКНАМ: круг не начинается, пока на экране осталось что-то кроме Steam/IDE/оболочки.
  # Не закрытое руками/автоматом чужое окно = остановка, чтобы оператор разобрался, а не молчаливый
  # прогон вслепую (так раньше «зависали» круги: клик по кнопке уходил в диалог отказа упавшей игры).
  try{
    if(-not (Close-StrayWindows ('старт круга '+$round))){
      Log ('=== КРУГ '+$round+' ОШИБКА ОБРАБОТАНА: чужие окна не закрылись; чищу и продолжаю следующим кругом (см. '+$foreignCsv+' и data\shots\STRAY_*.png) ===')
      try{ [void](Close-StrayWindows ('повтор чистки круга '+$round)) } catch { Log ('  повтор Close-StrayWindows не удался: '+$_.Exception.Message) }
      if($round -lt $maxRounds){ Start-Sleep -Seconds $roundPause }
      continue
    }
  } catch {
    Log ('=== КРУГ '+$round+' ОШИБКА ОБРАБОТАНА: Close-StrayWindows '+$_.Exception.Message+'; продолжаю следующим кругом ===')
    if($round -lt $maxRounds){ Start-Sleep -Seconds $roundPause }
    continue
  }
  # ГЕЙТ ПО МЕСТУ ДО начала круга: дешёвый (один DriveInfo), и именно он бережёт нам 30+ минут,
  # которые круг сжёг бы на 'Disk write failure' посреди закачки. Не хватает - сначала агрессивная
  # чистка кэша, и только потом остановка.
  if(-not (Test-DiskRoom ('старт круга '+$round))){ $script:DiskStop=$true; break }
  # ГЕЙТ ЗДОРОВЬЯ ТОМА: повреждённый NTFS ломает коммит установки ('File commit failed ... (Corrupt
  # disk)'), и это НЕ дефект игры - перекачкой не лечится. Встаём ДО закачки (см. пункт 21 AGENTS.md).
  if(-not (Test-VolumeHealthy ('старт круга '+$round))){ $script:EnvStop=$true; break }
  $passOk=$false
  for($pass=1;$pass -le $maxPasses -and -not $passOk;$pass++){
    try{
      Log ('===== ПОПЫТКА ПРОГОНА '+$pass+' из '+$maxPasses+' (круг '+$round+') =====')
      if(-not (Ensure-SteamUi ('старт прогона '+$pass+' (круг '+$round+')'))){ throw 'перед стартом нет доступного окна Steam (перезапуск клиента не помог)' }
      Run-Pass
      $passOk=$true
    } catch {
      $msg=$_.Exception.Message
      Write-Host ('КРУГ '+$round+' ПРОГОН '+$pass+' ПРОВАЛЕН: '+$msg)
      Log ('КРУГ '+$round+' ПРОГОН '+$pass+' ПРОВАЛЕН: '+$msg)
      # нехватка места - НЕ повод перезапускать Steam: эскалация ничего не освободит, а три попытки
      # прогона сожгут полчаса. Останавливаемся честно и сразу.
      if($msg -match 'МАЛО МЕСТА'){ $script:DiskStop=$true; break }
      # ошибка диска (Corrupt disk / битый том) - эскалация бессмысленна: тот же результат вкруговую
      if($msg -match 'ОШИБКА ДИСКА'){ $script:EnvStop=$true; break }
      # первая строка фильтра из списка пропущенных: эскалация (3 попытки + рестарты Steam) тут
      # бессмысленна - игра с того же места и с тем же результатом. Выходим сразу.
      if($script:SkipStop){ break }
      try{ $p=Shot ('R'+$round+'P'+$pass+'_FAIL'); Log ('  скриншот места ошибки: '+$p) }catch{}
      if($pass -lt $maxPasses){ Log '  ЭСКАЛАЦИЯ: перезапускаю Steam и пробую прогон заново с STEP1'; try{ Restart-Steam | Out-Null } catch { Log ('  retry Restart-Steam не удался: '+$_.Exception.Message+'; продолжаю retry, процесс не прерываю') } }
    }
  }
  if($script:DiskStop){ break }
  if($script:SkipStop){ break }
  if($script:EnvStop){ break }
  if(-not $passOk){
    # Active requirement: errors inside a round are logged + cleaned up, NOT trap/exit/thrown to scheduled task.
    # Hard environment stops above/inside inner catch still work (stop-file, disk, corrupt volume, SkipStop).
    $roundAppid=[int]$script:PassAppid
    Log ('=== КРУГ '+$round+' ОШИБКА ОБРАБОТАНА: все '+$maxPasses+' попытки прогона не прошли; appid='+$roundAppid+'; очистка и продолжение следующим кругом, ПРОЦЕСС НЕ ПРЕРЫВАЮ ===')
    try{ Restart-Steam | Out-Null } catch { Log ('  cleanup Restart-Steam не удался: '+$_.Exception.Message) }
    try{ [void](Close-StrayWindows ('ошибка круга '+$round+' после чистки')) } catch { Log ('  cleanup Close-StrayWindows не удался: '+$_.Exception.Message) }
    if($roundAppid -gt 0){
      try{ [void](Stop-GameProcs $roundAppid @() ('ошибка круга '+$round)) } catch { Log ('  cleanup Stop-GameProcs appid='+$roundAppid+' не удался: '+$_.Exception.Message) }
      # 02.12: НЕДОКАЧАННУЮ игру держим на диске. Steam продолжит с уже скачанного, а удаление
      # обнуляет многочасовую закачку (Animallica 24.5 GB: так и не докачалась за двое суток).
      $keepPartial=$false
      try{ $keepPartial=Save-PartialInstall $roundAppid } catch { Log ('  cleanup: проверка частичной закачки appid='+$roundAppid+' не удалась: '+$_.Exception.Message) }
      if($keepPartial){
        Log ('  cleanup: appid='+$roundAppid+' НЕ удаляю — закачка недокачана, но данные на диске остаются')
      } else {
      try{ Do-Uninstall $roundAppid } catch { Log ('  cleanup Do-Uninstall appid='+$roundAppid+' не удался: '+$_.Exception.Message+'; продолжаю круг/чистку, процесс не прерываю') }
      foreach($ex in @($script:ExtraAppids)){
        if($ex -eq $roundAppid){ continue }
        try{ if(Test-Path (AcfPath ([int]$ex))){ Do-Uninstall ([int]$ex) } } catch { Log ('  cleanup доудаление appid='+$ex+' не удался: '+$_.Exception.Message) }
      }
      try{ [void](Remove-OrphanInstallDirs ('ошибка круга '+$round+' appid='+$roundAppid)) } catch { Log ('  cleanup Remove-OrphanInstallDirs appid='+$roundAppid+' не удался: '+$_.Exception.Message) }
      try{ Invoke-PostUninstallClean ('ошибка круга '+$round+' appid='+$roundAppid) (@(@($roundAppid)+@($script:ExtraAppids)) | Select-Object -Unique) } catch { Log ('  cleanup Invoke-PostUninstallClean appid='+$roundAppid+' не удался: '+$_.Exception.Message) }
      }
    }
    if($round -lt $maxRounds){ Log ('  жду: '+$roundPause+' с перед следующим кругом после обработанной ошибки...'); Start-Sleep -Seconds $roundPause }
    continue
  }
  $doneRounds++
  # Круг прошёл целиком: недокачанных остатков по нему больше нет — счётчик «держу частичную закачку» сбрасываем.
  Reset-PartialState
  Log ('=== КРУГ '+$round+' ГОТОВ: обработано игр '+$doneRounds+' (последний appid='+$script:PassAppid+') ===')
  # ПЕРИОДИЧЕСКАЯ ЧИСТКА КЭША. Дешёвую часть (temp-осколки appinfo.vdf/~RF) делаем всегда. Дорогую
  # (обход 54 131 каталогов librarycache) - только когда диск реально дышит на ладан: свободно меньше
  # min_free_gb*pressure_factor, иначе каждый trim стоил бы минуту простоя ради гигабайтов, которые
  # Steam тут же скачает обратно.
  if($dgTrimEvery -gt 0 -and ($doneRounds % $dgTrimEvery) -eq 0){
    $freeN=Get-FreeGB
    $press=($dgMinFreeGB*$dgPressureFactor)
    if($freeN -lt $press){
      Log ('  диск: свободно '+[string]$freeN+' GB, порога давления '+[string]([Math]::Round($press,1))+' GB нет — чищу кэш библиотеки (старше '+[string]$dgLibCacheAgeDays+' дн.)')
      [void](Invoke-CacheTrim ('круг '+$round))
    } else {
      [void](Invoke-CacheTrim ('круг '+$round+' — только temp-осколки') (-1) -NoLibCache)
    }
  }
  if($round -lt $maxRounds){ Log ('  жду: '+$roundPause+' с перед следующим кругом...'); Start-Sleep -Seconds $roundPause }
}
if($script:DiskStop){
  $global:S40DoneReason='DISK_STOP'
  Log ('=== SteamOnceUI: СТОП ПО ДИСКУ: выполнено кругов '+$doneRounds+' из '+$maxRounds+'. Свободно '+[string](Get-FreeGB)+' GB, нужно '+[string]$dgMinFreeGB+' GB. ===')
  Log ('  что делать оператору: killcycle.ps1 -> закрыть Steam -> disk_trim.ps1 -Do (снесёт appcache\librarycache и temp-мусор) -> запустить Steam и цикл снова')
  Log ('  супервизор НЕ перезапускает цикл намеренно: нехватка места - не авария кода, перезапуск её не лечит')
  # код 0 = «штатная остановка» (тот же смысл, что у стоп-файла): иначе родитель поднимал бы цикл
  # по сто раз на пустом диске.
  try{ [IO.File]::WriteAllText($doneFile,'0') }catch{}
  exit 0
}
if($script:EnvStop){
  $global:S40DoneReason='DISK_HEALTH_STOP'
  Log ('=== SteamOnceUI: СТОП ИЗ-ЗА ЗДОРОВЬЯ ТОМА: выполнено кругов '+$doneRounds+' из '+$maxRounds+'. '+$script:EnvStopNote+' ===')
  Log ('  что делать оператору: killcycle.ps1, затем чек диска: chkdsk '+[string](Get-SteamDriveLetter)+': /scan (онлайн-проверка без снятия с тома), при находках - chkdsk '+[string](Get-SteamDriveLetter)+': /f с перезагрузкой (системный том иначе не размонтировать), после починки запустить цикл снова')
  Log ('  игру в skip-list НЕ вносим: контент здоров, сломан том; steamapps\downloading и appmanifest_*.acf НЕ трогаем - Steam сам доведёт докачку после починки NTFS')
  $ev=Get-NtfsDamageEvidence $dgNtfsHours
  if($ev){ Log $ev }
  Log ('  супервизор НЕ перезапускает цикл намеренно: перезапуск клиента повреждение файловой системы не лечит, а круги по битому тому только жгут часы')
  # код 0 = «штатная остановка» (тот же смысл, что у стоп-файла и нехватки места)
  try{ [IO.File]::WriteAllText($doneFile,'0 '+$global:S40DoneReason) }catch{}
  exit 0
}
if($script:SkipStop){
  $global:S40DoneReason='SKIP_STOP'
  Log ('=== SteamOnceUI: СТОП ПО СПИСКУ ПРОПУЩЕННЫХ: выполнено кругов '+$doneRounds+' из '+$maxRounds+'. Первая строка фильтра «Незапущенные» — appid='+$script:PassAppid+', игра уже записана в '+$skipCsvPath+' ===')
  Log ('  что делать оператору: в Steam правый клик по этой игре → Manage → «Hide this game» (скрытые не попадают в фильтр), затем запустить цикл снова; либо удали строку из steam_skip_list.csv, если хочешь ещё один пробный круг')
  Log ('  супервизор НЕ перезапускает цикл намеренно: без выбора строки ниже это бесконечный повтор одного и того же круга')
  # код 0 = «штатная остановка» (тот же смысл, что у стоп-файла и нехватки диска)
  try{ [IO.File]::WriteAllText($doneFile,'0') }catch{}
  exit 0
}
if($script:StopFileHit){
  $global:S40DoneReason='STOP_FILE'
  Log ('=== SteamOnceUI: ОСТАНОВКА ПО СТОП-ФАЙЛУ: выполнено кругов '+$doneRounds+' из '+$maxRounds+' — круги НЕ закончились, цикл доделал текущий и аккуратно вышел ===')
} else {
  $global:S40DoneReason='ALL_ROUNDS'
  Log ('=== SteamOnceUI: ВСЕ КРУГИ ЗАВЕРШЕНЫ УСПЕШНО: выполнено '+$doneRounds+' из '+$maxRounds+' круг(ов). Это НЕ авария — цикл сам дошёл до лимита кругов. Чтобы гонять дальше, запусти его заново ===')
}
# Явный отчёт для супервизора (помимо PowerShell.Exiting): код 0 + ПРИЧИНА штатного выхода,
# чтобы в основном логе было недвусмысленно «все круги завершены», а не «код 0 — непонятно что».
try{ [IO.File]::WriteAllText($doneFile, '0 '+$global:S40DoneReason) }catch{}

