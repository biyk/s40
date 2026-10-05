$exe = 'C:\Program Files (x86)\Steam\Steam.exe'
if (Test-Path $exe) {
  $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'steam' })
  if ($running.Count -gt 0) {
    Write-Host ('steam already running: ' + (($running | Select-Object -ExpandProperty Name) -join ','))
  } else {
    Start-Process $exe
    Write-Host 'started steam.exe'
  }
} else {
  Write-Host ('steam.exe NOT FOUND at ' + $exe)
}
