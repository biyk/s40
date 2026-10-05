$paths=@(
 'C:\Users\Name\AppData\Local\Steam',
 'C:\Users\Name\AppData\Roaming\Steam',
 'C:\Users\Name\AppData\Local\CEF',
 'C:\Users\Name\Documents\My Games\Steam'
)
foreach($p in $paths){
 "=== $p exists=" + (Test-Path $p) + " ==="
 if(Test-Path $p){ Get-ChildItem $p -Force -ErrorAction SilentlyContinue | Select-Object Length,Name | Format-Table -Auto | Out-String -Width 160 }
}
"=== search Steam tree for token/cookie/login db (limited) ==="
Get-ChildItem 'C:\Program Files (x86)\Steam\config' -Force -ErrorAction SilentlyContinue | Select-Object Length,Name | Format-Table -Auto | Out-String -Width 160
"=== userdata 82736092/config ==="
Get-ChildItem 'C:\Program Files (x86)\Steam\userdata\82736092' -Force -Recurse -ErrorAction SilentlyContinue | Select-Object -First 30 FullName,Length | Format-Table -Auto | Out-String -Width 200
