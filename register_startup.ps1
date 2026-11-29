$ErrorActionPreference='Stop'
$root='C:\Users\Name\Desktop\s40'
$taskName='Steam40k-UI'
$user='DESKTOP-H6GHSTR\Name'
$script=Join-Path $root 'run_ui.ps1'
$out=Join-Path $root 'startup_registration.txt'

$action=New-ScheduledTaskAction `
  -Execute 'powershell.exe' `
  -Argument ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Rounds 5000' -f $script) `
  -WorkingDirectory $root

$trigger=New-ScheduledTaskTrigger -AtLogOn -User $user
$trigger.Delay='PT30S'

$principal=New-ScheduledTaskPrincipal `
  -UserId $user `
  -LogonType Interactive `
  -RunLevel Highest

$settings=New-ScheduledTaskSettingsSet `
  -MultipleInstances IgnoreNew `
  -ExecutionTimeLimit ([TimeSpan]::Zero) `
  -StartWhenAvailable

Register-ScheduledTask `
  -TaskName $taskName `
  -Action $action `
  -Trigger $trigger `
  -Principal $principal `
  -Settings $settings `
  -Force | Out-Null

$task=Get-ScheduledTask -TaskName $taskName
$info=Get-ScheduledTaskInfo -TaskName $taskName
$errs=$null
[void][System.Management.Automation.Language.Parser]::ParseFile($script,[ref]$null,[ref]$errs)

$lines=@()
$lines += ('TASK_NAME=' + $task.TaskName)
$lines += ('STATE=' + $task.State)
$lines += ('PRINCIPAL=' + $task.Principal.UserId)
$lines += ('RUN_LEVEL=' + $task.Principal.RunLevel)
$lines += ('LOGON_TYPE=' + $task.Principal.LogonType)
$lines += ('TRIGGER_COUNT=' + @($task.Triggers).Count)
$lines += ('TRIGGER=' + (@($task.Triggers) | ForEach-Object { $_.CimClass.CimClassName } | Out-String).Trim())
$lines += ('ACTION_EXECUTE=' + ($task.Actions | ForEach-Object { $_.Execute } | Out-String).Trim())
$lines += ('ACTION_ARGUMENTS=' + ($task.Actions | ForEach-Object { $_.Arguments } | Out-String).Trim())
$lines += ('ACTION_WORKING_DIRECTORY=' + ($task.Actions | ForEach-Object { $_.WorkingDirectory } | Out-String).Trim())
$lines += ('MULTIPLE_INSTANCES=' + $task.Settings.MultipleInstances)
$lines += ('EXECUTION_TIME_LIMIT=' + $task.Settings.ExecutionTimeLimit)
$lines += ('LAST_TASK_RESULT=' + $info.LastTaskResult)
$lines += ('SCRIPT_PARSE_ERRORS=' + @($errs).Count)
$lines += ('SCRIPT=' + $script)
$lines | Out-File -FilePath $out -Encoding UTF8
