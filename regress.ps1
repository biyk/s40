# regress.ps1 (ASCII only) - offline regression set for the blue-button scanner (blue_btn.ps1).
# Every case is a REAL saved screenshot with a known answer, so a detector change cannot silently
# break dialog confirmation. Run after touching blue_btn.ps1 / dialog logic:
#   powershell -NoProfile -ExecutionPolicy Bypass -File regress.ps1
$root=$PSScriptRoot
$cases=@(
  # install/EULA dialog "Ustanovit" (CEF overlay inside the Steam window) - 196x32
  @{ shot='20261005_165945_R1P2_FAIL.png'; x=650; y=440; w=620; h=420; exp='748,642' },
  # uninstall dialog "Udalit" scanned through the same dialog scan rect - 283x32
  @{ shot='20261005_165140_R1P1_FAIL.png'; x=650; y=440; w=620; h=420; exp='819,540' },
  # uninstall dialog scanned by its OWN window rect (Find-BlueButtonInWindow path)
  @{ shot='20261005_170742_ABORT.png';     x=663; y=359; w=320; h=260; exp='809,530' },
  # clean game page, no dialog anywhere in the rect: must NOT find a button
  @{ shot='newwin_front.png';              x=650; y=440; w=620; h=420; exp='none' }
)
$fail=0
foreach($c in $cases){
  $p=Join-Path $root ('data\shots\'+$c.shot)
  if(-not (Test-Path $p)){ Write-Host ('MISSING SHOT: '+$p); $fail++; continue }
  & (Join-Path $root 'test_btn.ps1') -Path $p -x $c.x -y $c.y -w $c.w -h $c.h -Expect $c.exp
  if($LASTEXITCODE -ne 0){ $fail++ }
}
Write-Host ('--- cases: '+$cases.Count+', failures: '+$fail+' ---')
if($fail -eq 0){ Write-Host 'REGRESSION: PASS'; exit 0 }
Write-Host 'REGRESSION: FAIL'; exit 1
