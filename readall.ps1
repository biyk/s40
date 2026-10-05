$files = 'who.txt','session.txt','session2.txt','s1probe.txt','s1c.txt','s1b.txt','uia.txt','probe.txt','verify.txt','pkg.txt','install.txt','diag.txt','diag3.txt','marker.txt','pow.txt','pyenv.txt','sz.txt','steam_agent_log.txt'
foreach($f in $files){
  $p = 'C:\Users\Public\' + $f
  '================ ' + $f + ' ================'
  if(Test-Path $p){ Get-Content $p -TotalCount 40 } else { '(missing)' }
}
