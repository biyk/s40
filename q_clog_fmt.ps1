param([string]$Out = '_diag_clogfmt.txt')
$p = Join-Path $env:ProgramFiles 'x86\..\..\Program Files (x86)\Steam\logs\content_log.txt'
$p = 'C:\Program Files (x86)\Steam\logs\content_log.txt'
$rows = New-Object System.Collections.Generic.List[string]
$fi = Get-Item $p
$rows.Add('size=' + $fi.Length + '  lastWrite=' + $fi.LastWriteTime)
$fs = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')
$sr = New-Object IO.StreamReader($fs)
$all = New-Object System.Collections.Generic.List[string]
while (-not $sr.EndOfStream) { $all.Add($sr.ReadLine()) }
$sr.Dispose(); $fs.Dispose()
$rows.Add('lines=' + $all.Count)
$rows.Add('--- first 3 ---')
for ($i = 0; $i -lt [Math]::Min(3, $all.Count); $i++) { $rows.Add('[' + $all[$i] + ']') }
$rows.Add('--- last 6 ---')
for ($i = [Math]::Max(0, $all.Count - 6); $i -lt $all.Count; $i++) { $rows.Add('[' + $all[$i] + ']') }
$rows.Add('--- longest line len ---')
$mx = 0; foreach ($l in $all) { if ($l.Length -gt $mx) { $mx = $l.Length } }
$rows.Add('maxlen=' + $mx)
[IO.File]::WriteAllLines((Join-Path $PSScriptRoot $Out), $rows, (New-Object Text.UTF8Encoding($true)))
Write-Output ('wrote ' + $Out)
