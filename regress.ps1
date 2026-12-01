# regress.ps1 (ASCII only) - offline regression set for the accent-button scanner (blue_btn.ps1).
# Every case is a REAL saved screenshot with a known answer, so a detector change cannot silently
# break dialog confirmation. Run after touching blue_btn.ps1 / dialog logic:
#   powershell -NoProfile -ExecutionPolicy Bypass -File regress.ps1
$root=$PSScriptRoot
# synthetic image for the minimum-height cases (see below): dark dialog background, a real 96x32
# accent button at the top and a 119x14 accent TEXT LINE lower on the screen, in the same color
# (#2E7BDD) that the install dialog button uses.
$synth=Join-Path $env:TEMP 's40_minh_synth.png'
Add-Type -AssemblyName System.Drawing
$bmp=New-Object System.Drawing.Bitmap(400,400)
$g=[System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::FromArgb(27,32,41))
$br=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(46,123,221))
$g.FillRectangle($br,100,100,96,32)
$g.FillRectangle($br,200,300,119,14)
$br.Dispose(); $g.Dispose()
$bmp.Save($synth,[System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
$cases=@(
  # install/EULA dialog "Ustanovit" (CEF overlay inside the Steam window) - 196x32
  @{ shot='20261005_165945_R1P2_FAIL.png'; x=650; y=440; w=620; h=420; exp='748,642' },
  # uninstall dialog "Udalit" scanned through the same dialog scan rect - 283x32
  @{ shot='20261005_165140_R1P1_FAIL.png'; x=650; y=440; w=620; h=420; exp='819,540' },
  # uninstall dialog scanned by its OWN window rect (Find-BlueButtonInWindow path)
  @{ shot='20261005_170742_ABORT.png';     x=663; y=359; w=320; h=260; exp='809,530' },
  # launch-error overlay "executable not found" (CEF inside the main window): blue "Zakryt" 141x32.
  # This is exactly what Close-LaunchErrorDialog clicks after a broken-path repair.
  @{ shot='20261006_132240_R19P3_FAIL.png'; x=650; y=440; w=620; h=420; exp='1186,537' },
  # clean game page, no dialog anywhere in the rect: must NOT find a button
  @{ shot='newwin_front.png';              x=650; y=440; w=620; h=420; exp='none' },
  # "take a controller" Steam dialog (separate 700x480 window): GREEN OK button, 100x32.
  # The shot is a window crop, so image coords == window-relative coords.
  @{ shot='steam_controller_dialog.png';   x=0; y=0; w=700; h=480; mode=2; exp='350,452' },
  # same crop scanned for BLUE only must find NOTHING (proves the green block is not a blue artifact)
  @{ shot='steam_controller_dialog.png';   x=0; y=0; w=700; h=480; mode=0; exp='none' },
  # GAME PAGE proof (23.10): the accent block of an INSTALLED game is the library PLAY button, a
  # LIGHT green #81D683 (rgb 129,214,131) - the old IsGreen (tuned to the olive dialog green
  # #769505) rejected it, so the new game_page check would have failed on a perfectly good page.
  # Clean 1918x938 shot, button measured 161x46 centered @375,431.
  @{ shot='20261023_075632_STRAY.png';     x=248; y=360; w=320; h=180; minW=110; mode=2; exp='375,431' },
  # the same rect on the shot taken when the cycle reported "there is NO install button": the IDE
  # window sits ON TOP of maximized Steam exactly there (pixel @360,430 = #1E1F22, the IDE background)
  # -> the scanner must find NOTHING. The old game_page ref (a flat gray strip) said sim=100% here.
  @{ shot='20261023_120138_R1P2_FAIL.png'; x=248; y=360; w=320; h=180; minW=110; mode=2; exp='none' },
  # MINIMUM HEIGHT (23.10 19:59:10, the cycle clicked a 119x14 BLUE TEXT LINE @852,576 and called it
  # the dialog button). No saved shot survives for that exact screen state, so the case is built from
  # the measured numbers instead: a 119x14 block UNDER a real 96x32 button, same accent color, dialog
  # thresholds minW=90. The scanner walks rows bottom-up and returns the LOWEST block, so with the old
  # 14 px floor it must answer the text line - and with minH=22 it must SKIP it and still find the
  # button above (a rejected candidate must not abort the scan).
  @{ path=$synth; x=0; y=0; w=400; h=400; minW=90; minH=14; exp='259,306' },
  @{ path=$synth; x=0; y=0; w=400; h=400; minW=90; minH=22; exp='147,115' }
)
$fail=0
foreach($c in $cases){
  if($c.ContainsKey('path')){ $p=$c.path }
  else {
    $p=Join-Path $root ('data\refs\'+$c.shot)
    if(-not (Test-Path $p)){ $p=Join-Path $root ('data\shots\'+$c.shot) }
  }
  if(-not (Test-Path $p)){ Write-Host ('MISSING SHOT: '+$p); $fail++; continue }
  $mode=if($c.ContainsKey('mode')){ $c.mode } else { 0 }
  $minw=if($c.ContainsKey('minW')){ $c.minW } else { 60 }
  $minh=if($c.ContainsKey('minH')){ $c.minH } else { 14 }
  & (Join-Path $root 'test_btn.ps1') -Path $p -x $c.x -y $c.y -w $c.w -h $c.h -Mode $mode -MinW $minw -MinH $minh -Expect $c.exp
  if($LASTEXITCODE -ne 0){ $fail++ }
}
Write-Host ('--- cases: '+$cases.Count+', failures: '+$fail+' ---')
if($fail -eq 0){ Write-Host 'REGRESSION: PASS'; exit 0 }
Write-Host 'REGRESSION: FAIL'; exit 1
