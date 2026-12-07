[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$ScreenshotDir,
    [datetime]$Since,
    [switch]$Once,
    [switch]$DryRun,
    [string]$MutexName = 'Local\KdeScreenshotSync'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $PSScriptRoot 'config.json'
}

Import-Module (Join-Path $PSScriptRoot 'KdeScreenshotSync.psm1') -Force

$config = Get-KdeSyncConfig -Path $ConfigPath

if ($PSBoundParameters.ContainsKey('ScreenshotDir') -and -not [string]::IsNullOrWhiteSpace($ScreenshotDir)) {
    if (-not (Test-Path -LiteralPath $ScreenshotDir -PathType Container)) {
        throw "Screenshot directory not found: $ScreenshotDir"
    }
    $config.screenshotDir = $ScreenshotDir
}

if (-not $PSBoundParameters.ContainsKey('Since')) {
    $Since = Get-Date
}

$mutex = New-Object System.Threading.Mutex($false, $MutexName)
$acquired = $false

try {
    try {
        $acquired = $mutex.WaitOne(0)
    } catch [System.Threading.AbandonedMutexException] {
        $acquired = $true
    }

    if (-not $acquired) {
        Write-Host 'KDE Screenshot Sync is already running in this session.'
        return
    }

    Write-KdeSyncLog `
        -Path $config.logPath `
        -Message "Started. ScreenshotDir=$($config.screenshotDir) Selection=$($config.deviceSelectionPath)" `
        -MaxBytes $config.logMaxBytes

    Write-Host "KDE Screenshot Sync started. ScreenshotDir=$($config.screenshotDir)"

    try {
        Start-KdeSyncWatcher -Config $config -Since $Since -Once:$Once -DryRun:$DryRun
    } finally {
        Write-KdeSyncLog -Path $config.logPath -Message 'Stopped.' -MaxBytes $config.logMaxBytes
    }
} finally {
    if ($acquired) {
        $mutex.ReleaseMutex()
    }
    $mutex.Dispose()
}
