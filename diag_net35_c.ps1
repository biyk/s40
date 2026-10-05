$out = "$PSScriptRoot\diag_net35_c.txt"
function L($s){ Add-Content -Path $out -Value ([Text.Encoding]::ASCII.GetString([Text.Encoding]::ASCII.GetBytes([string]$s))) }
Set-Content -Path $out -Value "=== DIAG C ==="

L "--- pending reboot / CBS pending.xml ---"
L ("pending.xml exists = " + (Test-Path 'C:\Windows\WinSxS\pending.xml'))
L ("RebootRequired TxR exists = " + (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootInProgress'))
$k='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing'
if (Test-Path $k) { (Get-ItemProperty $k).PSObject.Properties | Where-Object { $_.Name -match 'Reboot|Pending' } | ForEach-Object { L ("  " + $_.Name + " = " + $_.Value) } }
$rebootKeys = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\PendingFileRenameOperations'
L ("PendingFileRename present = " + ((Get-Item 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager').GetValueNames() -contains 'PendingFileRenameOperations'))

L "--- search local sxs sources (read-only) ---"
$candidates = @(
 'C:\sources\sxs','C:\$WINDOWS.~BT\Sources\sxs',
 'D:\sources\sxs','E:\sources\sxs','F:\sources\sxs','G:\sources\sxs'
)
foreach ($c in $candidates) { L ($c + " exists=" + (Test-Path $c)) }
L ('C:\$WINDOWS.~BT exists = ' + (Test-Path 'C:\$WINDOWS.~BT'))
Get-ChildItem 'C:\' -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*WINDOWS*' -or $_.Name -like '*sources*' } | ForEach-Object { L ("  root dir: " + $_.FullName) }

L "--- any install.wim / esd with sxs on fixed drives ---"
foreach ($d in (Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Free -ne $null })) {
    $root = $d.Root
    $wim = Get-ChildItem -Path $root -Recurse -Depth 3 -Include 'install.wim','install.esd','*.iso' -File -ErrorAction SilentlyContinue | Select-Object -First 5
    foreach ($w in $wim) { L ("iso/wim: " + $w.FullName + " " + [math]::Round($w.Length/1MB) + "MB") }
}

L "--- optical/removable drives ---"
Get-CimInstance Win32_LogicalDisk | ForEach-Object { L ($_.DeviceID + " DriveType=" + $_.DriveType + " (5=CD,3=HDD)") }

L "--- WU https reachability detail (TLS handshake) ---"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
foreach ($u in 'http://download.windowsupdate.com/','http://www.download.windowsupdate.com/msdownload/update/v3/static/trustedcert/enabledrootsst.cab') {
    try { $w = Invoke-WebRequest -Uri $u -Method Head -TimeoutSec 15 -UseBasicParsing; L ("OK " + $u + " " + [int]$w.StatusCode) }
    catch { L ("ERR " + $u + " " + $_.Exception.Message) }
}
L "--- done ---"
Write-Host "OK"
