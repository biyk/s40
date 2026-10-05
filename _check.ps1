$e=$null
[void][System.Management.Automation.Language.Parser]::ParseFile('C:\Users\Name\Desktop\s40\SteamOnceUI.ps1',[ref]$null,[ref]$e)
if($e.Count -eq 0){ 'PS PARSE OK' } else { $e | ForEach-Object { 'ERR line '+$_.Extent.StartLineNumber+': '+$_.Message } }
try{ $null=Get-Content 'C:\Users\Name\Desktop\s40\steam_config.json' -Raw -Encoding UTF8 | ConvertFrom-Json; 'JSON OK' } catch { 'JSON ERR: '+$_.Exception.Message }
$e2=$null
[void][System.Management.Automation.Language.Parser]::ParseFile('C:\Users\Name\Desktop\s40\run_ui.ps1',[ref]$null,[ref]$e2)
if($e2.Count -eq 0){ 'RUN_UI PARSE OK' } else { $e2 | ForEach-Object { 'RUN_UI ERR line '+$_.Extent.StartLineNumber+': '+$_.Message } }
