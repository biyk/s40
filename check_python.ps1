foreach($c in @('python','py','python3')){
  $r=Get-Command $c -ErrorAction SilentlyContinue
  if($r){ Write-Host ($c+' -> '+$r.Source); try { & $c --version 2>&1 | ForEach-Object { Write-Host ('   '+$_) } } catch { Write-Host ('   version check failed: '+$_.Exception.Message) } }
  else { Write-Host ($c+' -> NOT FOUND') }
}
# pip and key libs
$py = (Get-Command python -ErrorAction SilentlyContinue)
if($py){
  & python -m pip --version 2>&1 | ForEach-Object { Write-Host ('pip: '+$_) }
  foreach($m in @('cv2','numpy','mss','pyautogui','win32gui','pygetwindow')){
    $ok = & python -c ("import importlib.util,sys; sys.exit(0 if importlib.util.find_spec('"+$m+"') else 1)") 2>$null
    Write-Host ($m + ': ' + $(if($LASTEXITCODE -eq 0){'installed'}else{'missing'}))
  }
}
