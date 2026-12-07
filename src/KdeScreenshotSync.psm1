Set-StrictMode -Version Latest

function Expand-KdeSyncPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $Path
    }
    return [Environment]::ExpandEnvironmentVariables($Path)
}

function Get-KdeSyncConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Config error: config file not found: $Path"
    }

    $configPath = (Resolve-Path -LiteralPath $Path).Path
    $configDir = Split-Path -Parent $configPath
    $raw = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $defaults = [ordered]@{
        deviceIds               = @()
        allowAllDevices         = $false
        extensions              = @('.png', '.jpg', '.jpeg')
        pollMilliseconds        = 2000
        fileReadyTimeoutSeconds = 20
        stableChecks            = 2
        checkIntervalMs         = 500
        retryCount              = 2
        retryDelaySeconds       = 3
        logPath                 = (Join-Path $configDir 'sync.log')
        pauseFile               = (Join-Path $configDir 'pause.flag')
        deviceSelectionPath     = (Join-Path $configDir 'selected-devices.json')
        logMaxBytes             = 2097152
    }

    foreach ($key in $defaults.Keys) {
        $property = $raw.PSObject.Properties[$key]
        if ($null -eq $property -or $null -eq $raw.$key) {
            $raw | Add-Member -NotePropertyName $key -NotePropertyValue $defaults[$key] -Force
        }
    }

    $raw.kdeconnectCli = Expand-KdeSyncPath ([string]$raw.kdeconnectCli)
    $raw.screenshotDir = Expand-KdeSyncPath ([string]$raw.screenshotDir)
    $raw.logPath = Expand-KdeSyncPath ([string]$raw.logPath)
    $raw.pauseFile = Expand-KdeSyncPath ([string]$raw.pauseFile)
    $raw.deviceSelectionPath = Expand-KdeSyncPath ([string]$raw.deviceSelectionPath)

    if ([string]::IsNullOrWhiteSpace([string]$raw.kdeconnectCli)) {
        throw 'Config error: kdeconnectCli is required.'
    }
    if (-not (Test-Path -LiteralPath $raw.kdeconnectCli -PathType Leaf)) {
        throw "Config error: kdeconnectCli not found: $($raw.kdeconnectCli)"
    }
    if ([string]::IsNullOrWhiteSpace([string]$raw.screenshotDir)) {
        throw 'Config error: screenshotDir is required.'
    }
    if (-not (Test-Path -LiteralPath $raw.screenshotDir -PathType Container)) {
        throw "Config error: screenshotDir not found: $($raw.screenshotDir)"
    }

    $normalizedExtensions = @()
    foreach ($extension in @($raw.extensions)) {
        $value = ([string]$extension).Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($value)) { continue }
        if (-not $value.StartsWith('.')) { $value = ".$value" }
        $normalizedExtensions += $value
    }
    $raw.extensions = @($normalizedExtensions | Select-Object -Unique)
    if ($raw.extensions.Count -eq 0) {
        throw 'Config error: extensions must contain at least one extension.'
    }

    if ($raw.allowAllDevices -isnot [bool]) {
        throw 'Config error: allowAllDevices must be true or false.'
    }
    $raw.allowAllDevices = [bool]$raw.allowAllDevices

    $raw.pollMilliseconds = [int]$raw.pollMilliseconds
    $raw.fileReadyTimeoutSeconds = [int]$raw.fileReadyTimeoutSeconds
    $raw.stableChecks = [int]$raw.stableChecks
    $raw.checkIntervalMs = [int]$raw.checkIntervalMs
    $raw.retryCount = [int]$raw.retryCount
    $raw.retryDelaySeconds = [int]$raw.retryDelaySeconds
    $raw.logMaxBytes = [long]$raw.logMaxBytes
    $raw.deviceIds = @(
        $raw.deviceIds |
            ForEach-Object { ([string]$_).Trim() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Select-Object -Unique
    )

    foreach ($deviceId in $raw.deviceIds) {
        if ($deviceId -notmatch '^[A-Za-z0-9_-]{32,38}$') {
            throw "Config error: invalid deviceIds entry: $deviceId"
        }
    }
    if ([string]::IsNullOrWhiteSpace([string]$raw.logPath)) {
        throw 'Config error: logPath is required.'
    }
    if ([string]::IsNullOrWhiteSpace([string]$raw.pauseFile)) {
        throw 'Config error: pauseFile is required.'
    }
    if ([string]::IsNullOrWhiteSpace([string]$raw.deviceSelectionPath)) {
        throw 'Config error: deviceSelectionPath is required.'
    }

    $selectionDir = Split-Path -Parent $raw.deviceSelectionPath
    if ($selectionDir -and -not (Test-Path -LiteralPath $selectionDir)) {
        New-Item -ItemType Directory -Path $selectionDir -Force | Out-Null
    }

    if ($raw.pollMilliseconds -lt 100) { throw 'Config error: pollMilliseconds must be at least 100.' }
    if ($raw.fileReadyTimeoutSeconds -lt 1) { throw 'Config error: fileReadyTimeoutSeconds must be at least 1.' }
    if ($raw.stableChecks -lt 1) { throw 'Config error: stableChecks must be at least 1.' }
    if ($raw.checkIntervalMs -lt 1) { throw 'Config error: checkIntervalMs must be at least 1.' }
    if ($raw.retryCount -lt 0) { throw 'Config error: retryCount must be zero or greater.' }
    if ($raw.retryDelaySeconds -lt 0) { throw 'Config error: retryDelaySeconds must be zero or greater.' }
    if ($raw.logMaxBytes -lt 1) { throw 'Config error: logMaxBytes must be at least 1.' }

    $logDir = Split-Path -Parent $raw.logPath
    if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }

    return $raw
}

function Write-KdeSyncLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [string]$Message,
        [long]$MaxBytes = 2097152
    )

    $logDir = Split-Path -Parent $Path
    if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }

    if ((Test-Path -LiteralPath $Path) -and $MaxBytes -gt 0) {
        $currentSize = (Get-Item -LiteralPath $Path).Length
        if ($currentSize -gt $MaxBytes) {
            Move-Item -LiteralPath $Path -Destination "$Path.old" -Force
        }
    }

    $line = '{0:yyyy-MM-dd HH:mm:ss.fff} {1}' -f (Get-Date), $Message
    Add-Content -LiteralPath $Path -Value $line -Encoding UTF8
}

function Get-KdeSyncFileSignature {
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.FileInfo]$File
    )

    return "$($File.FullName)|$($File.LastWriteTimeUtc.Ticks)|$($File.Length)"
}

function Get-KdeSyncNewFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory,
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [Parameter(Mandatory = $true)]
        [string[]]$Extensions,
        [hashtable]$Processed = @{}
    )

    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        throw "Screenshot directory not found: $Directory"
    }
    if ($null -eq $Processed) { $Processed = @{} }

    $allowedExtensions = @{}
    foreach ($extension in $Extensions) {
        $allowedExtensions[([string]$extension).ToLowerInvariant()] = $true
    }

    $files = Get-ChildItem -LiteralPath $Directory -File -ErrorAction Stop |
        Where-Object {
            $allowedExtensions.ContainsKey($_.Extension.ToLowerInvariant()) -and
            $_.LastWriteTime -gt $Since
        }

    foreach ($file in $files) {
        $signature = Get-KdeSyncFileSignature -File $file
        if (-not $Processed.ContainsKey($signature)) {
            $file
        }
    }
}

function Wait-KdeSyncFileReady {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [int]$TimeoutSeconds = 20,
        [int]$StableChecks = 2,
        [int]$CheckIntervalMs = 500
    )

    $deadline = (Get-Date).AddSeconds([Math]::Max(1, $TimeoutSeconds))
    $lastLength = -1
    $stableCount = 0

    while ((Get-Date) -lt $deadline) {
        try {
            $item = Get-Item -LiteralPath $Path -ErrorAction Stop
            if ($item.Length -gt 0) {
                $stream = [System.IO.File]::Open(
                    $Path,
                    [System.IO.FileMode]::Open,
                    [System.IO.FileAccess]::Read,
                    [System.IO.FileShare]::ReadWrite
                )
                $stream.Close()

                if ($item.Length -eq $lastLength) {
                    $stableCount++
                } else {
                    $stableCount = 0
                    $lastLength = $item.Length
                }

                if ($stableCount -ge $StableChecks) {
                    return $true
                }
            } else {
                $stableCount = 0
                $lastLength = 0
            }
        } catch {
            $stableCount = 0
        }

        Start-Sleep -Milliseconds ([Math]::Max(1, $CheckIntervalMs))
    }

    return $false
}

function Lock-KdeSyncFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [int]$TimeoutSeconds = 20,
        [int]$StableChecks = 2,
        [int]$CheckIntervalMs = 500
    )

    $deadline = (Get-Date).AddSeconds([Math]::Max(1, $TimeoutSeconds))
    $lastLength = -1
    $stableCount = 0

    while ((Get-Date) -lt $deadline) {
        $stream = $null
        try {
            # FileShare.Read denies new writers while this handle is held.
            # Existing writers can still finish; the stability checks catch growth.
            $stream = [System.IO.File]::Open(
                $Path,
                [System.IO.FileMode]::Open,
                [System.IO.FileAccess]::Read,
                [System.IO.FileShare]::Read
            )
            $item = Get-Item -LiteralPath $Path -ErrorAction Stop

            if ($item.Length -gt 0) {
                if ($item.Length -eq $lastLength) {
                    $stableCount++
                } else {
                    $stableCount = 0
                    $lastLength = $item.Length
                }

                if ($stableCount -ge $StableChecks) {
                    $result = [pscustomobject]@{
                        Stream = $stream
                        File   = $item
                    }
                    $stream = $null
                    return $result
                }
            } else {
                $stableCount = 0
                $lastLength = 0
            }
        } catch {
            $stableCount = 0
        } finally {
            if ($null -ne $stream) {
                $stream.Dispose()
            }
        }

        Start-Sleep -Milliseconds ([Math]::Max(1, $CheckIntervalMs))
    }

    return $null
}

function Test-KdeSyncPaused {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$PauseFile
    )

    return (Test-Path -LiteralPath $PauseFile)
}

function Invoke-KdeSyncCli {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [string[]]$Arguments = @()
    )

    $oldPreference = $ErrorActionPreference
    try {
        # Native Qt warnings on stderr are harmless. Capture them as data instead
        # of letting a caller's Stop preference turn them into a terminating error.
        $ErrorActionPreference = 'Continue'
        $output = & $FilePath @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $oldPreference
    }

    if ($null -eq $exitCode) { $exitCode = 1 }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output   = @($output | ForEach-Object { [string]$_ })
    }
}

function Get-KdeSyncDeviceIds {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CliPath
    )

    if (-not (Test-Path -LiteralPath $CliPath -PathType Leaf)) {
        throw "kdeconnect-cli not found: $CliPath"
    }

    $cliResult = Invoke-KdeSyncCli -FilePath $CliPath -Arguments @('-a', '--id-only')
    if ($cliResult.ExitCode -ne 0) {
        throw "kdeconnect-cli exited with code $($cliResult.ExitCode)"
    }

    return @(
        $cliResult.Output |
            ForEach-Object { ([string]$_).Trim() } |
            Where-Object { $_ -match '^[A-Za-z0-9_-]{32,38}$' }
    )
}

function Get-KdeSyncTargets {
    [CmdletBinding()]
    param(
        [string[]]$Allowlist = @(),
        [string[]]$Reachable = @()
    )

    $reachableSet = @{}
    foreach ($id in @($Reachable)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$id)) {
            $reachableSet[[string]$id] = $true
        }
    }

    if ($null -eq $Allowlist -or @($Allowlist).Count -eq 0) {
        return @($Reachable | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    }

    return @($Allowlist | Where-Object { $reachableSet.ContainsKey([string]$_) })
}

function Get-KdeSyncConnectedDevices {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CliPath
    )

    if (-not (Test-Path -LiteralPath $CliPath -PathType Leaf)) {
        throw "kdeconnect-cli not found: $CliPath"
    }

    $cliResult = Invoke-KdeSyncCli -FilePath $CliPath -Arguments @('-a', '--id-name-only')
    if ($cliResult.ExitCode -ne 0) {
        throw "kdeconnect-cli exited with code $($cliResult.ExitCode)"
    }

    $devices = @()
    foreach ($line in $cliResult.Output) {
        $text = ([string]$line).Trim()
        if ($text -match '^([A-Za-z0-9_-]{32,38})\s+(.+)$') {
            $devices += [pscustomobject]@{
                Id   = $Matches[1]
                Name = $Matches[2].Trim()
            }
        }
    }

    return @($devices)
}

function Get-KdeSyncSelectionState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    $devices = @()
    foreach ($device in @($raw.devices)) {
        if ($null -eq $device -or [string]::IsNullOrWhiteSpace([string]$device.id)) {
            continue
        }
        $devices += [pscustomobject]@{
            id       = [string]$device.id
            name     = [string]$device.name
            selected = [bool]$device.selected
        }
    }

    return [pscustomobject]@{
        Devices = @($devices)
    }
}

function Save-KdeSyncSelectionState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [object[]]$Devices = @()
    )

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $payload = [ordered]@{
        devices = @(
            $Devices |
                Sort-Object id |
                ForEach-Object {
                    [ordered]@{
                        id       = [string]$_.id
                        name     = [string]$_.name
                        selected = [bool]$_.selected
                    }
                }
        )
    }

    $payload | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Update-KdeSyncSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [object[]]$ConnectedDevices = @(),
        [string[]]$SeedAllowlist = @(),
        [bool]$AllowAll = $false
    )

    $state = Get-KdeSyncSelectionState -Path $Path
    $isNewFile = $null -eq $state
    $connected = @($ConnectedDevices)
    $seed = @(
        @($SeedAllowlist) |
            ForEach-Object { [string]$_ } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Select-Object -Unique
    )

    $devices = @()
    if ($isNewFile) {
        foreach ($id in $seed) {
            $devices += [pscustomobject]@{
                id       = $id
                name     = $id
                selected = $true
            }
        }
    } else {
        $devices = @($state.Devices)
    }

    if ($isNewFile -and $devices.Count -eq 0 -and $connected.Count -eq 0) {
        return $null
    }

    $byId = @{}
    foreach ($device in $devices) {
        $byId[$device.id] = $device
    }

    $changed = $isNewFile
    foreach ($device in $connected) {
        $id = [string]$device.Id
        $name = [string]$device.Name
        if ([string]::IsNullOrWhiteSpace($id)) { continue }

        if ($byId.ContainsKey($id)) {
            if (-not [string]::IsNullOrWhiteSpace($name) -and $byId[$id].name -ne $name) {
                $byId[$id].name = $name
                $changed = $true
            }
        } else {
            $selected = $true
            if ($isNewFile) {
                if ($AllowAll) {
                    $selected = $true
                } elseif ($seed.Count -gt 0) {
                    $selected = ($seed -contains $id)
                } else {
                    $selected = $true
                }
            }
            $newDevice = [pscustomobject]@{
                id       = $id
                name     = $name
                selected = $selected
            }
            $devices += $newDevice
            $byId[$id] = $newDevice
            $changed = $true
        }
    }

    if ($changed) {
        Save-KdeSyncSelectionState -Path $Path -Devices @($devices)
    }

    return [pscustomobject]@{
        Devices = @($devices)
    }
}

function Get-KdeSyncSelectedDeviceIds {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [string[]]$Reachable = @()
    )

    $state = Get-KdeSyncSelectionState -Path $Path
    if ($null -eq $state) {
        return $null
    }

    $reachableSet = @{}
    foreach ($id in @($Reachable)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$id)) {
            $reachableSet[[string]$id] = $true
        }
    }

    return @(
        $state.Devices |
            Where-Object { $_.selected -and $reachableSet.ContainsKey($_.id) } |
            ForEach-Object { $_.id }
    )
}

function Add-KdeSyncNewDevicesToSelection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [string[]]$DeviceIds = @()
    )

    $state = Get-KdeSyncSelectionState -Path $Path
    if ($null -eq $state) {
        return $null
    }

    $devices = @($state.Devices)
    $byId = @{}
    foreach ($device in $devices) {
        $byId[$device.id] = $device
    }

    $changed = $false
    foreach ($deviceId in @($DeviceIds)) {
        $id = [string]$deviceId
        if ([string]::IsNullOrWhiteSpace($id)) { continue }
        if (-not $byId.ContainsKey($id)) {
            $newDevice = [pscustomobject]@{
                id       = $id
                name     = $id
                selected = $true
            }
            $devices += $newDevice
            $byId[$id] = $newDevice
            $changed = $true
        }
    }

    if ($changed) {
        Save-KdeSyncSelectionState -Path $Path -Devices @($devices)
    }

    return [pscustomobject]@{
        Devices = @($devices)
    }
}

function Send-KdeSyncFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CliPath,
        [Parameter(Mandatory = $true)]
        [string]$DeviceId,
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [int]$RetryCount = 2,
        [int]$RetryDelaySeconds = 3,
        [string]$PauseFile = ''
    )

    if (-not (Test-Path -LiteralPath $CliPath -PathType Leaf)) {
        throw "kdeconnect-cli not found: $CliPath"
    }

    $attempts = 0
    $lastOutput = ''

    for ($attempt = 1; $attempt -le ($RetryCount + 1); $attempt++) {
        if (-not [string]::IsNullOrWhiteSpace($PauseFile) -and (Test-KdeSyncPaused -PauseFile $PauseFile)) {
            return [pscustomobject]@{
                DeviceId = $DeviceId
                Queued   = $false
                Paused   = $true
                Attempts = $attempts
                Output   = 'Paused'
            }
        }

        $attempts = $attempt
        $cliResult = Invoke-KdeSyncCli -FilePath $CliPath -Arguments @('-d', $DeviceId, '--share', $FilePath)
        $exitCode = $cliResult.ExitCode
        $lastOutput = ($cliResult.Output -join "`n").Trim()

        if ($exitCode -eq 0 -and $lastOutput -match 'Shared\s') {
            return [pscustomobject]@{
                DeviceId = $DeviceId
                Queued   = $true
                Paused   = $false
                Attempts = $attempt
                Output   = $lastOutput
            }
        }

        if ($attempt -le $RetryCount -and $RetryDelaySeconds -gt 0) {
            Start-Sleep -Seconds $RetryDelaySeconds
        }
    }

    return [pscustomobject]@{
        DeviceId = $DeviceId
        Queued   = $false
        Paused   = $false
        Attempts = $attempts
        Output   = $lastOutput
    }
}

function Invoke-KdeSyncCycle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Config,
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [hashtable]$Processed = @{},
        [switch]$DryRun
    )

    $result = [pscustomobject]@{
        Files   = @()
        Queued  = 0
        Failed  = 0
        Skipped = 0
    }

    if ($null -eq $Processed) { $Processed = @{} }

    if (Test-KdeSyncPaused -PauseFile $Config.pauseFile) {
        Write-KdeSyncLog -Path $Config.logPath -Message "Paused: $($Config.pauseFile) exists" -MaxBytes $Config.logMaxBytes
        return $result
    }

    $files = @(Get-KdeSyncNewFiles -Directory $Config.screenshotDir -Since $Since -Extensions $Config.extensions -Processed $Processed)
    if ($files.Count -eq 0) {
        return $result
    }

    $reachable = @(Get-KdeSyncDeviceIds -CliPath $Config.kdeconnectCli)
    $selectionPath = [string]$Config.deviceSelectionPath
    if (-not [string]::IsNullOrWhiteSpace($selectionPath) -and (Test-Path -LiteralPath $selectionPath -PathType Leaf)) {
        Add-KdeSyncNewDevicesToSelection -Path $selectionPath -DeviceIds $reachable | Out-Null
        $targets = @(Get-KdeSyncSelectedDeviceIds -Path $selectionPath -Reachable $reachable)
        $targetMode = 'selected'
    } elseif ($Config.allowAllDevices) {
        $targets = @($reachable)
        $targetMode = 'all'
    } elseif (@($Config.deviceIds).Count -gt 0) {
        $targets = @(Get-KdeSyncTargets -Allowlist @($Config.deviceIds) -Reachable $reachable)
        $targetMode = 'allowlisted'
    } else {
        $targets = @()
        $targetMode = 'unselected'
    }

    if ($targets.Count -eq 0) {
        Write-KdeSyncLog -Path $Config.logPath -Message "No target devices reachable ($targetMode); skipping $($files.Count) new file(s)." -MaxBytes $Config.logMaxBytes
        foreach ($file in $files) {
            $Processed[(Get-KdeSyncFileSignature -File $file)] = $true
        }
        $result.Skipped = $files.Count
        return $result
    }

    foreach ($file in $files) {
        $locked = Lock-KdeSyncFile `
            -Path $file.FullName `
            -TimeoutSeconds $Config.fileReadyTimeoutSeconds `
            -StableChecks $Config.stableChecks `
            -CheckIntervalMs $Config.checkIntervalMs

        if ($null -eq $locked) {
            Write-KdeSyncLog -Path $Config.logPath -Message "File not ready; skipping: $($file.FullName)" -MaxBytes $Config.logMaxBytes
            $result.Skipped++
            $currentFile = Get-Item -LiteralPath $file.FullName -ErrorAction SilentlyContinue
            if ($null -ne $currentFile) {
                $Processed[(Get-KdeSyncFileSignature -File $currentFile)] = $true
            } else {
                $Processed[(Get-KdeSyncFileSignature -File $file)] = $true
            }
            continue
        }

        try {
            $freshFile = $locked.File

            if (Test-KdeSyncPaused -PauseFile $Config.pauseFile) {
                Write-KdeSyncLog -Path $Config.logPath -Message "Paused during cycle; not sending $($freshFile.Name)" -MaxBytes $Config.logMaxBytes
                $result.Skipped++
                $Processed[(Get-KdeSyncFileSignature -File $freshFile)] = $true
                continue
            }

            $result.Files += $freshFile.FullName

            foreach ($deviceId in $targets) {
                if (Test-KdeSyncPaused -PauseFile $Config.pauseFile) {
                    Write-KdeSyncLog -Path $Config.logPath -Message "Paused during cycle; stopped before sending $($freshFile.Name) to remaining devices" -MaxBytes $Config.logMaxBytes
                    $result.Skipped++
                    break
                }

                if ($DryRun) {
                    Write-KdeSyncLog -Path $Config.logPath -Message "DRY RUN: would share $($freshFile.FullName) to $deviceId" -MaxBytes $Config.logMaxBytes
                    continue
                }

                $sendResult = Send-KdeSyncFile `
                    -CliPath $Config.kdeconnectCli `
                    -DeviceId $deviceId `
                    -FilePath $freshFile.FullName `
                    -RetryCount $Config.retryCount `
                    -RetryDelaySeconds $Config.retryDelaySeconds `
                    -PauseFile $Config.pauseFile

                if ($sendResult.Paused) {
                    Write-KdeSyncLog -Path $Config.logPath -Message "Paused: $($freshFile.Name) -> $deviceId (not sent)" -MaxBytes $Config.logMaxBytes
                    $result.Skipped++
                    break
                }

                if ($sendResult.Queued) {
                    Write-KdeSyncLog -Path $Config.logPath -Message "Queued: $($freshFile.Name) -> $deviceId (attempt $($sendResult.Attempts))" -MaxBytes $Config.logMaxBytes
                    $result.Queued++
                } else {
                    Write-KdeSyncLog -Path $Config.logPath -Message "FAILED: $($freshFile.Name) -> $deviceId (attempt $($sendResult.Attempts)): $($sendResult.Output)" -MaxBytes $Config.logMaxBytes
                    $result.Failed++
                }
            }

            $Processed[(Get-KdeSyncFileSignature -File $freshFile)] = $true
        } finally {
            $locked.Stream.Dispose()
        }
    }

    return $result
}

function Start-KdeSyncWatcher {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Config,
        [Parameter(Mandatory = $true)]
        [datetime]$Since,
        [switch]$Once,
        [switch]$DryRun
    )

    $processed = @{}
    $lastScan = $Since

    while ($true) {
        $scanStart = Get-Date

        try {
            $cycleResult = Invoke-KdeSyncCycle -Config $Config -Since $lastScan -Processed $processed -DryRun:$DryRun
            if ($cycleResult.Files.Count -gt 0 -or $cycleResult.Queued -gt 0 -or $cycleResult.Failed -gt 0 -or $cycleResult.Skipped -gt 0) {
                Write-KdeSyncLog `
                    -Path $Config.logPath `
                    -Message "Cycle: files=$($cycleResult.Files.Count) queued=$($cycleResult.Queued) failed=$($cycleResult.Failed) skipped=$($cycleResult.Skipped)" `
                    -MaxBytes $Config.logMaxBytes
            }
        } catch {
            Write-KdeSyncLog -Path $Config.logPath -Message "ERROR: $($_.Exception.Message)" -MaxBytes $Config.logMaxBytes
        }

        $lastScan = $scanStart

        if ($processed.Count -gt 5000) {
            $processed.Clear()
        }

        if ($Once) {
            break
        }

        Start-Sleep -Milliseconds $Config.pollMilliseconds
    }
}

Export-ModuleMember -Function Get-KdeSyncConfig, Write-KdeSyncLog, Get-KdeSyncNewFiles, Wait-KdeSyncFileReady, Test-KdeSyncPaused, Get-KdeSyncDeviceIds, Get-KdeSyncTargets, Get-KdeSyncConnectedDevices, Get-KdeSyncSelectionState, Save-KdeSyncSelectionState, Update-KdeSyncSelection, Get-KdeSyncSelectedDeviceIds, Add-KdeSyncNewDevicesToSelection, Send-KdeSyncFile, Invoke-KdeSyncCycle, Start-KdeSyncWatcher
