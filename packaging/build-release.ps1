[CmdletBinding()]
param(
    [string]$Version = '0.1.0',
    [switch]$SkipInstaller
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($Version -notmatch '^\d+\.\d+\.\d+$') {
    throw "Version must look like 0.1.0."
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$srcDir = Join-Path $repoRoot 'src'
$assetsDir = Join-Path $repoRoot 'assets'
$docsDir = Join-Path $repoRoot 'docs'
$artifactsDir = Join-Path $repoRoot 'artifacts'
$portableDir = Join-Path $artifactsDir 'portable'
$issPath = Join-Path $PSScriptRoot 'installer\KdeConnectScreenshotSync.iss'

if (Test-Path -LiteralPath $artifactsDir) {
    Remove-Item -LiteralPath $artifactsDir -Recurse -Force
}
New-Item -ItemType Directory -Path $portableDir -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $portableDir 'assets') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $portableDir 'docs') -Force | Out-Null

Copy-Item -Path (Join-Path $srcDir '*') -Destination $portableDir -Recurse -Force
Copy-Item -LiteralPath (Join-Path $assetsDir 'icon.ico') -Destination (Join-Path $portableDir 'assets\icon.ico') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'README.md') -Destination $portableDir -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'LICENSE') -Destination $portableDir -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'CHANGELOG.md') -Destination $portableDir -Force
Copy-Item -Path (Join-Path $docsDir '*') -Destination (Join-Path $portableDir 'docs') -Recurse -Force

$installCmd = @'
@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-KdeScreenshotSync.ps1"
echo.
pause
'@
$uninstallCmd = @'
@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Uninstall-KdeScreenshotSync.ps1"
echo.
pause
'@
Set-Content -LiteralPath (Join-Path $portableDir 'Install.cmd') -Value $installCmd -Encoding ASCII
Set-Content -LiteralPath (Join-Path $portableDir 'Uninstall.cmd') -Value $uninstallCmd -Encoding ASCII

$portableZip = Join-Path $artifactsDir "KdeConnectScreenshotSync-$Version-portable.zip"
Compress-Archive -Path (Join-Path $portableDir '*') -DestinationPath $portableZip -Force
Remove-Item -LiteralPath $portableDir -Recurse -Force
Write-Host "Built $portableZip"

$installerExe = Join-Path $artifactsDir "KdeConnectScreenshotSync-Setup-$Version.exe"
if (-not $SkipInstaller) {
    $iscc = (Get-Command iscc.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $iscc) {
        $candidates = @(
            'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
            'C:\Program Files\Inno Setup 6\ISCC.exe'
        )
        $iscc = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    }
    if (-not $iscc) {
        throw 'Inno Setup ISCC.exe not found. Install Inno Setup 6 or use -SkipInstaller to build only the portable ZIP.'
    }

    $env:APP_VERSION = $Version
    & $iscc $issPath
    if ($LASTEXITCODE -ne 0) {
        throw "Inno Setup failed with exit code $LASTEXITCODE."
    }
    if (-not (Test-Path -LiteralPath $installerExe)) {
        throw "Installer was not created: $installerExe"
    }
    Write-Host "Built $installerExe"
}

$checksumPath = Join-Path $artifactsDir 'SHA256SUMS.txt'
$files = @(Get-ChildItem -LiteralPath $artifactsDir -File | Where-Object { $_.Extension -in '.exe', '.zip' } | Sort-Object Name)
$lines = foreach ($file in $files) {
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $($file.Name)"
}
$lines | Set-Content -LiteralPath $checksumPath -Encoding ASCII
Write-Host "Built $checksumPath"
Get-ChildItem -LiteralPath $artifactsDir -File | Select-Object Name, Length | Format-Table -AutoSize
