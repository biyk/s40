# Inspect exact codepoints of the missing-exe name from steam logs + real files on disk. ASCII only.
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$logs='C:\Program Files (x86)\Steam\logs'
$lines = Select-String -Path ($logs+'\content_log.txt') -Pattern 'Failed running app 3071220' -Encoding UTF8 | Select-Object -Last 1
if(-not $lines){ $lines = Select-String -Path ($logs+'\console_log.txt') -Pattern 'LaunchApp failed with AppError_28' -Encoding UTF8 | Select-Object -Last 1 }
$line=$lines.Line
'RAW LINE: '+$line
$m=[regex]::Match($line,'"([^"]+)"')
if($m.Success){
  $path=$m.Groups[1].Value
  'WANTED PATH len='+$path.Length
  $chars = $path.ToCharArray() | ForEach-Object { ('{0}:U+{1:X4}' -f $_,[int]$_) }
  'CODEPOINTS: '+($chars -join ' ')
  'EXISTS: '+[string](Test-Path -LiteralPath $path)
}
'--- real files with codepoints ---'
$dir=Get-ChildItem 'C:\Program Files (x86)\Steam\steamapps\common' -Directory | Where-Object { $_.Name -like '10*Demo' -and $_.Name -notlike '*Kisses*' }
foreach($d in $dir){
  'DIR: '+$d.FullName
  Get-ChildItem -LiteralPath $d.FullName -Filter *.exe | ForEach-Object {
    $cps = $_.Name.ToCharArray() | ForEach-Object { 'U+{0:X4}' -f [int]$_ }
    '  EXE '+$_.Name+' ['+($cps -join ' ')+'] size='+$_.Length
  }
}
