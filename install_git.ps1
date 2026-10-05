# install_git.ps1 (ASCII only) - download latest Git for Windows 64-bit installer and install silently.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$api = 'https://api.github.com/repos/git-for-windows/git/releases/latest'
$rel = Invoke-RestMethod $api -Headers @{ 'User-Agent' = 's40-setup' }
$asset = $rel.assets | Where-Object { $_.name -match '^Git-\d+(\.\d+)*-64-bit\.exe$' } | Select-Object -First 1
if(-not $asset){ throw ('installer asset not found in release ' + $rel.tag_name) }
Write-Host ('DOWNLOAD: ' + $asset.name + ' (' + $rel.tag_name + ', ' + [math]::Round($asset.size/1MB,1) + ' MB)')
$tmp = Join-Path $env:TEMP $asset.name
Invoke-WebRequest $asset.browser_download_url -OutFile $tmp -UseBasicParsing
Write-Host ('SAVED: ' + $tmp + ' size=' + (Get-Item $tmp).Length)
Write-Host 'INSTALL: silent /VERYSILENT /NORESTART'
Start-Process $tmp -ArgumentList '/VERYSILENT','/NORESTART','/SP-','/NOCLOSEPROCESSWINDOW' -Wait
$g = 'C:\Program Files\Git\cmd\git.exe'
if(Test-Path $g){ Write-Host ('OK: ' + $g); & $g --version } else { throw 'git.exe not found after install' }
