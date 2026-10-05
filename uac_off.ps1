$k = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
# Silent elevation for members of Administrators: no consent popup, no secure desktop.
Set-ItemProperty -Path $k -Name ConsentPromptBehaviorAdmin -Value 0 -Type DWord
Set-ItemProperty -Path $k -Name PromptOnSecureDesktop -Value 0 -Type DWord
Set-ItemProperty -Path $k -Name EnableLUA -Value 1 -Type DWord
$p = Get-ItemProperty $k
$line = ('EnableLUA=' + $p.EnableLUA + ' ConsentPromptBehaviorAdmin=' + $p.ConsentPromptBehaviorAdmin + ' PromptOnSecureDesktop=' + $p.PromptOnSecureDesktop)
$line | Out-File 'C:\Users\Public\uac_off_result.txt' -Encoding ascii
Write-Host $line
