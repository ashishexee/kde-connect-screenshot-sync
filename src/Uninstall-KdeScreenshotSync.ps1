[CmdletBinding()]
param(
    [string]$TaskName = 'KDE Screenshot Sync',
    [switch]$NoShortcut
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptPath = Join-Path $PSScriptRoot 'KdeScreenshotSync.ps1'
$trayScript = Join-Path $PSScriptRoot 'KdeScreenshotSyncTray.ps1'
$trayLauncher = Join-Path $PSScriptRoot 'KdeScreenshotSyncTray.vbs'
$pauseFile = Join-Path $PSScriptRoot 'pause.flag'

$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($task) {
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
            $_.CommandLine -like "*$scriptPath*" -or
            $_.CommandLine -like "*$trayScript*"
        )) -or
        ($_.Name -eq 'wscript.exe' -and $_.CommandLine -like "*$trayLauncher*")
    }
foreach ($process in $oldProcesses) {
    Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
}

if (Test-Path -LiteralPath $pauseFile) {
    Remove-Item -LiteralPath $pauseFile -Force -ErrorAction SilentlyContinue
}

$startMenu = [Environment]::GetFolderPath('Programs')
if (-not $NoShortcut -and $startMenu) {
    $shortcutPath = Join-Path $startMenu 'KDE Screenshot Sync.lnk'
    if (Test-Path -LiteralPath $shortcutPath) {
        Remove-Item -LiteralPath $shortcutPath -Force -ErrorAction SilentlyContinue
        Write-Host "Removed Start Menu shortcut: $shortcutPath"
    }
}

if ($task) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    Write-Host "Removed scheduled task '$TaskName'."
} else {
    Write-Host "Scheduled task '$TaskName' is not installed."
}

Write-Host "The app files remain at: $PSScriptRoot"
Write-Host "Delete that folder manually if you also want to remove the script, config, and logs."
