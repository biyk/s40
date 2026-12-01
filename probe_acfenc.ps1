# Does reading the ACF without -Encoding give a usable installdir for a Japanese-named game? ASCII only.
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$acf='C:\Program Files (x86)\Steam\steamapps\appmanifest_3071220.acf'
foreach($enc in @('Default','UTF8','Unknown')){
  $c=Get-Content $acf -Raw -Encoding $enc
  $inst=[regex]::Match($c,'"installdir"\s+"([^"]*)"').Groups[1].Value
  $dir='C:\Program Files (x86)\Steam\steamapps\common\'+$inst
  $cps=($inst.ToCharArray() | ForEach-Object { 'U+{0:X4}' -f [int]$_ }) -join ' '
  ('ENC='+$enc+' | exists='+[bool](Test-Path -LiteralPath $dir)+' | name='+$cps)
}
$b=[System.IO.File]::ReadAllBytes($acf)
('ACF first bytes: '+($b[0..3] | ForEach-Object { '0x{0:X2}' -f $_ }) -join ' ')
