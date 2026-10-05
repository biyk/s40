$ErrorActionPreference = 'Continue'
$out = "$PSScriptRoot\diag_net35_out2.txt"
Set-Content -Path $out -Value "=== DIAG 2 ==="
function Log($s) { Add-Content -Path $out -Value ([Text.Encoding]::ASCII.GetString([Text.Encoding]::ASCII.GetBytes([string]$s))) }

Log "--- OS build ---"
$cv = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion')
Log ("ProductName=" + $cv.ProductName + " Release=" + $cv.Release + " DisplayVersion=" + $cv.DisplayVersion + " UBR=" + $cv.UBR + " Build=" + $cv.CurrentBuildNumber)

Log "--- NetFx3 package payload presence in WinSxS ---"
foreach ($k in 'Netfx3-Client-Package','Netfx3-Win' ) { }
Get-ChildItem 'C:\Windows\servicing\Packages' -Filter '*Netfx3*' -ErrorAction SilentlyContinue | ForEach-Object { Log ("pkg: " + $_.Name) }
Log ("Framework dir v3.0: exists=" + (Test-Path 'C:\Windows\Microsoft.NET\Framework\v3.0') + " v3.5: exists=" + (Test-Path 'C:\Windows\Microsoft.NET\Framework\v3.5'))

Log "--- drive D: content ---"
if (Test-Path 'D:\') {
    Get-ChildItem 'D:\' -Force -ErrorAction SilentlyContinue | ForEach-Object { Log ("D:\ " + $_.Name) }
    Log ("D:\setup.exe exists=" + (Test-Path 'D:\setup.exe') + " D:\sources exists=" + (Test-Path 'D:\sources'))
    $esd = Get-ChildItem 'D:\sources' -ErrorAction SilentlyContinue | Select-Object -First 10
    foreach ($e in $esd) { Log ("   D:\sources\" + $e.Name + " " + $e.Length) }
    Get-ChildItem 'D:\' -Recurse -Depth 3 -Filter 'sxs' -Directory -ErrorAction SilentlyContinue | ForEach-Object { Log ("   sxs folder: " + $_.FullName) }
} else { Log "D: not accessible" }
Get-CimInstance Win32_LogicalDisk | ForEach-Object { Log ("disk " + $_.DeviceID + " drvtype=" + $_.DriveType + " freesize=" + [math]::Round($_.FreeSpace/1GB,1) + "GB label=" + $_.VolumeName) }

Log "--- TLS check to WU CDN (ascii) ---"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
foreach ($u in 'http://download.windowsupdate.com/','https://download.windowsupdate.com/c/Microsoft/download/','https://www.microsoft.com/') {
    try {
        $req = [Net.HttpWebRequest]::Create($u); $req.Method='HEAD'; $req.Timeout=15000
        $resp = $req.GetResponse()
        Log ("OK " + $u + " -> " + [int]$resp.StatusCode + " " + $resp.ContentType)
        $resp.Close()
    } catch { Log ("ERR " + $u + " -> " + $_.Exception.GetType().Name + " : " + $_.Exception.Message) }
}

Log "--- BITS transfer jobs ---"
Get-BitsTransfer -AllUsers -ErrorAction SilentlyContinue | ForEach-Object { Log ("bits " + $_.JobId + " state=" + $_.JobState + " " + $_.JobStatus + " owner=" + $_.Owner) }
if (-not (Get-BitsTransfer -AllUsers -ErrorAction SilentlyContinue)) { Log "(no bits jobs or access denied)" }

Log "--- DISM get-capabilities (needs admin, may fail) ---"
try {
    $d = & dism.exe /online /Get-CapabilityInfo /CapabilityName:NetFx3~~~~20180410 /English 2>&1
    ($d | Select-Object -First 15) | ForEach-Object { Log ("dism: " + $_) }
} catch { Log ("dism err " + $_.Exception.Message) }

Log "--- CBS log tail (NetFx3 lines) ---"
$cbs = 'C:\Windows\Logs\CBS\CBS.log'
if (Test-Path $cbs) {
    Select-String -Path $cbs -Pattern 'NetFx3' -SimpleMatch | Select-Object -Last 20 | ForEach-Object { Log ("cbs: " + $_.Line) }
    Log ("cbs last write: " + (Get-Item $cbs).LastWriteTime)
} else { Log "no CBS.log" }

Log "--- DISM log dir ---"
Log ("C:\Windows\Logs exists=" + (Test-Path 'C:\Windows\Logs'))
Log ("C:\Windows\Logs\DISM exists=" + (Test-Path 'C:\Windows\Logs\DISM'))
if (Test-Path 'C:\Windows\Logs\DISM\dism.log') {
    (Get-Content 'C:\Windows\Logs\DISM\dism.log' -Tail 25) | ForEach-Object { Log ("dismlog: " + $_) }
}
Log "--- done ---"
Write-Host "OK"
