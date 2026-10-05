$out = "$PSScriptRoot\diag_d2.txt"
function L($s){ Add-Content -Path $out -Value ([Text.Encoding]::ASCII.GetString([Text.Encoding]::ASCII.GetBytes([string]$s))) }
Set-Content -Path $out -Value "=== D: SOURCES DEEP ==="

L "--- D:\ full (attributes) ---"
Get-ChildItem 'D:\' -Force -ErrorAction SilentlyContinue | ForEach-Object { L ("  [{0}] {1}  len={2}" -f $_.Attributes, $_.Name, $_.Length) }

L "--- D:\sources list ---"
if (Test-Path 'D:\sources') {
    Get-ChildItem 'D:\sources' -Force -ErrorAction SilentlyContinue | ForEach-Object { L ("  [{0}] {1}  lenMB={2}" -f $_.Attributes, $_.Name, [math]::Round($_.Length/1MB,1)) }
} else { L "  no D:\sources" }

L "--- D:\sources\sxs explicit test + list ---"
L ("  Test-Path sxs (literal) = " + (Test-Path -LiteralPath 'D:\sources\sxs'))
if (Test-Path -LiteralPath 'D:\sources\sxs') {
    $c = Get-ChildItem -LiteralPath 'D:\sources\sxs' -Force -Recurse -ErrorAction SilentlyContinue
    L ("  sxs item count = " + $c.Count)
    $c | Select-Object -First 60 | ForEach-Object { L ("   " + $_.FullName) }
} else {
    L "  SXS ABSENT. Will need to extract from install.esd/wim instead."
}

L "--- drive mount source (Win32_CDROMDrive / volume) ---"
Get-CimInstance Win32_CDROMDrive -ErrorAction SilentlyContinue | ForEach-Object { L ("  cdrom " + $_.DeviceID + " media=" + $_.Drive + " vol=" + $_.VolumeName + " status=" + $_.Status) }
Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -eq 'D' } | ForEach-Object { L ("  volume D HealthStatus=" + $_.HealthStatus + " FileSystem=" + $_.FileSystem + " Label=" + $_.FileSystemType) }
L "--- done ---"
Write-Host "OK"
