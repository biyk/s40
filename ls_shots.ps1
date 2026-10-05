# ls_shots.ps1 (ASCII only) - newest screenshots, so the operator and the agent look at the same files.
param([int]$First=15,[string]$Dir='C:\Users\Name\Desktop\s40\data\shots')
Get-ChildItem $Dir -Filter '*.png' | Sort-Object LastWriteTime -Descending | Select-Object -First $First | ForEach-Object {
  Write-Host ($_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')+'  '+('{0,9}' -f $_.Length)+'  '+$_.FullName)
}
