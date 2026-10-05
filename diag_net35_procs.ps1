$out = "$PSScriptRoot\diag_net35_procs.txt"
Get-CimInstance Win32_Process |
  Where-Object { $_.Name -match 'dotnetfx|DotNetFx|setup\.exe|TiWorker|TrustedInstaller|Steam' } |
  ForEach-Object { ($_.ProcessId.ToString() + ' | ' + $_.Name + ' | ' + $_.ExecutablePath + ' | ' + $_.CommandLine) } |
  Set-Content -Path $out -Encoding ascii
Write-Host "OK"
