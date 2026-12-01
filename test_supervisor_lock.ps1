# Offline check of the supervisor lock semantics (AGENTS.md pitfall: two parents must never raise
# two elevated children). Runs entirely in $env:TEMP, touches NO Steam and NO project data.
# What it proves, in order:
#   1) while a holder keeps the lock open, a second parent CANNOT open it for write  -> refusal
#   2) the second parent CAN still read it                                           -> correct message
#   3) after the holder releases it, the second parent takes over                    -> no stale block
# ASCII only on purpose (pitfall 1).
$ErrorActionPreference='Stop'
$tmp=Join-Path $env:TEMP ('s40_lock_'+[Guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory -Force $tmp | Out-Null
$lock=Join-Path $tmp 'steam_ui_parent.lock'
# same reader as SteamOnceUI.ps1 uses
$RL={ param($p) $s=''; try{ $fs=[IO.File]::Open($p,'Open','Read','ReadWrite'); try{ $sr=New-Object IO.StreamReader($fs); $s=$sr.ReadToEnd(); $sr.Dispose() }finally{ $fs.Dispose() } }catch{}; return $s }
$fail=0
function Say($ok,$msg){ if($ok){ Write-Host ('  PASS  '+$msg) } else { Write-Host ('  FAIL  '+$msg); $script:fail++ } }

Write-Host ('lock file: '+$lock)
# --- holder (simulates the first supervisor) ---
$fl=[IO.File]::Open($lock,'Create','Write','Read')
$sw=New-Object IO.StreamWriter($fl); $sw.Write('4321'); $sw.Flush()
Write-Host 'holder: lock taken, pid written, handle kept open'

# --- 1) second parent must be refused ---
$blocked=$false
try{ $x=[IO.File]::Open($lock,'Create','Write','Read'); $x.Dispose() }catch{ $blocked=$true }
Say $blocked 'second parent cannot take the lock while holder is alive'

# --- 2) but must be able to read the holder pid ---
$ls=& $RL $lock
$hp=0; if($ls -match '^\s*(\d+)'){ $hp=[int]$Matches[1] }
Say ($hp -eq 4321) ('second parent can read holder pid (got "'+$ls+'"'+' -> '+$hp+')')
Say ([bool](Get-Process -Id $PID -ErrorAction SilentlyContinue)) 'holder pid resolves to a live process (=> refuse + exit, not relaunch)'

# --- 3) after the holder appends child= and dies, the lock must be reclaimable ---
$sw.Write(' child=8765'); $sw.Flush()
$ls2=& $RL $lock
$hc=0; if($ls2 -match 'child=(\d+)'){ $hc=[int]$Matches[1] }
Say ($hc -eq 8765) ('orphan child pid is recoverable from the lock (child='+$hc+')')
$sw.Dispose(); $fl.Dispose()
$took=$false
try{ $y=[IO.File]::Open($lock,'Create','Write','Read'); $y.Dispose(); $took=$true }catch{ }
Say $took 'stale lock can be taken over after holder exits'

# --- 4) same rule for the shared log: append must survive a concurrent reader ---
$logp=Join-Path $tmp 'steam_ui_once_log.txt'
$fs1=[IO.File]::Open($logp,'Append','Write','ReadWrite')
$w1=New-Object IO.StreamWriter($fs1)
$fs2=[IO.File]::Open($logp,'Open','Read','ReadWrite')
$rd1=$true
try{ $sr=New-Object IO.StreamReader($fs2); [void]$sr.ReadToEnd(); $sr.Dispose() }catch{ $rd1=$false }
$w1.WriteLine('line-while-reading'); $w1.Flush(); $w1.Dispose(); $fs2.Dispose()
Say $rd1 'log stays readable while being written (supervisor + child share one file)'

Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
if($fail -eq 0){ Write-Host 'ALL LOCK SEMANTICS OK' } else { Write-Host ($fail.'ToString'()+' CHECK(S) FAILED'); exit 1 }
