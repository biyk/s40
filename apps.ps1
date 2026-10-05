$lc='C:\Program Files (x86)\Steam\userdata\82736092\config\localconfig.vdf'
$c=Get-Content $lc -Raw
# find the "apps" block
$i=$c.IndexOf('"apps"')
if($i -lt 0){ 'no apps block'; exit }
# print from apps block ~ 2500 chars
$snippet=$c.Substring($i,[Math]::Min(3000,$c.Length-$i))
$snippet
