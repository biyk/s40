# Diagnostic: integrity level of THIS process and whether SILENT elevation is available.
# The «Компоненты Windows» dialog is owned by an elevated system process (Fondue); synthetic
# input (SetCursorPos+mouse_event) from a Medium-IL process is dropped by UIPI - that is why the
# "Пропустить установку" click did nothing. Fix = run the automation elevated, hence this check.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File probe_elev.ps1
$ErrorActionPreference='Stop'
$out=Join-Path $PSScriptRoot 'data\elev.txt'
function IlText{
  $id=[Security.Principal.WindowsIdentity]::GetCurrent()
  $p=New-Object Security.Principal.WindowsPrincipal($id)
  $admin=$p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  # уровень целостности читаем из whoami (SID S-1-16-*): локаленезависимо и надёжнее token.Groups
  $sids=((whoami /groups /fo csv /nh) -join "`n")
  $il='unknown'
  if($sids -match 'S-1-16-16384'){ $il='System' }
  elseif($sids -match 'S-1-16-12288'){ $il='High (elevated)' }
  elseif($sids -match 'S-1-16-8192'){ $il='Medium (normal)' }
  elseif($sids -match 'S-1-16-4096'){ $il='Low' }
  $deny= if($sids -match 'S-1-5-32-544.*(deny|запрет)'){' Admins=deny-only'}else{''}
  return ('admin='+$admin+' IL='+$il+$deny)
}
$lines=@()
$lines += ('parent  : '+((IlText)))
$lines += ('ConsentPromptBehaviorAdmin=' + ((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue).ConsentPromptBehaviorAdmin) + ' PromptOnSecureDesktop=' + ((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue).PromptOnSecureDesktop) + ' EnableLUA=' + ((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue).EnableLUA))
$child=Join-Path $PSScriptRoot 'probe_elev_child.ps1'
$marker=Join-Path $PSScriptRoot 'data\elev_child.txt'
if(Test-Path $marker){ Remove-Item $marker -Force }
try{
  Start-Process powershell -Verb RunAs -Wait -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',$child)
  if(Test-Path $marker){ $lines += ('child   : '+((Get-Content $marker -Raw -Encoding UTF8).Trim())) }
  else { $lines += 'child   : НЕ ЗАПУСТИЛСЯ (повышение не сработало молча)' }
}catch{
  $lines += ('child   : ИСКЛЮЧЕНИЕ при повышении: '+$_.Exception.Message)
}
$lines | Set-Content $out -Encoding UTF8
$lines | ForEach-Object { Write-Host $_ }
