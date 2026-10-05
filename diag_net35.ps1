$ErrorActionPreference = 'Continue'
Out-File -FilePath "$PSScriptRoot\diag_net35_out.txt" -Encoding utf8 -InputObject ("" )

function Log($s) { Add-Content -Path "$PSScriptRoot\diag_net35_out.txt" -Value $s }

Set-Content -Path "$PSScriptRoot\diag_net35_out.txt" -Value "=== DIAG .NET 3.5 ==="

Log "--- suspicious processes ---"
Get-Process | Where-Object { $_.Name -match 'net|dism|TiWorker|TrustedInstaller|wusa|setup|CBS' } |
    ForEach-Object { Log ("{0,-6} {1,-25} start={2} cpu={3}" -f $_.Id, $_.Name, $_.StartTime, [math]::Round($_.CPU,1)) }

Log "--- NetFx3 state ---"
try {
    $f = Get-WindowsOptionalFeature -Online -FeatureName NetFx3 -ErrorAction Stop
    Log ("State: " + $f.State)
} catch { Log ("ERR: " + $_.Exception.Message) }

Log "--- Windows Update service ---"
Get-Service wuauserv, BITS, CryptSvc, AppIDSvc, TrustedInstaller -ErrorAction SilentlyContinue |
    ForEach-Object { Log ("{0,-20} {1,-12} {2}" -f $_.Name, $_.Status, $_.StartType) }

Log "--- WSUS / intranet policy (classic 0x800f081f cause) ---"
$paths = @(
 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate',
 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
)
foreach ($p in $paths) {
    if (Test-Path $p) {
        Log ("KEY: " + $p)
        (Get-ItemProperty $p).PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' } |
            ForEach-Object { Log ("   {0} = {1}" -f $_.Name, $_.Value) }
    } else { Log ("KEY absent: " + $p) }
}

Log "--- connectivity tests ---"
foreach ($h in 'download.windowsupdate.com','update.microsoft.com','www.google.com','store.steampowered.com') {
    $r = Test-Connection -ComputerName $h -Count 1 -Quiet -ErrorAction SilentlyContinue
    Log ("ping {0,-28} = {1}" -f $h, $r)
}
foreach ($u in 'https://download.windowsupdate.com/','https://www.google.com/') {
    try {
        $w = Invoke-WebRequest -Uri $u -Method Head -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
        Log ("http {0,-40} = {1}" -f $u, $w.StatusCode)
    } catch { Log ("http {0,-40} = ERR {1}" -f $u, $_.Exception.Message) }
}

Log "--- SxS source folder on disk ---"
$sxs = 'C:\Windows\Microsoft.NET\Framework\v3.5','C:\Windows\WinSxS'
foreach ($s in 'C:\Windows\Microsoft.NET\Framework\v3.5') { Log ($s + " exists=" + (Test-Path $s)) }
$src1 = Join-Path $env:windir 'sources\sxs'
Log ("sources\sxs exists=" + (Test-Path $src1))
if (Test-Path $src1) { Get-ChildItem $src1 | Select-Object -First 10 | ForEach-Object { Log ("   " + $_.Name) } }
Get-PSDrive -PSProvider FileSystem | ForEach-Object { Log ("drive {0}= {1}" -f $_.Name, $_.Root) }

Log "--- last CBS / DISM errors ---"
Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WindowsUpdateClient'} -MaxEvents 8 -ErrorAction SilentlyContinue |
    ForEach-Object { Log ("{0} {1}: {2}" -f $_.TimeCreated, $_.LevelDisplayName, $_.Message) }

Log "--- done ---"
Write-Host "OK - see diag_net35_out.txt"
