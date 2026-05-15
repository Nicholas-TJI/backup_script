$scriptPath = Join-Path $PSScriptRoot 'pull-network-files.ps1'

$action = New-ScheduledTaskAction `
    -Execute 'powershell.exe' `
    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scriptPath`""

$triggers = @(
    New-ScheduledTaskTrigger -Daily -At 8:00AM
    New-ScheduledTaskTrigger -Daily -At 12:00PM
    New-ScheduledTaskTrigger -Daily -At 3:30PM
)

$settings = New-ScheduledTaskSettingsSet `
    -StartWhenAvailable `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries

Register-ScheduledTask `
    -TaskName 'PullNetworkFiles' `
    -Action $action `
    -Trigger $triggers `
    -Settings $settings `
    -Description 'Pulls files from the network share three times a day.'
