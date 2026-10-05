$out = "$PSScriptRoot\diag_find.txt"
$r = @()
foreach ($root in 'C:\Users\Name\Desktop','C:\Users\Name\Downloads','C:\Users\Name\AppData\Local\Temp','C:\Users\Name') {
    if (-not (Test-Path $root)) { continue }
    $r += Get-ChildItem -Path $root -Recurse -Depth 3 -Include 'dotnetfx35.exe','dotNetFx35setup.exe','NetFramework351.exe','*net*35*.exe' -File -ErrorAction SilentlyContinue |
        ForEach-Object { ($_.FullName + ' | ' + $_.Length + ' | ' + $_.LastWriteTime) }
    if ($r.Count -gt 0) { break }
}
if ($r.Count -eq 0) { $r = @('nothing found') }
Set-Content -Path $out -Value $r -Encoding ascii
Write-Host "OK"
