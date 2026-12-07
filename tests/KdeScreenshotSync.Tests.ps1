$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$modulePath = Join-Path (Split-Path -Parent $here) 'src\KdeScreenshotSync.psm1'

$fakeCliRoot = Join-Path $env:TEMP ("KdeSyncFakeCli-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fakeCliRoot | Out-Null
$fakeCliPath = Join-Path $fakeCliRoot 'FakeKdeConnectCli.exe'

$fakeCliSource = @'
using System;
using System.IO;

public class FakeKdeConnectCli
{
    public static int Main(string[] args)
    {
        string mode = Environment.GetEnvironmentVariable("FAKE_CLI_MODE") ?? "ids";
        string log = Environment.GetEnvironmentVariable("FAKE_CLI_LOG");
        if (!string.IsNullOrEmpty(log))
        {
            File.AppendAllText(log, string.Join("|", args) + Environment.NewLine);
        }

        if (mode == "auto")
        {
            bool listDevices = Array.IndexOf(args, "-a") >= 0;
            bool nameOnly = Array.IndexOf(args, "--id-name-only") >= 0;
            if (listDevices)
            {
                if (nameOnly)
                {
                    Console.WriteLine("11111111111111111111111111111111 Test Phone");
                    Console.WriteLine("22222222222222222222222222222222 Test Tablet");
                }
                else
                {
                    Console.WriteLine("11111111111111111111111111111111");
                    Console.WriteLine("22222222222222222222222222222222");
                }
            }
            else
            {
                Console.WriteLine("Shared file:///auto");
            }
            return 0;
        }

        if (mode == "none")
        {
            return 0;
        }

        if (mode == "ids" || mode == "ids-warning")
        {
            if (mode == "ids-warning")
            {
                Console.Error.WriteLine("QEventDispatcherWin32::wakeUp: Failed to post a message");
            }
            Console.WriteLine("11111111111111111111111111111111");
            Console.WriteLine("22222222222222222222222222222222");
            return 0;
        }

        if (mode == "fail")
        {
            return 1;
        }

        if (mode == "flaky")
        {
            string counter = Environment.GetEnvironmentVariable("FAKE_CLI_COUNTER");
            if (!string.IsNullOrEmpty(counter) && !File.Exists(counter))
            {
                File.WriteAllText(counter, "1");
                return 1;
            }
            Console.WriteLine("Shared file:///flaky");
            return 0;
        }

        if (mode == "record")
        {
            Console.WriteLine("Shared file:///test");
            return 0;
        }

        if (mode == "record-warning")
        {
            Console.Error.WriteLine("QEventDispatcherWin32::wakeUp: Failed to post a message");
            Console.WriteLine("Shared file:///record-warning");
            return 0;
        }

        return 2;
    }
}
'@

Add-Type -TypeDefinition $fakeCliSource -OutputType ConsoleApplication -OutputAssembly $fakeCliPath

$threadHelperSource = @'
using System;
using System.IO;
using System.Text;
using System.Threading;

public class KdeSyncTestThreads
{
    public static void AppendAfter(string path, string readyPath, int delayMs, string text)
    {
        new Thread(() =>
        {
            try
            {
                using (var stream = new FileStream(path, FileMode.Append, FileAccess.Write, FileShare.ReadWrite))
                {
                    File.WriteAllText(readyPath, "ready");
                    Thread.Sleep(delayMs);
                    byte[] bytes = Encoding.UTF8.GetBytes(text);
                    stream.Write(bytes, 0, bytes.Length);
                    stream.Flush();
                    Thread.Sleep(delayMs);
                }
            }
            catch
            {
            }
        }).Start();
    }

    public static void PauseAfter(string path, int delayMs)
    {
        new Thread(() =>
        {
            try
            {
                Thread.Sleep(delayMs);
                File.WriteAllText(path, "paused");
            }
            catch
            {
            }
        }).Start();
    }
}
'@

Add-Type -TypeDefinition $threadHelperSource

function New-CycleConfig {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$ScreenshotDir,
        [Parameter(Mandatory)][string]$CliPath
    )
    [pscustomobject]@{
        kdeconnectCli           = $CliPath
        screenshotDir           = $ScreenshotDir
        deviceIds               = @('11111111111111111111111111111111', '22222222222222222222222222222222')
        allowAllDevices         = $false
        extensions              = @('.png')
        pollMilliseconds        = 1000
        fileReadyTimeoutSeconds = 2
        stableChecks            = 1
        checkIntervalMs         = 50
        retryCount              = 0
        retryDelaySeconds       = 0
        logPath                 = (Join-Path $Root 'sync.log')
        pauseFile               = (Join-Path $Root 'pause.flag')
        deviceSelectionPath     = (Join-Path $Root 'selected-devices.json')
        logMaxBytes             = 2048
    }
}

function New-TestConfig {
    param(
        [Parameter(Mandatory)][string]$Root,
        [string]$CliPath = 'C:\Windows\System32\cmd.exe',
        [string]$ScreenshotDir
    )
    if (-not $ScreenshotDir) { $ScreenshotDir = $Root }
    $config = [ordered]@{
        kdeconnectCli          = $CliPath
        screenshotDir          = $ScreenshotDir
        deviceIds              = @('11111111111111111111111111111111', '22222222222222222222222222222222')
        extensions             = @('png', 'jpg', 'jpeg')
        pollMilliseconds       = 2000
        fileReadyTimeoutSeconds = 20
        stableChecks           = 2
        checkIntervalMs        = 500
        retryCount             = 2
        retryDelaySeconds      = 3
        logPath                = (Join-Path $Root 'sync.log')
        pauseFile              = (Join-Path $Root 'pause.flag')
        deviceSelectionPath    = (Join-Path $Root 'selected-devices.json')
        logMaxBytes            = 2048
    }
    $path = Join-Path $Root 'config.json'
    $config | ConvertTo-Json -Depth 5 | Set-Content -Path $path -Encoding UTF8
    return $path
}

Describe 'Get-KdeSyncConfig' {
    BeforeEach {
        $script:root = Join-Path $env:TEMP ("KdeSyncTest-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:root | Out-Null
        Import-Module $modulePath -Force
    }
    AfterEach {
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'loads a complete config and normalizes extensions' {
        $path = New-TestConfig -Root $script:root
        $config = Get-KdeSyncConfig -Path $path
        $config.kdeconnectCli | Should Be 'C:\Windows\System32\cmd.exe'
        $config.pollMilliseconds | Should Be 2000
        ($config.extensions -contains '.png') | Should Be $true
        ($config.extensions -contains 'png') | Should Be $false
        $config.deviceIds.Count | Should Be 2
    }

    It 'applies defaults for optional fields' {
        $path = Join-Path $script:root 'minimal.json'
        [ordered]@{
            kdeconnectCli = 'C:\Windows\System32\cmd.exe'
            screenshotDir = $script:root
            deviceIds     = @('11111111111111111111111111111111')
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        $config = Get-KdeSyncConfig -Path $path
        $config.pollMilliseconds | Should Be 2000
        $config.retryCount | Should Be 2
        $config.deviceSelectionPath | Should Match 'selected-devices\.json$'
        ($config.extensions -contains '.png') | Should Be $true
    }

    It 'reads a 200 ms poll interval' {
        $path = Join-Path $script:root 'poll-200.json'
        [ordered]@{
            kdeconnectCli    = 'C:\Windows\System32\cmd.exe'
            screenshotDir    = $script:root
            deviceIds        = @('11111111111111111111111111111111')
            pollMilliseconds = 200
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        $config = Get-KdeSyncConfig -Path $path
        $config.pollMilliseconds | Should Be 200
    }

    It 'reads a 100 ms stability check interval' {
        $path = Join-Path $script:root 'stability-100.json'
        [ordered]@{
            kdeconnectCli    = 'C:\Windows\System32\cmd.exe'
            screenshotDir    = $script:root
            deviceIds        = @('11111111111111111111111111111111')
            checkIntervalMs  = 100
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        $config = Get-KdeSyncConfig -Path $path
        $config.checkIntervalMs | Should Be 100
    }

    It 'throws when pollMilliseconds is below 100' {
        $path = Join-Path $script:root 'poll-too-low.json'
        [ordered]@{
            kdeconnectCli    = 'C:\Windows\System32\cmd.exe'
            screenshotDir    = $script:root
            deviceIds        = @('11111111111111111111111111111111')
            pollMilliseconds = 50
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        { Get-KdeSyncConfig -Path $path } | Should Throw 'pollMilliseconds'
    }

    It 'allows empty deviceIds for first-run bootstrap' {
        $path = Join-Path $script:root 'empty-devices.json'
        [ordered]@{
            kdeconnectCli   = 'C:\Windows\System32\cmd.exe'
            screenshotDir   = $script:root
            deviceIds       = @()
            allowAllDevices = $false
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        $config = Get-KdeSyncConfig -Path $path
        $config.deviceIds.Count | Should Be 0
        $config.allowAllDevices | Should Be $false
    }

    It 'expands environment variables in paths' {
        $path = Join-Path $script:root 'env-paths.json'
        [ordered]@{
            kdeconnectCli = '%WINDIR%\System32\cmd.exe'
            screenshotDir = '%TEMP%'
            deviceIds     = @('11111111111111111111111111111111')
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        $config = Get-KdeSyncConfig -Path $path
        $config.kdeconnectCli | Should Match '^[A-Z]:\\'
        (Test-Path -LiteralPath $config.screenshotDir) | Should Be $true
    }

    It 'allows empty deviceIds when allowAllDevices is explicitly true' {
        $path = Join-Path $script:root 'allow-all.json'
        [ordered]@{
            kdeconnectCli   = 'C:\Windows\System32\cmd.exe'
            screenshotDir   = $script:root
            deviceIds       = @()
            allowAllDevices = $true
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        $config = Get-KdeSyncConfig -Path $path
        $config.deviceIds.Count | Should Be 0
        $config.allowAllDevices | Should Be $true
    }

    It 'deduplicates deviceIds' {
        $path = Join-Path $script:root 'duplicate-devices.json'
        [ordered]@{
            kdeconnectCli = 'C:\Windows\System32\cmd.exe'
            screenshotDir = $script:root
            deviceIds     = @('11111111111111111111111111111111', '11111111111111111111111111111111')
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        $config = Get-KdeSyncConfig -Path $path
        $config.deviceIds.Count | Should Be 1
    }

    It 'throws for an invalid device ID' {
        $path = Join-Path $script:root 'invalid-device.json'
        [ordered]@{
            kdeconnectCli = 'C:\Windows\System32\cmd.exe'
            screenshotDir = $script:root
            deviceIds     = @('not-a-valid-device-id')
        } | ConvertTo-Json | Set-Content -Path $path -Encoding UTF8
        { Get-KdeSyncConfig -Path $path } | Should Throw 'deviceIds'
    }

    It 'throws when the CLI path is missing' {
        $path = New-TestConfig -Root $script:root -CliPath (Join-Path $script:root 'missing.exe')
        { Get-KdeSyncConfig -Path $path } | Should Throw 'kdeconnectCli'
    }

    It 'throws when the screenshot directory is missing' {
        $path = New-TestConfig -Root $script:root -ScreenshotDir (Join-Path $script:root 'missing-folder')
        { Get-KdeSyncConfig -Path $path } | Should Throw 'screenshotDir'
    }
}

Describe 'Write-KdeSyncLog' {
    BeforeEach {
        $script:root = Join-Path $env:TEMP ("KdeSyncLogTest-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:root | Out-Null
        Import-Module $modulePath -Force
    }
    AfterEach {
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'creates the log directory and appends a timestamped message' {
        $log = Join-Path $script:root 'nested\sync.log'
        Write-KdeSyncLog -Path $log -Message 'hello world' -MaxBytes 2048
        (Test-Path -LiteralPath $log) | Should Be $true
        (Get-Content -LiteralPath $log -Raw) | Should Match 'hello world'
        (Get-Content -LiteralPath $log -Raw) | Should Match '^\d{4}-\d{2}-\d{2} '
    }

    It 'rotates the log when it exceeds the maximum size' {
        $log = Join-Path $script:root 'sync.log'
        Set-Content -LiteralPath $log -Value ('x' * 100) -Encoding UTF8
        Write-KdeSyncLog -Path $log -Message 'after rotate' -MaxBytes 50
        (Test-Path -LiteralPath "$log.old") | Should Be $true
        (Get-Content -LiteralPath $log -Raw) | Should Match 'after rotate'
    }
}

Describe 'Get-KdeSyncNewFiles' {
    BeforeEach {
        $script:root = Join-Path $env:TEMP ("KdeSyncFilesTest-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:root | Out-Null
        Import-Module $modulePath -Force
        $script:since = Get-Date
        Start-Sleep -Milliseconds 50
    }
    AfterEach {
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'returns only new image files and ignores text files' {
        $newPng = Join-Path $script:root 'new.png'
        $newJpg = Join-Path $script:root 'space name.jpg'
        $oldPng = Join-Path $script:root 'old.png'
        $text = Join-Path $script:root 'note.txt'
        Set-Content -LiteralPath $newPng -Value 'png' -Encoding UTF8
        Set-Content -LiteralPath $newJpg -Value 'jpg' -Encoding UTF8
        Set-Content -LiteralPath $text -Value 'text' -Encoding UTF8
        Set-Content -LiteralPath $oldPng -Value 'old' -Encoding UTF8
        (Get-Item -LiteralPath $oldPng).LastWriteTime = $script:since.AddMinutes(-5)

        $result = @(Get-KdeSyncNewFiles -Directory $script:root -Since $script:since -Extensions @('.png', '.jpg', '.jpeg') -Processed @{})
        $result.Count | Should Be 2
        ($result.FullName -contains $newPng) | Should Be $true
        ($result.FullName -contains $newJpg) | Should Be $true
        ($result.FullName -contains $text) | Should Be $false
        ($result.FullName -contains $oldPng) | Should Be $false
    }

    It 'skips files whose signature is already in Processed' {
        $newPng = Join-Path $script:root 'new.png'
        Set-Content -LiteralPath $newPng -Value 'png' -Encoding UTF8
        $item = Get-Item -LiteralPath $newPng
        $signature = "$($item.FullName)|$($item.LastWriteTimeUtc.Ticks)|$($item.Length)"
        $processed = @{ $signature = $true }

        $result = @(Get-KdeSyncNewFiles -Directory $script:root -Since $script:since -Extensions @('.png') -Processed $processed)
        $result.Count | Should Be 0
    }
}

Describe 'Wait-KdeSyncFileReady' {
    BeforeEach {
        $script:root = Join-Path $env:TEMP ("KdeSyncReadyTest-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:root | Out-Null
        Import-Module $modulePath -Force
    }
    AfterEach {
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'returns true for a stable non-empty file' {
        $file = Join-Path $script:root 'stable.png'
        Set-Content -LiteralPath $file -Value '1234567890' -Encoding UTF8
        $result = Wait-KdeSyncFileReady -Path $file -TimeoutSeconds 2 -StableChecks 2 -CheckIntervalMs 100
        $result | Should Be $true
    }

    It 'returns false while the file is locked' {
        $file = Join-Path $script:root 'locked.png'
        Set-Content -LiteralPath $file -Value '1234567890' -Encoding UTF8
        $stream = [System.IO.File]::Open($file, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        try {
            $result = Wait-KdeSyncFileReady -Path $file -TimeoutSeconds 1 -StableChecks 2 -CheckIntervalMs 100
            $result | Should Be $false
        } finally {
            $stream.Close()
        }
    }

    It 'returns false for a zero-byte file' {
        $file = Join-Path $script:root 'empty.png'
        New-Item -ItemType File -Path $file | Out-Null
        $result = Wait-KdeSyncFileReady -Path $file -TimeoutSeconds 1 -StableChecks 2 -CheckIntervalMs 100
        $result | Should Be $false
    }
}

Describe 'Test-KdeSyncPaused' {
    BeforeEach {
        $script:root = Join-Path $env:TEMP ("KdeSyncPauseTest-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:root | Out-Null
        Import-Module $modulePath -Force
    }
    AfterEach {
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'returns true only when the pause flag exists' {
        $flag = Join-Path $script:root 'pause.flag'
        (Test-KdeSyncPaused -PauseFile $flag) | Should Be $false
        Set-Content -LiteralPath $flag -Value 'paused' -Encoding UTF8
        (Test-KdeSyncPaused -PauseFile $flag) | Should Be $true
    }
}

Describe 'Get-KdeSyncDeviceIds' {
    BeforeEach {
        Import-Module $modulePath -Force
        $script:testLog = Join-Path $fakeCliRoot ("ids-log-" + [guid]::NewGuid().ToString('N') + ".txt")
        $env:FAKE_CLI_LOG = $script:testLog
    }
    AfterEach {
        Remove-Item Env:\FAKE_CLI_MODE -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_LOG -ErrorAction SilentlyContinue
        Remove-Item $script:testLog -Force -ErrorAction SilentlyContinue
    }

    It 'returns both valid device IDs' {
        $env:FAKE_CLI_MODE = 'ids'
        $ids = @(Get-KdeSyncDeviceIds -CliPath $fakeCliPath)
        $ids.Count | Should Be 2
        $ids[0] | Should Be '11111111111111111111111111111111'
        $ids[1] | Should Be '22222222222222222222222222222222'
    }

    It 'ignores Qt warnings written to stderr' {
        $env:FAKE_CLI_MODE = 'ids-warning'
        $ids = @(Get-KdeSyncDeviceIds -CliPath $fakeCliPath)
        $ids.Count | Should Be 2
    }

    It 'ignores stderr warnings even when ErrorActionPreference is Stop' {
        $env:FAKE_CLI_MODE = 'ids-warning'
        $oldPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Stop'
            $ids = @(Get-KdeSyncDeviceIds -CliPath $fakeCliPath)
            $ids.Count | Should Be 2
        } finally {
            $ErrorActionPreference = $oldPreference
        }
    }

    It 'throws when the CLI exits non-zero' {
        $env:FAKE_CLI_MODE = 'fail'
        { Get-KdeSyncDeviceIds -CliPath $fakeCliPath } | Should Throw 'kdeconnect-cli'
    }
}

Describe 'Get-KdeSyncTargets' {
    BeforeEach {
        Import-Module $modulePath -Force
    }

    It 'intersects the allowlist with reachable devices' {
        $targets = @(Get-KdeSyncTargets -Allowlist @('a', 'b') -Reachable @('b', 'c'))
        $targets.Count | Should Be 1
        $targets[0] | Should Be 'b'
    }

    It 'returns all reachable devices for an empty allowlist' {
        $targets = @(Get-KdeSyncTargets -Allowlist @() -Reachable @('a', 'b'))
        $targets.Count | Should Be 2
    }
}

Describe 'KDE Connect device selection' {
    $deviceTwo = '22222222222222222222222222222222'
    $deviceOne = '11111111111111111111111111111111'
    $newDevice = '33333333333333333333333333333333'

    BeforeEach {
        Import-Module $modulePath -Force
        $script:root = Join-Path $env:TEMP ("KdeSyncSelectionTest-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:root | Out-Null
        $script:selectionPath = Join-Path $script:root 'selected-devices.json'
        $script:testLog = Join-Path $script:root 'selection-args.log'
        $env:FAKE_CLI_LOG = $script:testLog
        $env:FAKE_CLI_MODE = 'auto'
    }
    AfterEach {
        Remove-Item Env:\FAKE_CLI_MODE -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_LOG -ErrorAction SilentlyContinue
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'reads connected device names' {
        $devices = @(Get-KdeSyncConnectedDevices -CliPath $fakeCliPath)
        $devices.Count | Should Be 2
        (@($devices) | Where-Object { $_.Id -eq $deviceOne }).Name | Should Be 'Test Phone'
        (@($devices) | Where-Object { $_.Id -eq $deviceTwo }).Name | Should Be 'Test Tablet'
    }

    It 'seeds the first selection from the allowlist and leaves other devices unchecked' {
        $devices = @(Get-KdeSyncConnectedDevices -CliPath $fakeCliPath)
        $state = Update-KdeSyncSelection -Path $script:selectionPath -ConnectedDevices $devices -SeedAllowlist @($deviceTwo) -AllowAll $false
        @($state.Devices).Count | Should Be 2
        (@($state.Devices) | Where-Object { $_.id -eq $deviceTwo }).selected | Should Be $true
        (@($state.Devices) | Where-Object { $_.id -eq $deviceOne }).selected | Should Be $false
        (Test-Path -LiteralPath $script:selectionPath) | Should Be $true
    }

    It 'selects all connected devices on first run when the allowlist seed is empty' {
        $devices = @(Get-KdeSyncConnectedDevices -CliPath $fakeCliPath)
        $state = Update-KdeSyncSelection -Path $script:selectionPath -ConnectedDevices $devices -SeedAllowlist @() -AllowAll $false
        @($state.Devices).Count | Should Be 2
        (@($state.Devices) | Where-Object { $_.id -eq $deviceOne }).selected | Should Be $true
        (@($state.Devices) | Where-Object { $_.id -eq $deviceTwo }).selected | Should Be $true
    }

    It 'keeps an allowlisted device selected even when it is not currently connected' {
        $connected = @([pscustomobject]@{ Id = $deviceOne; Name = 'Test Phone' })
        $state = Update-KdeSyncSelection -Path $script:selectionPath -ConnectedDevices $connected -SeedAllowlist @($deviceTwo) -AllowAll $false
        @($state.Devices).Count | Should Be 2
        (@($state.Devices) | Where-Object { $_.id -eq $deviceTwo }).selected | Should Be $true
        (@($state.Devices) | Where-Object { $_.id -eq $deviceOne }).selected | Should Be $false
    }

    It 'checks a newly connected device when a selection already exists' {
        $devices = @(Get-KdeSyncConnectedDevices -CliPath $fakeCliPath)
        Update-KdeSyncSelection -Path $script:selectionPath -ConnectedDevices $devices -SeedAllowlist @($deviceTwo) -AllowAll $false | Out-Null
        $newDevices = @([pscustomobject]@{ Id = $newDevice; Name = 'New Device' })
        $state = Update-KdeSyncSelection -Path $script:selectionPath -ConnectedDevices $newDevices -SeedAllowlist @($deviceTwo) -AllowAll $false
        (@($state.Devices) | Where-Object { $_.id -eq $newDevice }).selected | Should Be $true
        (@($state.Devices) | Where-Object { $_.id -eq $deviceOne }).selected | Should Be $false
    }

    It 'returns only selected reachable devices' {
        $devices = @(Get-KdeSyncConnectedDevices -CliPath $fakeCliPath)
        Update-KdeSyncSelection -Path $script:selectionPath -ConnectedDevices $devices -SeedAllowlist @($deviceTwo) -AllowAll $false | Out-Null
        $selected = @(Get-KdeSyncSelectedDeviceIds -Path $script:selectionPath -Reachable @($deviceOne, $deviceTwo))
        $selected.Count | Should Be 1
        $selected[0] | Should Be $deviceTwo
    }

    It 'returns null when no selection file exists' {
        $missing = Join-Path $script:root 'missing.json'
        (Get-KdeSyncSelectionState -Path $missing) | Should Be $null
        (Get-KdeSyncSelectedDeviceIds -Path $missing -Reachable @($deviceOne, $deviceTwo)) | Should Be $null
    }

    It 'checks a new reachable ID added to an existing selection' {
        $devices = @(Get-KdeSyncConnectedDevices -CliPath $fakeCliPath)
        Update-KdeSyncSelection -Path $script:selectionPath -ConnectedDevices $devices -SeedAllowlist @($deviceTwo) -AllowAll $false | Out-Null
        Add-KdeSyncNewDevicesToSelection -Path $script:selectionPath -DeviceIds @($deviceOne, $deviceTwo, $newDevice) | Out-Null
        $state = Get-KdeSyncSelectionState -Path $script:selectionPath
        (@($state.Devices) | Where-Object { $_.id -eq $newDevice }).selected | Should Be $true
        (@($state.Devices) | Where-Object { $_.id -eq $deviceOne }).selected | Should Be $false
    }
}

Describe 'Send-KdeSyncFile' {
    BeforeEach {
        Import-Module $modulePath -Force
        $script:root = Join-Path $env:TEMP ("KdeSyncSendTest-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:root | Out-Null
        $script:testLog = Join-Path $script:root 'args.log'
        $script:counter = Join-Path $script:root 'counter.txt'
        $script:testPauseFile = Join-Path $script:root 'pause.flag'
        $env:FAKE_CLI_LOG = $script:testLog
        $env:FAKE_CLI_COUNTER = $script:counter
        $script:file = Join-Path $script:root 'screenshot with spaces.png'
        Set-Content -LiteralPath $script:file -Value 'png' -Encoding UTF8
    }
    AfterEach {
        Remove-Item Env:\FAKE_CLI_MODE -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_LOG -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_COUNTER -ErrorAction SilentlyContinue
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'passes the device id and the space-containing path as separate arguments' {
        $env:FAKE_CLI_MODE = 'record'
        $result = Send-KdeSyncFile -CliPath $fakeCliPath -DeviceId '11111111111111111111111111111111' -FilePath $script:file -RetryCount 0 -RetryDelaySeconds 0
        $result.Queued | Should Be $true
        $result.Attempts | Should Be 1
        $recorded = Get-Content -LiteralPath $script:testLog -Raw
        $recorded | Should Match ([regex]::Escape('-d|11111111111111111111111111111111|--share|' + $script:file))
    }

    It 'retries a transient failure and then succeeds' {
        $env:FAKE_CLI_MODE = 'flaky'
        $result = Send-KdeSyncFile -CliPath $fakeCliPath -DeviceId '11111111111111111111111111111111' -FilePath $script:file -RetryCount 2 -RetryDelaySeconds 0
        $result.Queued | Should Be $true
        $result.Attempts | Should Be 2
        @(Get-Content -LiteralPath $script:testLog).Count | Should Be 2
    }

    It 'returns not queued after all retries fail' {
        $env:FAKE_CLI_MODE = 'fail'
        $result = Send-KdeSyncFile -CliPath $fakeCliPath -DeviceId '11111111111111111111111111111111' -FilePath $script:file -RetryCount 2 -RetryDelaySeconds 0
        $result.Queued | Should Be $false
        $result.Attempts | Should Be 3
        @(Get-Content -LiteralPath $script:testLog).Count | Should Be 3
    }

    It 'still queues when stderr warns and ErrorActionPreference is Stop' {
        $env:FAKE_CLI_MODE = 'record-warning'
        $oldPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Stop'
            $result = Send-KdeSyncFile -CliPath $fakeCliPath -DeviceId '11111111111111111111111111111111' -FilePath $script:file -RetryCount 0 -RetryDelaySeconds 0
            $result.Queued | Should Be $true
        } finally {
            $ErrorActionPreference = $oldPreference
        }
    }

    It 'stops before retrying when pause is created during the retry delay' {
        $env:FAKE_CLI_MODE = 'fail'
        [KdeSyncTestThreads]::PauseAfter($script:testPauseFile, 200)
        $result = Send-KdeSyncFile -CliPath $fakeCliPath -DeviceId '11111111111111111111111111111111' -FilePath $script:file -RetryCount 2 -RetryDelaySeconds 1 -PauseFile $script:testPauseFile
        $result.Paused | Should Be $true
        $result.Attempts | Should Be 1
        @(Get-Content -LiteralPath $script:testLog).Count | Should Be 1
    }
}

Describe 'Invoke-KdeSyncCycle' {
    BeforeEach {
        Import-Module $modulePath -Force
        $script:root = Join-Path $env:TEMP ("KdeSyncCycleTest-" + [guid]::NewGuid().ToString('N'))
        $script:shots = Join-Path $script:root 'shots'
        New-Item -ItemType Directory -Path $script:shots | Out-Null
        $script:config = New-CycleConfig -Root $script:root -ScreenshotDir $script:shots -CliPath $fakeCliPath
        $script:testLog = Join-Path $script:root 'args.log'
        $env:FAKE_CLI_LOG = $script:testLog
        $env:FAKE_CLI_MODE = 'auto'
        $script:since = Get-Date
        Start-Sleep -Milliseconds 50
    }
    AfterEach {
        Remove-Item Env:\FAKE_CLI_MODE -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_LOG -ErrorAction SilentlyContinue
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'queues a new screenshot to both allowlisted devices' {
        $file = Join-Path $script:shots 'shot.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8
        $result = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed @{}
        $result.Queued | Should Be 2
        $result.Files.Count | Should Be 1
        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 2
        (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'Queued:'
    }

    It 'does nothing when the pause flag exists' {
        Set-Content -LiteralPath $script:config.pauseFile -Value 'paused' -Encoding UTF8
        $file = Join-Path $script:shots 'shot.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8
        $result = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed @{}
        $result.Queued | Should Be 0
        (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'Paused'
        (Test-Path -LiteralPath $script:testLog) | Should Be $false
    }

    It 'skips cleanly when no target device is reachable' {
        $env:FAKE_CLI_MODE = 'none'
        $file = Join-Path $script:shots 'shot.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8
        $result = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed @{}
        $result.Queued | Should Be 0
        $result.Skipped | Should Be 1
        (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'No target devices'
        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 0
    }

    It 'skips a file that stays locked' {
        $file = Join-Path $script:shots 'locked.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8
        $script:config.fileReadyTimeoutSeconds = 1
        $script:config.stableChecks = 2
        $script:config.checkIntervalMs = 100
        $stream = [System.IO.File]::Open($file, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        try {
            $result = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed @{}
            $result.Skipped | Should Be 1
            $result.Queued | Should Be 0
            (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'not ready'
        } finally {
            $stream.Close()
        }
    }

    It 'uses the final size and does not resend a file that grows during readiness' {
        $file = Join-Path $script:shots 'growing.png'
        [System.IO.File]::WriteAllText($file, '0123456789')
        $readyMarker = Join-Path $script:root 'writer-ready.txt'
        [KdeSyncTestThreads]::AppendAfter($file, $readyMarker, 300, ('x' * 50))
        $deadline = (Get-Date).AddSeconds(2)
        while (-not (Test-Path -LiteralPath $readyMarker) -and (Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 25
        }
        (Test-Path -LiteralPath $readyMarker) | Should Be $true

        $script:config.fileReadyTimeoutSeconds = 4
        $script:config.stableChecks = 2
        $script:config.checkIntervalMs = 500
        $processed = @{}

        $first = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed $processed
        $first.Queued | Should Be 2
        (Get-Item -LiteralPath $file).Length | Should Be 60

        $second = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed $processed
        $second.Queued | Should Be 0

        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 2
    }

    It 'stops before sending when pause is created while waiting for readiness' {
        $file = Join-Path $script:shots 'pause-during.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8
        $script:config.fileReadyTimeoutSeconds = 2
        $script:config.stableChecks = 10
        $script:config.checkIntervalMs = 100
        [KdeSyncTestThreads]::PauseAfter($script:config.pauseFile, 200)

        $result = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed @{}
        $result.Queued | Should Be 0
        (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'Paused during cycle'

        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 0
    }

    It 'uses the saved device selection instead of the config allowlist' {
        $state = [ordered]@{
            devices = @(
                [ordered]@{ id = '11111111111111111111111111111111'; name = 'Test Phone'; selected = $false },
                [ordered]@{ id = '22222222222222222222222222222222'; name = 'Test Tablet'; selected = $true }
            )
        }
        $state | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:config.deviceSelectionPath -Encoding UTF8
        $file = Join-Path $script:shots 'selected.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8

        $result = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed @{}
        $result.Queued | Should Be 1
        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 1
        $shareLines[0] | Should Match '22222222222222222222222222222222'
        $shareLines[0] | Should Not Match '11111111111111111111111111111111'
    }

    It 'sends nothing when there is no selection file and no allowlist seed' {
        $script:config.deviceIds = @()
        $script:config.allowAllDevices = $false
        Remove-Item -LiteralPath $script:config.deviceSelectionPath -Force -ErrorAction SilentlyContinue
        $file = Join-Path $script:shots 'no-selection.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8

        $result = Invoke-KdeSyncCycle -Config $script:config -Since $script:since -Processed @{}
        $result.Queued | Should Be 0
        (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'No target devices'
        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 0
    }
}

Describe 'Start-KdeSyncWatcher' {
    BeforeEach {
        Import-Module $modulePath -Force
        $script:root = Join-Path $env:TEMP ("KdeSyncWatcherTest-" + [guid]::NewGuid().ToString('N'))
        $script:shots = Join-Path $script:root 'shots'
        New-Item -ItemType Directory -Path $script:shots | Out-Null
        $script:config = New-CycleConfig -Root $script:root -ScreenshotDir $script:shots -CliPath $fakeCliPath
        $script:testLog = Join-Path $script:root 'args.log'
        $env:FAKE_CLI_LOG = $script:testLog
        $script:since = Get-Date
        Start-Sleep -Milliseconds 50
        $file = Join-Path $script:shots 'shot.png'
        Set-Content -LiteralPath $file -Value 'png' -Encoding UTF8
    }
    AfterEach {
        Remove-Item Env:\FAKE_CLI_MODE -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_LOG -ErrorAction SilentlyContinue
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'logs an error and survives a failed CLI call' {
        $env:FAKE_CLI_MODE = 'fail'
        { Start-KdeSyncWatcher -Config $script:config -Since $script:since -Once } | Should Not Throw
        (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'ERROR'
    }

    It 'processes one cycle when -Once is set' {
        $env:FAKE_CLI_MODE = 'auto'
        Start-KdeSyncWatcher -Config $script:config -Since $script:since -Once
        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 2
        (Get-Content -LiteralPath $script:config.logPath -Raw) | Should Match 'Queued:'
    }
}

Describe 'KdeScreenshotSync.ps1 runner' {
    BeforeEach {
        $script:root = Join-Path $env:TEMP ("KdeSyncRunnerTest-" + [guid]::NewGuid().ToString('N'))
        $script:shots = Join-Path $script:root 'shots'
        New-Item -ItemType Directory -Path $script:shots | Out-Null
        $script:configPath = New-TestConfig -Root $script:root -CliPath $fakeCliPath -ScreenshotDir $script:shots
        $script:testLog = Join-Path $script:root 'runner-args.log'
        $env:FAKE_CLI_LOG = $script:testLog
        $env:FAKE_CLI_MODE = 'auto'
        $script:since = Get-Date
        Start-Sleep -Milliseconds 50
        Set-Content -LiteralPath (Join-Path $script:shots 'shot.png') -Value 'png' -Encoding UTF8
    }
    AfterEach {
        Remove-Item Env:\FAKE_CLI_MODE -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_LOG -ErrorAction SilentlyContinue
        Remove-Item $script:root -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'runs one end-to-end cycle with a fake CLI' {
        $runnerPath = Join-Path (Split-Path -Parent $here) 'src\KdeScreenshotSync.ps1'
        $mutexName = "Local\KdeSyncTest-$([guid]::NewGuid().ToString('N'))"
        & $runnerPath -ConfigPath $script:configPath -ScreenshotDir $script:shots -Since $script:since -Once -MutexName $mutexName
        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 2
        $config = Get-Content -LiteralPath $script:configPath -Raw | ConvertFrom-Json
        (Get-Content -LiteralPath $config.logPath -Raw) | Should Match 'Queued:'
    }
}

Describe 'KdeScreenshotSync.ps1 default config path' {
    BeforeEach {
        $script:app = Join-Path $env:TEMP ("KdeSyncDefaultConfig-" + [guid]::NewGuid().ToString('N'))
        $script:shots = Join-Path $script:app 'shots'
        New-Item -ItemType Directory -Path $script:app, $script:shots -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $here) 'src\KdeScreenshotSync.ps1') -Destination $script:app
        Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $here) 'src\KdeScreenshotSync.psm1') -Destination $script:app
        $script:configPath = New-TestConfig -Root $script:app -CliPath $fakeCliPath -ScreenshotDir $script:shots
        $script:testLog = Join-Path $script:app 'args.log'
        $env:FAKE_CLI_LOG = $script:testLog
        $env:FAKE_CLI_MODE = 'auto'
        $script:since = Get-Date
        Start-Sleep -Milliseconds 50
        Set-Content -LiteralPath (Join-Path $script:shots 'shot.png') -Value 'png' -Encoding UTF8
    }
    AfterEach {
        Remove-Item Env:\FAKE_CLI_MODE -ErrorAction SilentlyContinue
        Remove-Item Env:\FAKE_CLI_LOG -ErrorAction SilentlyContinue
        Remove-Item $script:app -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'uses config.json next to the script when -ConfigPath is omitted' {
        $runnerPath = Join-Path $script:app 'KdeScreenshotSync.ps1'
        $sinceText = $script:since.ToString('o')
        $mutexName = "Local\KdeSyncTest-$([guid]::NewGuid().ToString('N'))"
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $runnerPath -ScreenshotDir $script:shots -Since $sinceText -Once -MutexName $mutexName
        $shareLines = @(Get-Content -LiteralPath $script:testLog | Where-Object { $_ -match '\-\-share' })
        $shareLines.Count | Should Be 2
    }
}

