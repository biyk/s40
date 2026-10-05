$out = "$PSScriptRoot\diag_d.txt"
function L($s){ Add-Content -Path $out -Value ([Text.Encoding]::ASCII.GetString([Text.Encoding]::ASCII.GetBytes([string]$s))) }
Set-Content -Path $out -Value "=== CHECK D: ==="

L "--- disk D: info ---"
$d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='D:'" -ErrorAction SilentlyContinue
if ($d) { L ("D: DriveType=" + $d.DriveType + " FileSystem=" + $d.FileSystem + " VolumeName=" + $d.VolumeName + " SizeGB=" + [math]::Round($d.Size/1GB,1) + " FreeGB=" + [math]::Round($d.FreeSpace/1GB,1)) }
else { L "D: not present" }

L "--- D: root ---"
if (Test-Path 'D:\') {
    Get-ChildItem 'D:\' -Force -ErrorAction SilentlyContinue | ForEach-Object { L ("  " + $_.Name) }
} else { L "  cannot access D:\" }

L "--- key install files ---"
foreach ($f in 'D:\setup.exe','D:\sources','D:\sources\sxs','D:\sources\install.wim','D:\sources\install.esd','D:\sources\install.swm') {
    L ($f + " exists=" + (Test-Path $f))
}

L "--- sxs folder content (NetFx3 payload) ---"
if (Test-Path 'D:\sources\sxs') {
    $all = Get-ChildItem 'D:\sources\sxs' -Force -ErrorAction SilentlyContinue
    L ("  total items = " + $all.Count)
    $net = $all | Where-Object { $_.Name -match 'netfx|NetFx|windowsbasemedia' }
    L ("  netfx-matched = " + $net.Count)
    $net | Select-Object -First 40 | ForEach-Object { L ("   " + $_.Name) }
    $om = $all | Where-Object { $_.Name -match 'OnDemand|OC' }
    L ("  OnDemand/OC-matched = " + $om.Count)
    $om | Select-Object -First 20 | ForEach-Object { L ("   " + $_.Name) }
} else { L "  D:\sources\sxs MISSING" }

L "--- OS edition match check ---"
$cv = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion')
L ("online: " + $cv.ProductName + " DisplayVersion=" + $cv.DisplayVersion + " Build=" + $cv.CurrentBuildNumber + " UBR=" + $cv.UBR)
if (Test-Path 'D:\sources\sxs\microsoft-windows-netfx3-ondemand-package.cab') { L "  FOUND netfx3 ondemand cab" }
L "--- done ---"
Write-Host "OK"
