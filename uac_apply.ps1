Write-Host 'Requesting elevation ONE more time - click "Yes" on the UAC prompt that appears...'
$argl = '-NoProfile','-ExecutionPolicy','Bypass','-File','C:\Users\Name\Desktop\s40\uac_off.ps1'
Start-Process powershell -Verb RunAs -ArgumentList $argl -Wait
if (Test-Path 'C:\Users\Public\uac_off_result.txt') {
  Write-Host 'RESULT from elevated run:'
  Get-Content 'C:\Users\Public\uac_off_result.txt'
} else {
  Write-Host 'No result file - elevation was declined or failed.'
}
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
$p = Get-ItemProperty $k
Write-Host ('VERIFY EnableLUA=' + $p.EnableLUA + ' ConsentPromptBehaviorAdmin=' + $p.ConsentPromptBehaviorAdmin + ' PromptOnSecureDesktop=' + $p.PromptOnSecureDesktop)
