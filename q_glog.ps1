param([string]$Pattern='.',[int]$Tail=400)
$p='C:\Users\Name\Desktop\s40\data\steam_ui_once_log.txt'
$fs=[IO.File]::Open($p,'Open','Read','ReadWrite')
$sr=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8)
$t=$sr.ReadToEnd(); $sr.Close(); $fs.Close()
$L=$t -split "`r?`n"
Write-Output ("total lines " + $L.Count)
$L | Select-Object -Last $Tail | Where-Object { $_ -match $Pattern } | ForEach-Object { Write-Output $_ }
