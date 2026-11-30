# Publishes Desk to %LocalAppData%\PocketDeck and starts it at every log-on,
# elevated, with no prompt. Run from an elevated PowerShell:
#   powershell -ExecutionPolicy Bypass -File desk\install.ps1
# Uninstall: schtasks /Delete /TN PocketDeck /F, then delete %LocalAppData%\PocketDeck.
$ErrorActionPreference = 'Stop'

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw 'Run this from an elevated PowerShell (Run as administrator).' }

$out = Join-Path $env:LOCALAPPDATA 'PocketDeck'
$exe = Join-Path $out 'Desk.exe'

Stop-Process -Name Desk -ErrorAction SilentlyContinue
dotnet publish (Join-Path $PSScriptRoot 'src\Desk') -c Release -r win-x64 --self-contained `
    -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:PublishReadyToRun=true -o $out
if ($LASTEXITCODE -ne 0) { throw 'dotnet publish failed.' }

# Register-ScheduledTask rather than schtasks: schtasks can't lift the
# "only on AC power" default, and this is a laptop.
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$action = New-ScheduledTaskAction -Execute $exe
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName PocketDeck -Action $action -Trigger $trigger -Principal $principal `
    -Settings $settings -Force | Out-Null

Start-ScheduledTask -TaskName PocketDeck
Write-Host "Installed to $exe and started. It starts by itself at every log-on."
