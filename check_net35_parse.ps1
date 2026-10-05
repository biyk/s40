$files = @("$PSScriptRoot\net35_phases.ps1","$PSScriptRoot\diag_net35.ps1","$PSScriptRoot\diag_net35b.ps1","$PSScriptRoot\diag_findnet.ps1","$PSScriptRoot\diag_net35_procs.ps1")
foreach ($f in $files) {
    $errs = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errs) | Out-Null
    if ($errs.Count -gt 0) { Write-Host ("PARSE FAIL " + $f); $errs | ForEach-Object { Write-Host ("   " + $_.Message + " @line " + $_.Extent.StartLineNumber) } }
    else { Write-Host ("PARSE OK   " + (Split-Path $f -Leaf)) }
}
$b = Get-Content "$PSScriptRoot\net35.cmd" -Raw
Write-Host ("net35.cmd bytes=" + $b.Length + " hasBackslashQuote=" + ($b.Contains('\"')))
