[CmdletBinding()]
param(
    [string]$TaskName = 'KDE Screenshot Sync',
    [string]$ScriptPath,
    [switch]$NoStart,
    [switch]$NoShortcut
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ScriptPath)) {
    $ScriptPath = Join-Path $PSScriptRoot 'KdeScreenshotSync.ps1'
}

$trayScript = Join-Path $PSScriptRoot 'KdeScreenshotSyncTray.ps1'
$trayLauncher = Join-Path $PSScriptRoot 'KdeScreenshotSyncTray.vbs'
$configPath = Join-Path $PSScriptRoot 'config.json'
$configExamplePath = Join-Path $PSScriptRoot 'config.example.json'

foreach ($required in @($ScriptPath, $trayScript, $trayLauncher)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "Required file not found: $required"
    }
}

if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    if (-not (Test-Path -LiteralPath $configExamplePath -PathType Leaf)) {
        throw "Config file missing and no config.example.json found: $configExamplePath"
    }
    Copy-Item -LiteralPath $configExamplePath -Destination $configPath -Force
    Write-Host "Created config.json from config.example.json."
}

$pictures = [Environment]::GetFolderPath('MyPictures')
if ($pictures) {
    $screenshots = Join-Path $pictures 'Screenshots'
    if (-not (Test-Path -LiteralPath $screenshots)) {
        New-Item -ItemType Directory -Path $screenshots -Force | Out-Null
    }
}

Import-Module (Join-Path $PSScriptRoot 'KdeScreenshotSync.psm1') -Force
$config = Get-KdeSyncConfig -Path $configPath

$user = "$env:USERDOMAIN\$env:USERNAME"
$wscript = Join-Path $env:SystemRoot 'System32\wscript.exe'

# Stop any old task and any old watcher/tray process so the new code and config are loaded.
$existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($existingTask) {
    Write-Host "Stopping existing '$TaskName'..."
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        Start-Sleep -Milliseconds 500
        $state = (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue).State
        if ($state -ne 'Running') { break }
    }
}

$oldProcesses = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object {
        ($_.Name -eq 'powershell.exe' -and (
            $_.CommandLine -like "*$ScriptPath*" -or
            $_.CommandLine -like "*$trayScript*"
        )) -or
        ($_.Name -eq 'wscript.exe' -and $_.CommandLine -like "*$trayLauncher*")
    }
foreach ($process in $oldProcesses) {
    Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
}

if (Test-Path -LiteralPath $config.pauseFile) {
    Remove-Item -LiteralPath $config.pauseFile -Force -ErrorAction SilentlyContinue
    Write-Host "Cleared pause flag."
}

$action = New-ScheduledTaskAction `
    -Execute $wscript `
    -Argument "`"$trayLauncher`"" `
    -WorkingDirectory $PSScriptRoot

$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$trigger.Delay = 'PT30S'

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1)

$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $action `
    -Trigger $trigger `
    -Settings $settings `
    -Principal $principal `
    -Description 'Windowless tray supervisor for KDE Screenshot Sync.' `
    -Force | Out-Null

$startMenu = [Environment]::GetFolderPath('Programs')
if (-not $NoShortcut -and $startMenu) {
    $shortcutPath = Join-Path $startMenu 'KDE Screenshot Sync.lnk'
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $wscript
    $shortcut.Arguments = "`"$trayLauncher`""
    $shortcut.WorkingDirectory = $PSScriptRoot
    $shortcutIcon = @(
        (Join-Path $PSScriptRoot 'assets\icon.ico'),
        (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\icon.ico'),
        'C:\Program Files\KDE Connect\icon.ico'
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($null -ne $shortcutIcon) {
        $shortcut.IconLocation = $shortcutIcon
    }
    $shortcut.Description = 'KDE Screenshot Sync tray supervisor'
    $shortcut.Save()
    Write-Host "Start Menu shortcut: $shortcutPath"
}

Write-Host "Installed scheduled task '$TaskName' for $user."

if (-not $NoStart) {
    Start-ScheduledTask -TaskName $TaskName
    Write-Host "Started '$TaskName'."
}

Start-Sleep -Seconds 2
$task = Get-ScheduledTask -TaskName $TaskName
Write-Host "State: $($task.State)"
Write-Host "Action: $($task.Actions.Execute) $($task.Actions.Arguments)"
Write-Host "Log: $($config.logPath)"
