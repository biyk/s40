'--- Desktop ---'
Get-ChildItem 'C:\Users\Name\Desktop' -Force | Select-Object Name,Length | Format-Table -Auto
'--- Public ---'
Get-ChildItem 'C:\Users\Public' -Force -ErrorAction SilentlyContinue | Select-Object Name,Length | Format-Table -Auto
'--- appinfo csv head ---'
if(Test-Path 'C:\Users\Name\Desktop\appinfo_games.csv'){ Get-Content 'C:\Users\Name\Desktop\appinfo_games.csv' -TotalCount 5; 'lines=' + (Get-Content 'C:\Users\Name\Desktop\appinfo_games.csv' | Measure-Object -Line).Lines }
