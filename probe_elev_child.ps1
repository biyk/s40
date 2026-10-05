# Child of probe_elev.ps1 - writes its own elevation status, then exits.
# Integrity level is read from `whoami /groups /fo csv` (SID S-1-16-*): locale-proof, unlike
# the token Groups collection which does not always expose the mandatory-label SID.
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
$p=New-Object Security.Principal.WindowsPrincipal($id)
$sids=((whoami /groups /fo csv /nh) -join "`n")
$il='unknown'
if($sids -match 'S-1-16-16384'){ $il='System' }
elseif($sids -match 'S-1-16-12288'){ $il='High (elevated)' }
elseif($sids -match 'S-1-16-8192'){ $il='Medium (normal)' }
elseif($sids -match 'S-1-16-4096'){ $il='Low' }
'admin='+$p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)+' IL='+$il+' user='+$id.Name | Set-Content (Join-Path $PSScriptRoot 'data\elev_child.txt') -Encoding UTF8
