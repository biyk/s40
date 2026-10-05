param(
  [switch]$Watch,
  [int]$IntervalSec = 3
)
$ErrorActionPreference = 'Stop'
$cfgPath = 'C:\Users\Name\Desktop\s40\steam_config.json'
$cfg = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
$et = $cfg.eternal
$stateFile = $et.state_file
$logFile   = $et.log_file
$stopFile  = $et.stop_file
$doneFile  = $et.done_file
$skipFile  = $cfg.skip_file
$steamApps = Join-Path $cfg.steam_root 'steamapps'

function AgeSec([string]$ts){
  try { $t=[datetime]::ParseExact($ts,'yyyy-MM-dd HH:mm:ss',[System.Globalization.CultureInfo]::InvariantCulture); return [int]((Get-Date)-$t).TotalSeconds } catch { return -1 }
}
function Count-Installed(){
  $n=0
  if(Test-Path $steamApps){
    Get-ChildItem $steamApps -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | ForEach-Object {
      $c=Get-Content $_.FullName -Raw; $f=[regex]::Match($c,'"StateFlags"\s+"(\d+)"')
      if($f.Success -and [int]$f.Groups[1].Value -eq 4){ $n++ }
    }
  }
  return $n
}
function CsvCount($p){ if($p -and (Test-Path $p)){ return @(Import-Csv $p -ErrorAction SilentlyContinue).Count } return 0 }

while($true){
  $cycle=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*SteamCycleForever.ps1*' -and $_.CommandLine -notlike '*DryRun*' })
  $steam=@(Get-Process steam -ErrorAction SilentlyContinue)
  $state=$null
  if(Test-Path $stateFile){ try { $state=Get-Content $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch {} }
  $age = if($state){ AgeSec ([string]$state.ts) } else { -1 }
  $stop = Test-Path $stopFile
  $installed = Count-Installed
  $alive = $cycle.Count -ge 1

  if($Watch){ Clear-Host }
  Write-Host ('===== STEAM CYCLE MONITOR  ' + (Get-Date -Format 'HH:mm:ss') + ' =====')
  Write-Host ('cycle process : ' + $(if($alive){'ALIVE (PID ' + (($cycle | ForEach-Object { $_.ProcessId }) -join ',') + ')'}else{'NOT RUNNING'}))
  Write-Host ('steam process : ' + $(if($steam.Count -ge 1){'running (PID ' + $steam[0].Id + ')'}else{'NOT RUNNING'}))
  Write-Host ('stop file     : ' + $(if($stop){'PRESENT (stops at next boundary)'}else{'absent'}))
  Write-Host ('installed now : ' + $installed)
  Write-Host ('done / skip   : done=' + (CsvCount $doneFile) + '  skip=' + (CsvCount $skipFile))
  if($state){
    Write-Host ('current stage : ' + $state.stage + '  appid=' + $state.appid + ' (' + $state.name + ')  age=' + $age + 's  ' + $state.detail)
  } else { Write-Host 'current stage : (no state file)' }

  $v='?'
  if(-not $alive -and $stop){ $v='STOPPED (stop file present)' }
  elseif(-not $alive){ $v='DEAD / NOT RUNNING -> start it detached' }
  elseif($age -ge 0 -and $age -le 120){ $v='RUNNING - working right now' }
  elseif($age -gt 120){ $v='STALLED? alive but no heartbeat for ' + $age + 's' }
  else { $v='RUNNING (no parseable heartbeat yet)' }
  Write-Host ('VERDICT       : ' + $v)

  Write-Host '--- last 8 log lines ---'
  if(Test-Path $logFile){ Get-Content $logFile -Tail 8 | ForEach-Object { Write-Host ('  ' + $_) } } else { Write-Host '  (no log)' }

  if(-not $Watch){ break }
  Start-Sleep -Seconds $IntervalSec
}
