# net35_phases.ps1 — install .NET Framework 3.5 on Windows 10 20H2 with broken component store.
# Run via net35.cmd (it self-elevates). Phases: kill / check / repair / activate / iso
param([Parameter(Mandatory=$true)][string]$Phase)

$Log = Join-Path $PSScriptRoot 'net35_log.txt'
function Say($m) {
    $line = ((Get-Date).ToString('HH:mm:ss') + '  ' + $m)
    Write-Host $line
    Add-Content -Path $Log -Value $line
}
function Run-Exe($file, $argsList) {
    Say (">> " + $file + " " + $argsList)
    $p = Start-Process -FilePath $file -ArgumentList $argsList -NoNewWindow -Wait -PassThru -RedirectStandardOutput "$PSScriptRoot\net35_last_out.txt" -RedirectStandardError "$PSScriptRoot\net35_last_err.txt"
    Get-Content "$PSScriptRoot\net35_last_out.txt" -ErrorAction SilentlyContinue | ForEach-Object { Say ("   out| " + $_) }
    Get-Content "$PSScriptRoot\net35_last_err.txt" -ErrorAction SilentlyContinue | ForEach-Object { Say ("   err| " + $_) }
    Remove-Item "$PSScriptRoot\net35_last_out.txt","$PSScriptRoot\net35_last_err.txt" -Force -ErrorAction SilentlyContinue
    Say ("   exit code = " + $p.ExitCode)
    return $p.ExitCode
}

if (-not (Test-Path 'C:\Windows\Logs\DISM')) {
    New-Item -ItemType Directory -Path 'C:\Windows\Logs\DISM' -Force | Out-Null
    Say "created missing folder C:\Windows\Logs\DISM"
}
Say ("=== PHASE: " + $Phase + " | IsAdmin=" + ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))

switch ($Phase.ToLower()) {

'kill' {
    Say "killing hung installer processes (they block CBS/DISM sessions)"
    $names = 'dotnetfx35','DotNetFx35Client','dotNetFx35setup','NetFramework351'
    Get-Process -Name $names -ErrorAction SilentlyContinue | ForEach-Object {
        Say ("kill PID=" + $_.Id + " " + $_.Name)
        Stop-Process -Id $_.Id -Force
    }
    Start-Sleep -Seconds 3
    $left = Get-Process -Name $names -ErrorAction SilentlyContinue
    if ($left) { Say "STILL ALIVE:"; $left | ForEach-Object { Say ("  PID=" + $_.Id + " " + $_.Name) } }
    else { Say "installers cleaned" }
    Get-Process -Name 'TiWorker','TrustedInstaller' -ErrorAction SilentlyContinue | ForEach-Object { Say ("note: still running PID=" + $_.Id + " " + $_.Name + " (normal system service)") }
    Say "done. Now run PHASE 2 = check"
}

'check' {
    Run-Exe 'dism.exe' '/online /Get-CurrentEdition /English' | Out-Null
    Run-Exe 'dism.exe' '/online /Cleanup-Image /AnalyzeComponentStore /English' | Out-Null
    Say "if analyze/scan showed corruption -> run PHASE 3 = repair"
}

'repair' {
    Say "this downloads replacement components from Windows Update over HTTP (CDN reachable, verified)"
    $c = Run-Exe 'dism.exe' '/online /Cleanup-Image /RestoreHealth /English'
    if ($c -ne 0) {
        Say "RestoreHealth failed, retrying with explicit WU source"
        $c = Run-Exe 'dism.exe' '/online /Cleanup-Image /RestoreHealth /Source:wu /LimitAccess /English'
    }
    Run-Exe 'dism.exe' '/online /Cleanup-Image /ScanHealth /English' | Out-Null
    if ($c -eq 0) { Say "store repaired -> run PHASE 4 = activate" }
    else { Say "repair FAILED -> report codes above; fallback = Windows 10 ISO (PHASE iso)" }
}

'activate' {
    $c = Run-Exe 'dism.exe' '/online /Enable-Feature /FeatureName:NetFx3 /All /English'
    if ($c -eq 0) {
        Say ("v3.5 dir = " + (Test-Path 'C:\Windows\Microsoft.NET\Framework\v3.5'))
        Say ("v3.0 dir = " + (Test-Path 'C:\Windows\Microsoft.NET\Framework\v3.0'))
        Say "SUCCESS"
    } elseif ($c -eq 3010) {
        Say "SUCCESS (reboot required)"
    } else {
        Say ("activation failed code=" + $c + ". Read net35_log.txt codes; if 0x800f081f / 0x80073712 persists -> PHASE iso")
    }
}

'iso' {
    $hits = @('D:\sources\sxs','E:\sources\sxs','F:\sources\sxs') | Where-Object { Test-Path $_ }
    if ($hits.Count -eq 0) {
        Say "no ISO mounted. Mount a Windows 10 ISO (matching build 19042 x64 ru-RU) to any drive, then rerun this phase"
    } else {
        $src = $hits[0]
        Say ("using local source " + $src)
        $c = Run-Exe 'dism.exe' ('/online /Enable-Feature /FeatureName:NetFx3 /All /LimitAccess /Source:' + $src + ' /English')
        if ($c -eq 0 -or $c -eq 3010) { Say "SUCCESS from local source" } else { Say ("failed code=" + $c) }
    }
}

default { Say ("unknown phase: " + $Phase) }
}
Say "=== phase end ==="
Say ("full log: " + $Log)
try { Read-Host "Press ENTER to close this window" } catch { }

