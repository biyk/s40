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
    * Screenshots ONLY on failure (pass-abort shot) - that is what we debug.
    * INSTALL dialog: CEF overlay inside the main Steam window - no separate HWND, Enter is
      ignored, position varies -> blue affirmative button located by COLOR SEARCH in
      ui.dialog_scan_rect (window-relative) each time, then clicked with a pure mouse event.
    * UNINSTALL dialog: a SEPARATE top-level window (title 'Удаление', class SDL_app) -> wait
      for that window, focus it, click its blue button located relative to the window rect.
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
  [switch]$AlreadyElevated,
  [switch]$FixStray,
  [switch]$SkipFilter,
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
    $v=$PSBoundParameters[$k]
    if($v -is [switch]){ if($v.IsPresent){ $elArgs+=('-'+$k) } }
    else { $val=[string]$v; if($val -match '\s'){ $val='"'+$val+'"' }; $elArgs+=('-'+$k); $elArgs+=$val }
  }
  try{
    $pr=Start-Process powershell -Verb RunAs -Wait -PassThru -WorkingDirectory $PSScriptRoot -ArgumentList $elArgs
    if($pr){ exit $pr.ExitCode } else { exit 1 }
  }catch{
    Write-Host ('ПОВЫШЕНИЕ НЕ УДАЛОСЬ: '+$_.Exception.Message+' - продолжаю без прав администратора, но «Пропустить установку» в окне «Компоненты Windows» нажать не получится.')
  }
}
$elevState=if($isAdmin){'ПОВЫШЕННЫЙ (администратор)'}else{'БЕЗ ПРАВ АДМИНИСТРАТОРА - системные диалоги не кликнутся'}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$cfg = Get-Content $Config -Raw -Encoding UTF8 | ConvertFrom-Json
$steamRoot  = $cfg.steam_root
$steamExe   = Join-Path $steamRoot 'Steam.exe'
$steamApps  = Join-Path $steamRoot 'steamapps'
$contentLog = Join-Path $steamRoot 'logs\content_log.txt'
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
$maxPasses = if ($ui.max_pass_attempts) { [int]$ui.max_pass_attempts } else { 3 }
# Rounds: one round = one game (install -> run -> delete). After a round the game has playtime, so
# it drops out of the «Незапущенные» filter and the NEXT round naturally picks the next game.
$maxRounds   = if ($Rounds -gt 0) { $Rounds } elseif ($ui.rounds) { [int]$ui.rounds } else { 1 }
$roundPause  = if ($ui.round_pause_sec) { [int]$ui.round_pause_sec } else { 5 }
$stopFile    = if ($cfg.eternal -and $cfg.eternal.stop_file) { [string]$cfg.eternal.stop_file } else { '' }
# Calibration/probe modes are single-shot by design - never run them 50 times.
if ($NavOnly -or $InstallProbe -or $ConfirmNow -or $StrayNow -or $FindInstall -or $SkipPrereq) { $maxRounds = 1 }

$logFile = Join-Path $PSScriptRoot 'data\steam_ui_once_log.txt'
New-Item -ItemType Directory -Force (Split-Path $logFile) | Out-Null
New-Item -ItemType Directory -Force $shotsDir | Out-Null
New-Item -ItemType Directory -Force $refsDir  | Out-Null

function Log($m){ $l=((Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+'  '+$m); Add-Content $logFile $l -Encoding UTF8; Write-Host $l }
Log ('=== запуск: процесс '+$elevState+' (нужен High IL для кликов по окнам «Компоненты Windows»/Fondue) ===')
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
  exit 1
}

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
# Steam CEF dialog affirmative button is blue (gradient ~0x2E7BDD..0x3897EB). Сам скан вынесен в
# blue_btn.ps1 как КОМПИЛИРУЕМЫЙ C# и общая точка входа для офлайн-теста test_btn.ps1: тот же
# перебор пикселей на PowerShell (GetPixel или буфер LockBits через функцию) занимал 215 СЕКУНД на
# прямоугольнике диалога, где кнопки нет - из-за этого каждый цикл «жду» висел минутами.
. (Join-Path $PSScriptRoot 'blue_btn.ps1')
# Core scan: the affirmative button is the LOWEST DENSE blue block (алгоритм и пороги — в
# blue_btn.ps1). Возвращает @{x;y;w;h} в ЭКРАННЫХ координатах или $null.
function Find-BlueButtonInRect([int]$x0,[int]$y0,[int]$w,[int]$ht,[int]$minW=60,[int]$maxW=300){
  if($w -le 10 -or $ht -le 10){ return $null }
  $a=[BLUE]::FindOnScreen($x0,$y0,$w,$ht,$minW,$maxW)
  if($null -eq $a){ return $null }
  return @{ x=[int]$a[0]; y=[int]$a[1]; w=[int]$a[2]; h=[int]$a[3] }
}
function Find-BlueButtonInWindow($hwnd){
  if($null -eq $hwnd -or $hwnd -eq [IntPtr]::Zero){ return $null }
  $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($hwnd,[ref]$r)
  if($r.left -lt 0){ return $null }
  return Find-BlueButtonInRect $r.left $r.top ($r.right-$r.left) ($r.bottom-$r.top)
}
# Install/EULA dialogs are CEF overlays INSIDE the MAIN Steam window: scan ui.dialog_scan_rect
# interpreted RELATIVE TO THE STEAM WINDOW and clamped to it, so pixels of other apps are never
# picked up. The rect must reach the bottom of the dialog - the EULA («Пользовательское соглашение»)
# button «Принять» sits much lower than the plain install-confirm button.
function Find-DialogBlueButton{
  $h=[NAT]::Find(@('Steam'))
  if($h -eq [IntPtr]::Zero){ return $null }
  $wr=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$wr)
  if($wr.left -lt 0){ return $null }   # minimized -> no dialog visible
  $x0=[Math]::Max($wr.left,  $wr.left+$drX)
  $y0=[Math]::Max($wr.top,   $wr.top +$drY)
  $x1=[Math]::Min($wr.right, $wr.left+$drX+$drW)
  $y1=[Math]::Min($wr.bottom,$wr.top +$drY+$drH)
  return Find-BlueButtonInRect $x0 $y0 ($x1-$x0) ($y1-$y0) $btnWmin $btnWmax
}
# Кнопка «УСТАНОВИТЬ» на СТРАНИЦЕ ИГРЫ тоже синяя - ищем её по ЦВЕТУ, а не по фиксированной точке:
# высота шапки страницы зависит от игры, а промах на несколько пикселей молча стоит всего круга
# (клик уходит в фон и STEP5 ждёт 45 с впустую). Полоса поиска - вокруг ui.install_button.
function Find-InstallButton{
  $h=[NAT]::Find(@('Steam'))
  if($h -eq [IntPtr]::Zero){ return $null }
  $wr=New-Object NAT+RECT; [void][NAT]::GetWindowRect($h,[ref]$wr)
  if($wr.left -lt 0){ return $null }   # свернуто - на странице ничего не видно
  $x0=[Math]::Max($wr.left,  $wr.left+$inX-120)
  $y0=[Math]::Max($wr.top,   $wr.top +$inY-45)
  $x1=[Math]::Min($wr.right, $wr.left+$inX+200)
  $y1=[Math]::Min($wr.bottom,$wr.top +$inY+55)
  return Find-BlueButtonInRect $x0 $y0 ($x1-$x0) ($y1-$y0) $btnWmin $btnWmax
}

# ---------- phase evaluation + wait (returns bool; caller decides repair) ----------
function Test-PhaseCheck($ph){
  switch($ph.check){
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
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
 [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a,uint b,bool join);
 public delegate bool EnumProc(IntPtr h,IntPtr l);
 static string[] want; static IntPtr found;
 public static IntPtr Find(string[] subs){ want=subs; found=IntPtr.Zero; EnumWindows((h,l)=>{ if(IsWindowVisible(h)){ int n=GetWindowTextLength(h); if(n>0){ var sb=new StringBuilder(n+1); GetWindowText(h,sb,sb.Capacity); string t=sb.ToString(); foreach(string s in want){ if(t.IndexOf(s,StringComparison.OrdinalIgnoreCase)>=0){ found=h; return false; } } } } return true; }, IntPtr.Zero); return found; }
 public static void TapKey(byte vk){ keybd_event(vk,0,0,IntPtr.Zero); System.Threading.Thread.Sleep(50); keybd_event(vk,0,2,IntPtr.Zero); }
 public static string Txt(IntPtr h){ var s=new StringBuilder(1024); GetWindowText(h,s,s.Capacity); return s.ToString(); }
 public static string Cls(IntPtr h){ var s=new StringBuilder(512); GetClassName(h,s,s.Capacity); return s.ToString(); }
 public static uint Pid(IntPtr h){ uint p; GetWindowThreadProcessId(h,out p); return p; }
 // DWMWA_CLOAKED=14: UWP/shell islands (Start menu, hidden app windows) stay IsWindowVisible=true
 // but are not actually on screen - they must never be treated as stray windows.
 public static bool Cloaked(IntPtr h){ int v; try{ return DwmGetWindowAttribute(h,14,out v,4)==0 && v!=0; }catch{ return false; } }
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
  $scr=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds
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
    if($fgOk -and $r.left -ge 0 -and $w -ge $scr.Width*0.9 -and $ht -ge $scr.Height*0.9){ return $true }
    Log ('  окно Steam: попытка '+$try+': фокус-' + $(if($fgOk){'есть'}else{'НЕТ'}) + ' rect='+$r.left+','+$r.top+','+$r.right+','+$r.bottom)
  }
  return $false
}
function Click-InSteam([int]$x,[int]$y){
  # ОДНОГО ForceForeground МАЛО: IDE/терминал могут вернуть фокус себе через мгновение, и клик
  # уйдёт по чужому окну (так молча умер клик «УСТАНОВИТЬ» на странице игры).
  $h=[NAT]::Find(@('Steam'))
  if($h -ne [IntPtr]::Zero){ if(-not (Ensure-OnTop $h 'Steam')){ Log ('  ВНИМАНИЕ: клик @'+$x+','+$y+' уходит НЕ в Steam - окно не удержало передний план') } }
  [NAT]::Click($x,$y)
}
# Перед ЛЮБЫМ пиксельным поиском/кликом в окне надо убедиться, что окно ДЕЙСТВИТЕЛЬНО наверху:
# GetWindowRect не врет о перекрытии, и пиксели в прямоугольнике диалога могут принадлежать
# чужому окну (IDE/терминал) - тогда «синяя кнопка» найдется в тексте IDE, а клик уйдёт не туда.
# Возвращает $true только когда GetForegroundWindow() реально равен нужному окну.
function Ensure-OnTop($hwnd,[string]$what){
  if($null -eq $hwnd -or $hwnd -eq [IntPtr]::Zero){ return $false }
  for($f=1;$f -le 6;$f++){
    [NAT]::TapKey(0x12)
    [void][NAT]::ForceForeground($hwnd)
    Start-Sleep -Milliseconds 300
    if([NAT]::GetForegroundWindow() -eq $hwnd){ return $true }
  }
  Log ('  ВНИМАНИЕ: окно «'+$what+'» НЕ стало передним — пиксели в его rect могут быть от другого окна')
  return $false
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
  $steamPids=@()
  foreach($p in (Get-Process -ErrorAction SilentlyContinue)){
    try{ if($p.Path -and $p.Path.StartsWith($steamRoot,[StringComparison]::OrdinalIgnoreCase)){ $steamPids+=$p.Id } }catch{}
  }
  foreach($h in [NAT]::Tops()){
    $cls=[NAT]::Cls($h)
    if($allowClass -contains $cls){ continue }
    $t=([NAT]::Txt($h)).Trim()
    if($t.Length -eq 0){ continue }          # безымянные служебные окна не идентифицируем и не трогаем
    if([NAT]::Cloaked($h)){ continue }       # спрятанные UWP-островки (меню Пуск, уведомления)
    $pid_=[NAT]::Pid($h)
    if($steamPids -contains $pid_){ continue }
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
function Get-AppManifestState([int]$appid){ if(-not(Test-Path (AcfPath $appid))){ return @{exists=$false;flags=-1;size=0} }; $c=Get-Content (AcfPath $appid) -Raw; $mf=[regex]::Match($c,'"StateFlags"\s+"(\d+)"'); $ms=[regex]::Match($c,'"SizeOnDisk"\s+"(\d+)"'); $fl=if($mf.Success){[int]$mf.Groups[1].Value}else{-1}; $sz=if($ms.Success){[int64]$ms.Groups[1].Value}else{0}; return @{exists=$true;flags=$fl;size=$sz} }
function Test-Installed([int]$appid){ $s=Get-AppManifestState $appid; return ($s.exists -and $s.flags -eq 4 -and $s.size -gt 0) }
function Invoke-SteamUri([string]$uri){ Start-Process $uri }
# The UNINSTALL dialog is a SEPARATE top-level window (verified: title 'Удаление', class SDL_app,
# same pid as Steam), unlike the install dialog which is an in-window CEF overlay.
function Find-UninstallWindow{ return [NAT]::Find($ui.uninstall_dialog.title) }
function Do-Uninstall([int]$appid){
  Log ('  удаление игры appid='+$appid)
  if(-not (Test-Path (AcfPath $appid))){ Log '  манифеста уже нет — удалять нечего'; return $true }
  $off=@($ui.uninstall_dialog.confirm_offset); $offX=[int]$off[0]; $offY=[int]$off[1]
  Ensure-SteamWindow | Out-Null
  for($t=1;$t -le 3;$t++){
    if(-not (Test-Path (AcfPath $appid))){ Log '  манифест исчез — игра удалена'; return $true }
    Log ('  действие: вызываю удаление steam://uninstall/'+$appid+' (попытка '+$t+')')
    Invoke-SteamUri ("steam://uninstall/"+$appid)
    # wait for the SEPARATE dialog window to appear (it can take a while if Steam is busy)
    Log '  жду: появления отдельного окна диалога «Удаление» (до 30 с)...'
    $dh=[IntPtr]::Zero; $dl=(Get-Date).AddSeconds(30)
    while((Get-Date) -lt $dl){ $dh=Find-UninstallWindow; if($dh -ne [IntPtr]::Zero){break}; Start-Sleep -Milliseconds 500 }
    if($dh -eq [IntPtr]::Zero){ Log '  окно диалога удаления НЕ появилось'; continue }
    Log '  дождался: окно «Удаление» на экране'
    $onTop=Ensure-OnTop $dh 'Удаление'
    $onTopTxt=if($onTop){'да'}else{'НЕТ'}
    $r=New-Object NAT+RECT; [void][NAT]::GetWindowRect($dh,[ref]$r)
    # primary: blue affirmative button located by COLOR inside the dialog window itself;
    # fallback: fixed offset from the dialog window's top-left (window position varies, size doesn't)
    $b=Find-BlueButtonInWindow $dh
    if($b){ [NAT]::Click($b.x,$b.y); Log ('  действие: подтверждаю удаление — клик по синей кнопке @'+$b.x+','+$b.y+' (кнопка '+$b.w+'x'+$b.h+', окно @'+$r.left+','+$r.top+', наверху='+$onTopTxt+')') }
    else { [NAT]::Click($r.left+$offX,$r.top+$offY); Log ('  действие: синюю кнопку не нашёл — кликаю по смещению @'+($r.left+$offX)+','+($r.top+$offY)+' (окно @'+$r.left+','+$r.top+', наверху='+$onTopTxt+')') }
    Log '  жду: исчезновения манифеста игры (до 20 с)...'
    $dl2=(Get-Date).AddSeconds(20)
    while((Get-Date) -lt $dl2){ if(-not (Test-Path (AcfPath $appid))){ break }; Start-Sleep -Milliseconds 500 }
  }
  if(Wait-Uninstall $appid $UninstallTimeoutSec){ Log ('  УДАЛЕНО: appid='+$appid); return $true }
  throw ("удаление не завершено: appid="+$appid)
}
function Get-NewLogTail([long]$fromLen){ if(-not(Test-Path $contentLog)){ return '' }; $fs=[System.IO.File]::Open($contentLog,'Open','Read','ReadWrite'); try{ if($fromLen -gt $fs.Length){$fromLen=0}; [void]$fs.Seek($fromLen,'Begin'); $sr=New-Object System.IO.StreamReader($fs);$t=$sr.ReadToEnd();$sr.Dispose();return $t } finally { $fs.Dispose() } }
function Wait-Install([int]$appid,[int]$timeoutSec){ $start=(Get-Date); $fromLen=if(Test-Path $contentLog){(Get-Item $contentLog).Length}else{0}; while(((Get-Date)-$start).TotalSeconds -lt $timeoutSec){ if(Test-Installed $appid){return 'installed'}; foreach($line in ((Get-NewLogTail $fromLen) -split "`n")){ if($line -match ("AppID "+$appid+"\b")){ foreach($sig in $failSig){ if($line -match $sig){ return ('failed:'+($line -replace '^\s*\[[^\]]*\]\s*','').Trim()) } } } }; Start-Sleep -Seconds $PollSec }; return 'timeout' }
function Get-GameProc([int]$appid){ if(-not(Test-Path (AcfPath $appid))){ return @() }; $c=Get-Content (AcfPath $appid) -Raw; $inst=[regex]::Match($c,'"installdir"\s+"([^"]*)"').Groups[1].Value; if(-not $inst){ return @() }; $dir=Join-Path (Join-Path $steamApps 'common') $inst; Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -and $_.Path.StartsWith($dir,[StringComparison]::OrdinalIgnoreCase) } catch { $false } } }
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
  else { Log ('кнопка «УСТАНОВИТЬ» по цвету НЕ найдена вокруг @'+$inX+','+$inY+' — STEP5 кликнул бы фиксированную точку (открыта ли страница игры?)') }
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

# ---------------- one PASS: STEP 1-8, every step verify -> act -> verify ----------------
function Run-Pass{
  $script:PassAppid=0
  # STEP 1: environment gate - Steam present, restored, foreground, maximized
  Log 'STEP1: действие: вывожу Steam на передний план и разворачиваю на весь экран'
  if(-not (Ensure-SteamWindow)){ throw 'STEP1: окно Steam не найдено / не развернуто после повторов' }
  Log 'STEP1 OK: Steam активен и развернут (проверено)'
  # STEP 2: library view (verify; navigate via URI only if needed - clicking the tab opens a dropdown)
  if(-not (Ensure-LibraryView)){ throw 'STEP2: вид библиотеки не распознан' }
  Log 'STEP2 OK: библиотека открыта (проверено)'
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
  if($NavOnly){ Log '=== РЕЖИМ НАВИГАЦИИ: шаги 1-4 проверены, останавливаюсь перед установкой ==='; return }
  # STEP 5: install. If a non-shared game is ALREADY installed (leftover from a prior attempt)
  # it is the first filtered game (installed+unplayed sorts first) - skip install, keep it for RUN.
  $appid=0
  $inst=@(Get-ManifestIds | Where-Object { $sharedIds -notcontains $_ })
  if($inst.Count -gt 0){
    $appid=$inst[0]; Log ('STEP5: игра appid='+$appid+' уже установлена — пропускаю установку (её всё равно надо ЗАПУСТИТЬ перед удалением)')
    $st=Get-AppManifestState $appid
    if($st.flags -ne 4){
      # недокачанный остаток (например после аварийного рестарта Steam): качаем заново.
      # Steam обычно сам возобновляет закачку при старте клиента, но перестраховываемся триггером.
      Log ('STEP5: игра appid='+$appid+' установлена НЕ полностью (StateFlags='+$st.flags+') — действие: возобновляю установку steam://install')
      Invoke-SteamUri ("steam://install/"+$appid); Start-Sleep -Seconds 3
      $res=Wait-Install $appid $InstallTimeoutSec
      if($res -ne 'installed'){ throw ('STEP5: установка не завершилась ('+$res+')') }
    }
  } else {
    $before=@(Get-ManifestIds)
    $ok=$false
    for($t=1;$t -le 2 -and -not $ok;$t++){
      # чужое окно (например диалог отказа упавшей игры) садится ровно поверх «УСТАНОВИТЬ» -
      # убираем его ДО клика, иначе клик уходит в чужой window и установка не начинается
      Close-StrayWindows ('STEP5: перед кликом УСТАНОВИТЬ, попытка '+$t) | Out-Null
      Ensure-SteamWindow | Out-Null
      Log ('STEP5: действие: кликаю «УСТАНОВИТЬ» на странице игры (попытка '+$t+')')
      # сначала кнопка найденная по цвету (держит позицию если страница сдвинулась), иначе фикс. точка
      $ib=Find-InstallButton
      if($ib){ Log ('  нашёл синюю «УСТАНОВИТЬ» по цвету @'+$ib.x+','+$ib.y+' размером '+$ib.w+'x'+$ib.h); Click-InSteam $ib.x $ib.y }
      else { Log ('  по цвету кнопку не нашёл — кликаю фиксированную точку @'+$inX+','+$inY); Click-InSteam $inX $inY }
      # Два возможных исхода (проверены вживую): Steam показывает CEF-диалог (надо кликнуть
      # синюю кнопку) ЛИБО установка сразу начинается БЕЗ диалога. Ждём и то и другое.
      # Диалогов может быть ДВА подряд: подтверждение установки, а затем EULA
      # («Пользовательское соглашение» -> «Принять») - поэтому крутимся, пока не появится манифест.
      Log 'STEP5: жду: диалога установки/EULA (подтвержду сам) ИЛИ начала установки без диалога (до 45 с)...'
      $dl=(Get-Date).AddSeconds(45); $tick=0
      while((Get-Date) -lt $dl){
        $new=@(Get-ManifestIds | Where-Object { $before -notcontains $_ -and $sharedIds -notcontains $_ })
        if($new.Count -gt 0){ Log ('  дождался: установка началась, новый манифест appid='+$new[0]); $ok=$true; break }
        $b=Find-DialogBlueButton
        if($b){
          $h=[NAT]::Find(@('Steam')); $onTopTxt=if(Ensure-OnTop $h 'Steam'){'да'}else{'НЕТ'}
          [NAT]::Click($b.x,$b.y); Log ('  действие: диалог (подтверждение установки / EULA «Принять») — кликаю синюю кнопку @'+$b.x+','+$b.y+' размером '+$b.w+'x'+$b.h+' (наверху='+$onTopTxt+')')
        } else { if(($tick % 5) -eq 0){ Log '  жду: диалог появится ИЛИ установка начнётся сама (манифест)...' } }
        $tick++; Start-Sleep -Milliseconds 1000
      }
    }
    $new=@(Get-ManifestIds | Where-Object { $before -notcontains $_ -and $sharedIds -notcontains $_ })
    if(-not $ok -or $new.Count -eq 0){ throw 'STEP5: установка не началась: нет ни подтверждённого диалога, ни нового манифеста за 45 с (возможен диалог, чья кнопка не попадает в ui.dialog_scan_rect — смотри data\shots\*FAIL.png)' }
    $appid=$new[0]
    $st=Get-AppManifestState $appid
    Log ('STEP5 OK: установка началась, appid='+$appid+' StateFlags='+$st.flags+' (проверено)')
    if($InstallProbe){ Log 'PROBE: определение appid сработало; удаляю игру для очистки'; Do-Uninstall $appid; Log '=== PROBE ГОТОВ ==='; return }
    # STEP 6: wait until fully installed (StateFlags=4 AND SizeOnDisk>0)
    Log ('STEP6: жду: полной установки appid='+$appid+' (StateFlags=4, до '+$InstallTimeoutSec+' с)...')
    $res=Wait-Install $appid $InstallTimeoutSec
    if($res -ne 'installed'){ throw ('STEP6: установка не завершилась ('+$res+') appid='+$appid) }
    Log 'STEP6 OK: игра полностью установлена (проверено)'
  }
  $script:PassAppid=$appid
  # STEP 7: RUN + VERIFY THE LAUNCH ACTUALLY HAPPENED (process appeared - a later crash is fine,
  # never seeing the game start is NOT) + keep it running RunSeconds + close. Only then STEP8.
  Ensure-SteamWindow | Out-Null
  Log ('STEP7: действие: ЗАПУСКАЮ игру appid='+$appid+' (steam://run)')
  Invoke-SteamUri ("steam://run/"+$appid)
  Log ('STEP7: жду: появления процесса игры — это подтверждение запуска (до '+$LaunchSettle+' с)...')
  $launched=$false; $dl=(Get-Date).AddSeconds($LaunchSettle); $nextPrereq=(Get-Date)
  while((Get-Date) -lt $dl){
    if(@(Get-GameProc $appid).Count -gt 0){ $launched=$true; break }
    # Игра может попросить компонент Windows: диалог модальный и процесс игры НЕ появится, пока
    # не нажато «Пропустить установку» - поэтому проверяем прямо здесь, а не только на границе круга
    if((Get-Date) -ge $nextPrereq){ Skip-ComponentDialogs ('STEP7: запуск appid='+$appid) | Out-Null; $nextPrereq=(Get-Date).AddSeconds(3) }
    Start-Sleep -Milliseconds 300
  }
  if(-not $launched){
    Close-StrayWindows ('STEP7: запуск appid='+$appid+' не подтверждён') | Out-Null
    $dl2=(Get-Date).AddSeconds(20)
    while((Get-Date) -lt $dl2){ if(@(Get-GameProc $appid).Count -gt 0){ $launched=$true; break }; Start-Sleep -Milliseconds 500 }
  }
  if(-not $launched){ throw ('STEP7: запуск НЕ подтвержден для appid='+$appid+' — процесс игры так и не появился за '+$LaunchSettle+' с (после этого ещё 20 с после чистки окон); НЕ удаляю') }
  Log 'STEP7 OK: запуск подтвержден — процесс игры появился'
  Log ('STEP7: жду: игра погоняет запущенной '+$RunSeconds+' с...')
  $waited=0; $nextPrereq=(Get-Date)
  while($waited -lt $RunSeconds){
    if(@(Get-GameProc $appid).Count -eq 0){ Log ('STEP7: игра закрылась сама через '+$waited+' с (краш ПОСЛЕ подтвержденного запуска — допустимо)'); break }
    # второй и последующие компоненты могут попроситься уже ПОСЛЕ старта игры
    if((Get-Date) -ge $nextPrereq){ Skip-ComponentDialogs ('STEP7: игра appid='+$appid+' запущена') | Out-Null; $nextPrereq=(Get-Date).AddSeconds(5) }
    Start-Sleep -Seconds $PollSec; $waited+=$PollSec
  }
  Log 'STEP7: действие: закрываю игру (убиваю процесс)'
  foreach($p in @(Get-GameProc $appid)){ Log ('  действие: убиваю PID='+$p.Id); try{ Stop-Process -Id $p.Id -Force }catch{} }
  Start-Sleep -Seconds 3
  # крах/убийство игры оставляет системный диалог ошибки (csrss, #32770) - он перекроет и кнопку
  # диалога удаления, поэтому вычищаю окна сразу здесь, а не только на границе круга
  Close-StrayWindows ('STEP8: после закрытия игры appid='+$appid) | Out-Null
  # STEP 8: uninstall (ONLY reachable after confirmed launch) + verify removal
  Log 'STEP8: запуск подтвержден и игра закрыта — можно удалять'
  Do-Uninstall $appid
  Log ('=== ПРОГОН ГОТОВ: appid='+$appid+' установлен, запущен, удален ===')
}

# ---------------- MAIN: rounds loop; inside a round: pass loop with clean-slate escalation ----------------
# Запуск оператором = намерение работать: устаревший стоп-файл (остался от остановки прошлого
# цикла) чистим ОДИН раз на старте, иначе 50 кругов превратились бы в 0. Создать его снова можно
# в любой момент — цикл доделает текущий круг и аккуратно завершится.
if($stopFile -and (Test-Path $stopFile)){ Remove-Item $stopFile -Force -ErrorAction SilentlyContinue; Log ('удалил старый стоп-файл '+$stopFile+' (запуск = работаю до конца)') }
Log ('=== SteamOnceUI: СТАРТ: кругов до '+$maxRounds+' (проверка -> самопочинка -> рестарт Steam при проблемах) ===')
$script:Round=0
$doneRounds=0
for($round=1;$round -le $maxRounds;$round++){
  $script:Round=$round
  if($stopFile -and (Test-Path $stopFile)){ Log ('стоп-файл '+$stopFile+' — остановка после '+$doneRounds+' круг(ов)'); break }
  Log ('######## КРУГ '+$round+' из '+$maxRounds+' ########')
  # ГЕЙТ ПО ОКНАМ: круг не начинается, пока на экране осталось что-то кроме Steam/IDE/оболочки.
  # Не закрытое руками/автоматом чужое окно = остановка, чтобы оператор разобрался, а не молчаливый
  # прогон вслепую (так раньше «зависали» круги: клик по кнопке уходил в диалог отказа упавшей игры).
  if(-not (Close-StrayWindows ('старт круга '+$round))){ throw ('круг '+$round+': чужие окна не закрылись - остановка для разбора (см. '+$foreignCsv+' и data\shots\STRAY_*.png)') }
  $passOk=$false
  for($pass=1;$pass -le $maxPasses -and -not $passOk;$pass++){
    try{
      Log ('===== ПОПЫТКА ПРОГОНА '+$pass+' из '+$maxPasses+' (круг '+$round+') =====')
      if(-not (Ensure-SteamWindow)){ throw 'перед стартом нет доступного окна Steam' }
      Run-Pass
      $passOk=$true
    } catch {
      $msg=$_.Exception.Message
      Write-Host ('КРУГ '+$round+' ПРОГОН '+$pass+' ПРОВАЛЕН: '+$msg)
      Log ('КРУГ '+$round+' ПРОГОН '+$pass+' ПРОВАЛЕН: '+$msg)
      try{ $p=Shot ('R'+$round+'P'+$pass+'_FAIL'); Log ('  скриншот места ошибки: '+$p) }catch{}
      if($pass -lt $maxPasses){ Log '  ЭСКАЛАЦИЯ: перезапускаю Steam и пробую прогон заново с STEP1'; Restart-Steam | Out-Null }
    }
  }
  if(-not $passOk){ throw ('круг '+$round+': все '+$maxPasses+' попытки прогона провалены') }
  $doneRounds++
  Log ('=== КРУГ '+$round+' ГОТОВ: обработано игр '+$doneRounds+' (последний appid='+$script:PassAppid+') ===')
  if($round -lt $maxRounds){ Log ('  жду: '+$roundPause+' с перед следующим кругом...'); Start-Sleep -Seconds $roundPause }
}
Log ('=== SteamOnceUI: ВСЁ OK: кругов выполнено '+$doneRounds+' из '+$maxRounds+' ===')
