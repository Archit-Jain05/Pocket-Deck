# Run by Setup.exe (elevated): the log-on task that starts Desk, as the user,
# elevated, with no prompt. Same settings as desk\install.ps1.
param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$User)
$ErrorActionPreference = 'Stop'
$action = New-ScheduledTaskAction -Execute $Exe
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $User
$principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName PocketDeck -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
