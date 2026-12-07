[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$MutexName = 'Local\KdeScreenshotSyncTray',
    [switch]$ShowDevicePanel
)

$ErrorActionPreference = 'Continue'
Set-StrictMode -Version Latest

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $PSScriptRoot 'config.json'
}

$watcherScript = Join-Path $PSScriptRoot 'KdeScreenshotSync.ps1'
$modulePath = Join-Path $PSScriptRoot 'KdeScreenshotSync.psm1'
$kdeConnectProcessName = 'kdeconnect-indicator'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$darkUiSource = @'
using System.Drawing;
using System.Windows.Forms;

public class KdeDarkColorTable : ProfessionalColorTable
{
    public override Color ToolStripDropDownBackground { get { return Color.FromArgb(28, 28, 30); } }
    public override Color ImageMarginGradientBegin { get { return Color.FromArgb(28, 28, 30); } }
    public override Color ImageMarginGradientMiddle { get { return Color.FromArgb(28, 28, 30); } }
    public override Color ImageMarginGradientEnd { get { return Color.FromArgb(28, 28, 30); } }
    public override Color MenuBorder { get { return Color.FromArgb(64, 64, 70); } }
    public override Color MenuItemBorder { get { return Color.FromArgb(52, 52, 58); } }
    public override Color MenuItemSelected { get { return Color.FromArgb(52, 52, 58); } }
    public override Color MenuItemSelectedGradientBegin { get { return Color.FromArgb(52, 52, 58); } }
    public override Color MenuItemSelectedGradientEnd { get { return Color.FromArgb(52, 52, 58); } }
    public override Color MenuItemPressedGradientBegin { get { return Color.FromArgb(38, 38, 42); } }
    public override Color MenuItemPressedGradientEnd { get { return Color.FromArgb(38, 38, 42); } }
    public override Color SeparatorDark { get { return Color.FromArgb(64, 64, 70); } }
    public override Color SeparatorLight { get { return Color.FromArgb(28, 28, 30); } }
    public override Color CheckBackground { get { return Color.FromArgb(76, 194, 255); } }
    public override Color CheckSelectedBackground { get { return Color.FromArgb(76, 194, 255); } }
    public override Color CheckPressedBackground { get { return Color.FromArgb(76, 194, 255); } }
    public override Color ButtonSelectedHighlight { get { return Color.FromArgb(52, 52, 58); } }
    public override Color ButtonSelectedHighlightBorder { get { return Color.FromArgb(52, 52, 58); } }
    public override Color ButtonPressedHighlight { get { return Color.FromArgb(38, 38, 42); } }
    public override Color ButtonPressedHighlightBorder { get { return Color.FromArgb(38, 38, 42); } }
}

public class KdeDarkRenderer : ToolStripProfessionalRenderer
{
    public KdeDarkRenderer() : base(new KdeDarkColorTable()) { }

    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
    {
        e.TextColor = e.Item.Enabled ? Color.White : Color.FromArgb(150, 150, 155);
        base.OnRenderItemText(e);
    }

    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e)
    {
        e.ArrowColor = Color.White;
        base.OnRenderArrow(e);
    }

    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e)
    {
        using (var brush = new SolidBrush(Color.FromArgb(28, 28, 30)))
        {
            e.Graphics.FillRectangle(brush, e.AffectedBounds);
        }
    }
}
'@

try {
    Add-Type -TypeDefinition $darkUiSource -ReferencedAssemblies @('System.Windows.Forms', 'System.Drawing')
} catch {
    if (-not ('KdeDarkRenderer' -as [type])) {
        [System.Windows.Forms.MessageBox]::Show(
            "KDE Screenshot Sync could not load its dark UI:`n`n$($_.Exception.Message)",
            'KDE Screenshot Sync',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
        exit 1
    }
}

[System.Windows.Forms.Application]::EnableVisualStyles()
$script:renderer = New-Object KdeDarkRenderer
[System.Windows.Forms.ToolStripManager]::Renderer = $script:renderer

$script:config = $null
$script:watcherProcess = $null
$script:notify = $null
$script:titleLabel = $null
$script:statusItem = $null
$script:pauseItem = $null
$script:context = $null
$script:mutex = $null
$script:selectionInitialized = $false
$script:selectionPanel = $null
$script:selectionList = $null
$script:selectionDevices = @()
$script:selectionHeader = $null
$script:selectionSubtitle = $null
$script:selectionSummary = $null
$script:selectionSelectAll = $null
$script:selectionClearAll = $null
$script:populatingSelection = $false
$script:selectionFont = $null
$script:selectionTextBrush = $null
$script:selectionDividerPen = $null

function Write-TrayLog {
    param([string]$Message)
    try {
        Write-KdeSyncLog -Path $script:config.logPath -Message "[tray] $Message" -MaxBytes $script:config.logMaxBytes
    } catch {
    }
}

function Test-KdeConnectRunning {
    return [bool](Get-Process -Name $kdeConnectProcessName -ErrorAction SilentlyContinue)
}

function Get-WatcherProcesses {
    return @(
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
            Where-Object {
                $_.CommandLine -and
                $_.CommandLine -like "*$watcherScript*" -and
                $_.CommandLine -notlike "*KdeScreenshotSyncTray*"
            }
    )
}

function Start-Watcher {
    if (-not (Test-KdeConnectRunning)) {
        return
    }

    $existing = @(Get-WatcherProcesses)
    if ($existing.Count -gt 0) {
        return
    }

    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $powershell
    $startInfo.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$watcherScript`" -ConfigPath `"$ConfigPath`""
    $startInfo.WorkingDirectory = $PSScriptRoot
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden

    try {
        $script:watcherProcess = [System.Diagnostics.Process]::Start($startInfo)
        Write-TrayLog "Watcher started (PID $($script:watcherProcess.Id))."
    } catch {
        Write-TrayLog "Failed to start watcher: $($_.Exception.Message)"
    }
}

function Stop-Watcher {
    $processes = @(Get-WatcherProcesses)
    foreach ($process in $processes) {
        try {
            Stop-Process -Id $process.ProcessId -Force -ErrorAction Stop
        } catch {
        }
    }

    if ($null -ne $script:watcherProcess) {
        try {
            $script:watcherProcess.Dispose()
        } catch {
        }
        $script:watcherProcess = $null
    }

    if ($processes.Count -gt 0) {
        Write-TrayLog 'Watcher stopped.'
    }
}

function Initialize-SelectionState {
    if ($script:selectionInitialized) {
        return
    }
    if (-not (Test-KdeConnectRunning)) {
        return
    }

    try {
        $devices = @(Get-KdeSyncConnectedDevices -CliPath $script:config.kdeconnectCli)
        Update-KdeSyncSelection `
            -Path $script:config.deviceSelectionPath `
            -ConnectedDevices $devices `
            -SeedAllowlist @($script:config.deviceIds) `
            -AllowAll $script:config.allowAllDevices | Out-Null
        $script:selectionInitialized = $true
        Write-TrayLog "Selection state initialized for $($devices.Count) connected device(s)."
    } catch {
        Write-TrayLog "Selection state initialization failed: $($_.Exception.Message)"
    }
}

function Save-DeviceSelectionFromPanel {
    if (-not $script:selectionInitialized) {
        return
    }

    $state = Get-KdeSyncSelectionState -Path $script:config.deviceSelectionPath
    if ($null -eq $state) {
        if ($script:selectionDevices.Count -eq 0) {
            return
        }
        $devicesToSave = @(
            $script:selectionDevices |
                ForEach-Object {
                    [pscustomobject]@{
                        id       = $_.Id
                        name     = $_.Name
                        selected = [bool]$_.Selected
                    }
                }
        )
        Save-KdeSyncSelectionState -Path $script:config.deviceSelectionPath -Devices $devicesToSave
        return
    }

    $byId = @{}
    foreach ($device in @($state.Devices)) {
        $byId[$device.id] = $device
    }

    foreach ($selection in $script:selectionDevices) {
        if ($byId.ContainsKey($selection.Id)) {
            $byId[$selection.Id].selected = [bool]$selection.Selected
        } else {
            $byId[$selection.Id] = [pscustomobject]@{
                id       = $selection.Id
                name     = $selection.Name
                selected = [bool]$selection.Selected
            }
        }
    }

    Save-KdeSyncSelectionState -Path $script:config.deviceSelectionPath -Devices @($byId.Values)
}

function Update-DeviceSelectionPanel {
    if ($null -eq $script:selectionList) {
        return
    }

    $script:populatingSelection = $true
    try {
        $devices = @()
        if (Test-KdeConnectRunning) {
            try {
                $devices = @(Get-KdeSyncConnectedDevices -CliPath $script:config.kdeconnectCli)
            } catch {
                Write-TrayLog "Could not list connected devices: $($_.Exception.Message)"
            }
        }

        if ($devices.Count -gt 0) {
            try {
                Update-KdeSyncSelection `
                    -Path $script:config.deviceSelectionPath `
                    -ConnectedDevices $devices `
                    -SeedAllowlist @($script:config.deviceIds) `
                    -AllowAll $script:config.allowAllDevices | Out-Null
                $script:selectionInitialized = $true
            } catch {
                Write-TrayLog "Could not refresh selection state: $($_.Exception.Message)"
            }
        }

        $state = Get-KdeSyncSelectionState -Path $script:config.deviceSelectionPath
        $stateById = @{}
        if ($null -ne $state) {
            foreach ($device in @($state.Devices)) {
                $stateById[$device.id] = $device
            }
        }

        $script:selectionList.Items.Clear()
        $script:selectionDevices = @()

        foreach ($device in $devices) {
            $selected = $true
            if ($stateById.ContainsKey($device.Id)) {
                $selected = [bool]$stateById[$device.Id].selected
            }
            $script:selectionDevices += [pscustomobject]@{
                Id       = $device.Id
                Name     = $device.Name
                Selected = $selected
            }
            [void]$script:selectionList.Items.Add($device.Name, $selected)
        }

        if ($devices.Count -eq 0) {
            $script:selectionHeader.Text = 'No connected devices'
            $script:selectionHeader.ForeColor = [System.Drawing.Color]::FromArgb(165, 165, 170)
            $script:selectionSubtitle.Text = 'Open KDE Connect to manage devices.'
        } else {
            $script:selectionHeader.Text = 'Send screenshots to'
            $script:selectionHeader.ForeColor = [System.Drawing.Color]::White
            $script:selectionSubtitle.Text = 'New devices are checked automatically.'
        }

        $selectedCount = @($script:selectionDevices | Where-Object { $_.Selected }).Count
        $script:selectionSummary.Text = "$selectedCount selected"
        $script:selectionSelectAll.Enabled = $devices.Count -gt 0
        $script:selectionClearAll.Enabled = $devices.Count -gt 0
        $script:selectionList.Invalidate()
    } finally {
        $script:populatingSelection = $false
    }
}

function New-DeviceSelectionPanel {
    $script:selectionFont = New-Object System.Drawing.Font('Segoe UI', 9)
    $script:selectionTextBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $script:selectionDividerPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(48, 48, 52), 1)

    $panel = New-Object System.Windows.Forms.Panel
    $panel.Size = New-Object System.Drawing.Size(360, 330)
    $panel.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30)

    $header = New-Object System.Windows.Forms.Label
    $header.AutoSize = $false
    $header.Text = 'Send screenshots to'
    $header.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $header.ForeColor = [System.Drawing.Color]::White
    $header.SetBounds(14, 12, 332, 24)
    $panel.Controls.Add($header)
    $script:selectionHeader = $header

    $subtitle = New-Object System.Windows.Forms.Label
    $subtitle.AutoSize = $false
    $subtitle.Text = 'New devices are checked automatically.'
    $subtitle.Font = New-Object System.Drawing.Font('Segoe UI', 8)
    $subtitle.ForeColor = [System.Drawing.Color]::FromArgb(160, 160, 165)
    $subtitle.SetBounds(14, 38, 332, 18)
    $panel.Controls.Add($subtitle)
    $script:selectionSubtitle = $subtitle

    $list = New-Object System.Windows.Forms.CheckedListBox
    $list.SetBounds(10, 64, 340, 190)
    $list.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30)
    $list.ForeColor = [System.Drawing.Color]::White
    $list.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $list.DrawMode = [System.Windows.Forms.DrawMode]::OwnerDrawFixed
    $list.ItemHeight = 30
    $list.CheckOnClick = $true
    $list.IntegralHeight = $false
    $list.ScrollAlwaysVisible = $false
    $panel.Controls.Add($list)
    $script:selectionList = $list

    $list.add_DrawItem({
        param($sender, $e)
        if ($e.Index -lt 0 -or $e.Index -ge $script:selectionDevices.Count) {
            return
        }

        $device = $script:selectionDevices[$e.Index]
        $checked = $sender.GetItemChecked($e.Index)
        $selected = (([int]$e.State -band [int][System.Windows.Forms.DrawItemState]::Selected) -ne 0)
        $background = if ($selected) { [System.Drawing.Color]::FromArgb(45, 45, 50) } else { [System.Drawing.Color]::FromArgb(30, 30, 30) }

        $backgroundBrush = New-Object System.Drawing.SolidBrush($background)
        $e.Graphics.FillRectangle($backgroundBrush, $e.Bounds)
        $backgroundBrush.Dispose()

        $boxX = $e.Bounds.Left + 8
        $boxY = $e.Bounds.Top + [int](($e.Bounds.Height - 14) / 2)

        if ($checked) {
            $accentBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(76, 194, 255))
            $e.Graphics.FillRectangle($accentBrush, $boxX, $boxY, 14, 14)
            $accentBrush.Dispose()

            $checkPen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 2)
            $checkPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $checkPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
            $points = [System.Drawing.Point[]]@(
                (New-Object System.Drawing.Point(($boxX + 3), ($boxY + 7))),
                (New-Object System.Drawing.Point(($boxX + 6), ($boxY + 10))),
                (New-Object System.Drawing.Point(($boxX + 11), ($boxY + 4)))
            )
            $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $e.Graphics.DrawLines($checkPen, $points)
            $checkPen.Dispose()
        } else {
            $boxPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(112, 112, 118), 1)
            $e.Graphics.DrawRectangle($boxPen, $boxX, $boxY, 14, 14)
            $boxPen.Dispose()
        }

        $e.Graphics.DrawString(
            $device.Name,
            $script:selectionFont,
            $script:selectionTextBrush,
            ($e.Bounds.Left + 32),
            ($e.Bounds.Top + 6)
        )
        $e.Graphics.DrawLine(
            $script:selectionDividerPen,
            ($e.Bounds.Left + 8),
            ($e.Bounds.Bottom - 1),
            ($e.Bounds.Right - 8),
            ($e.Bounds.Bottom - 1)
        )
    })

    $list.add_ItemCheck({
        param($sender, $e)
        if ($script:populatingSelection) {
            return
        }
        if ($e.Index -lt 0 -or $e.Index -ge $script:selectionDevices.Count) {
            return
        }

        $checked = ($e.NewValue -eq [System.Windows.Forms.CheckState]::Checked)
        $script:selectionDevices[$e.Index].Selected = $checked
        Save-DeviceSelectionFromPanel
        $selectedCount = @($script:selectionDevices | Where-Object { $_.Selected }).Count
        $script:selectionSummary.Text = "$selectedCount selected"
        Write-TrayLog "Device selection changed: $($script:selectionDevices[$e.Index].Name) = $checked"
        $sender.Invalidate()
    })

    $selectAll = New-Object System.Windows.Forms.Button
    $selectAll.Text = 'Select all'
    $selectAll.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $selectAll.SetBounds(12, 264, 92, 28)
    $selectAll.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $selectAll.BackColor = [System.Drawing.Color]::FromArgb(42, 42, 46)
    $selectAll.ForeColor = [System.Drawing.Color]::White
    $selectAll.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(64, 64, 70)
    $selectAll.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(52, 52, 58)
    $selectAll.UseVisualStyleBackColor = $false
    $selectAll.Add_Click({
        $script:populatingSelection = $true
        try {
            for ($i = 0; $i -lt $script:selectionList.Items.Count; $i++) {
                $script:selectionList.SetItemChecked($i, $true)
                $script:selectionDevices[$i].Selected = $true
            }
        } finally {
            $script:populatingSelection = $false
        }
        Save-DeviceSelectionFromPanel
        $script:selectionSummary.Text = "$($script:selectionDevices.Count) selected"
        $script:selectionList.Invalidate()
        Write-TrayLog 'All connected devices selected.'
    })
    $panel.Controls.Add($selectAll)
    $script:selectionSelectAll = $selectAll

    $clearAll = New-Object System.Windows.Forms.Button
    $clearAll.Text = 'Clear all'
    $clearAll.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $clearAll.SetBounds(110, 264, 92, 28)
    $clearAll.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $clearAll.BackColor = [System.Drawing.Color]::FromArgb(42, 42, 46)
    $clearAll.ForeColor = [System.Drawing.Color]::White
    $clearAll.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(64, 64, 70)
    $clearAll.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(52, 52, 58)
    $clearAll.UseVisualStyleBackColor = $false
    $clearAll.Add_Click({
        $script:populatingSelection = $true
        try {
            for ($i = 0; $i -lt $script:selectionList.Items.Count; $i++) {
                $script:selectionList.SetItemChecked($i, $false)
                $script:selectionDevices[$i].Selected = $false
            }
        } finally {
            $script:populatingSelection = $false
        }
        Save-DeviceSelectionFromPanel
        $script:selectionSummary.Text = '0 selected'
        $script:selectionList.Invalidate()
        Write-TrayLog 'All connected devices cleared.'
    })
    $panel.Controls.Add($clearAll)
    $script:selectionClearAll = $clearAll

    $summary = New-Object System.Windows.Forms.Label
    $summary.AutoSize = $false
    $summary.Text = '0 selected'
    $summary.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $summary.ForeColor = [System.Drawing.Color]::FromArgb(205, 205, 210)
    $summary.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $summary.SetBounds(210, 268, 138, 20)
    $panel.Controls.Add($summary)
    $script:selectionSummary = $summary

    $footer = New-Object System.Windows.Forms.Label
    $footer.AutoSize = $false
    $footer.Text = 'Only currently connected devices are shown.'
    $footer.Font = New-Object System.Drawing.Font('Segoe UI', 8)
    $footer.ForeColor = [System.Drawing.Color]::FromArgb(140, 140, 145)
    $footer.SetBounds(14, 302, 332, 18)
    $panel.Controls.Add($footer)

    $controlHost = New-Object System.Windows.Forms.ToolStripControlHost($panel)
    $controlHost.AutoSize = $false
    $controlHost.Size = $panel.Size
    $controlHost.Margin = New-Object System.Windows.Forms.Padding(0)
    $controlHost.Padding = New-Object System.Windows.Forms.Padding(0)
    $controlHost.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30)
    $script:selectionPanel = $panel
    return $controlHost
}

function Update-TrayState {
    Initialize-SelectionState

    $kdeRunning = Test-KdeConnectRunning
    $watcherProcesses = @(Get-WatcherProcesses)

    if ($kdeRunning -and $watcherProcesses.Count -eq 0) {
        Start-Watcher
    } elseif (-not $kdeRunning -and $watcherProcesses.Count -gt 0) {
        Stop-Watcher
    }

    $watcherProcesses = @(Get-WatcherProcesses)
    $paused = Test-Path -LiteralPath $script:config.pauseFile

    if (-not $kdeRunning) {
        $status = 'KDE Connect not running'
    } elseif ($paused) {
        $status = 'Paused'
    } elseif ($watcherProcesses.Count -gt 0) {
        $status = 'Running'
    } else {
        $status = 'Starting'
    }

    $script:statusItem.Text = "Status: $status"
    $script:pauseItem.Text = if ($paused) { 'Resume screenshot sync' } else { 'Pause screenshot sync' }
    $script:notify.Text = "KDE Screenshot Sync - $status"
}

function Open-TextFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType File -Path $Path -Force | Out-Null
    }
    Start-Process -FilePath 'notepad.exe' -ArgumentList "`"$Path`""
}

try {
    Import-Module $modulePath -Force
    $script:config = Get-KdeSyncConfig -Path $ConfigPath
} catch {
    [System.Windows.Forms.MessageBox]::Show(
        "KDE Screenshot Sync could not start:`n`n$($_.Exception.Message)",
        'KDE Screenshot Sync',
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
    exit 1
}

if ($ShowDevicePanel) {
    [void](New-DeviceSelectionPanel)
    Update-DeviceSelectionPanel
    $previewForm = New-Object System.Windows.Forms.Form
    $previewForm.Text = 'KDE Screenshot Sync - Devices'
    $previewForm.ClientSize = $script:selectionPanel.Size
    $previewForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $previewForm.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $previewForm.MaximizeBox = $false
    $previewForm.MinimizeBox = $false
    $previewForm.TopMost = $true
    $script:selectionPanel.Dock = [System.Windows.Forms.DockStyle]::Fill
    $previewForm.Controls.Add($script:selectionPanel)
    $previewForm.ShowDialog() | Out-Null
    $previewForm.Dispose()
    exit 0
}

$script:mutex = New-Object System.Threading.Mutex($false, $MutexName)
$mutexAcquired = $false
try {
    try {
        $mutexAcquired = $script:mutex.WaitOne(0)
    } catch [System.Threading.AbandonedMutexException] {
        $mutexAcquired = $true
    }

    if (-not $mutexAcquired) {
        exit 0
    }

    Write-TrayLog 'Tray supervisor started.'

    $iconCandidates = @(
        (Join-Path $PSScriptRoot 'assets\tray.ico'),
        (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\tray.ico'),
        (Join-Path $PSScriptRoot 'assets\icon.ico'),
        (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\icon.ico'),
        (Join-Path $PSScriptRoot 'icon.ico'),
        'C:\Program Files\KDE Connect\icon.ico'
    )
    $iconPath = $iconCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($null -ne $iconPath) {
        $icon = New-Object System.Drawing.Icon($iconPath)
    } else {
        $icon = [System.Drawing.SystemIcons]::Application
    }

    $script:notify = New-Object System.Windows.Forms.NotifyIcon
    $script:notify.Icon = $icon
    $script:notify.Text = 'KDE Screenshot Sync'
    $script:notify.Visible = $true

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.Renderer = $script:renderer
    $menu.BackColor = [System.Drawing.Color]::FromArgb(28, 28, 30)
    $menu.ForeColor = [System.Drawing.Color]::White

    $script:titleLabel = New-Object System.Windows.Forms.ToolStripLabel
    $script:titleLabel.Text = 'KDE Screenshot Sync'
    $script:titleLabel.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
    $script:titleLabel.ForeColor = [System.Drawing.Color]::White
    $script:titleLabel.Padding = New-Object System.Windows.Forms.Padding(4, 6, 4, 2)
    [void]$menu.Items.Add($script:titleLabel)

    $script:statusItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $script:statusItem.Enabled = $false
    $script:statusItem.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    [void]$menu.Items.Add($script:statusItem)

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $selectItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $selectItem.Text = 'Select devices'
    $selectionHost = New-DeviceSelectionPanel
    [void]$selectItem.DropDownItems.Add($selectionHost)
    $selectItem.DropDown.Renderer = $script:renderer
    $selectItem.DropDown.BackColor = [System.Drawing.Color]::FromArgb(28, 28, 30)
    $selectItem.DropDown.ForeColor = [System.Drawing.Color]::White
    $selectItem.add_DropDownOpening({
        try {
            Update-DeviceSelectionPanel
        } catch {
            Write-TrayLog "Device panel open failed: $($_.Exception.Message)"
        }
    })
    [void]$menu.Items.Add($selectItem)

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $script:pauseItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $script:pauseItem.add_Click({
        try {
            if (Test-Path -LiteralPath $script:config.pauseFile) {
                Remove-Item -LiteralPath $script:config.pauseFile -Force
                Write-TrayLog 'Resumed via tray menu.'
            } else {
                New-Item -ItemType File -Path $script:config.pauseFile -Force | Out-Null
                Write-TrayLog 'Paused via tray menu.'
            }
            Update-TrayState
        } catch {
            Write-TrayLog "Pause toggle failed: $($_.Exception.Message)"
        }
    })
    [void]$menu.Items.Add($script:pauseItem)

    $logItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $logItem.Text = 'Open log'
    $logItem.add_Click({
        try {
            Open-TextFile -Path $script:config.logPath
        } catch {
            Write-TrayLog "Open log failed: $($_.Exception.Message)"
        }
    })
    [void]$menu.Items.Add($logItem)

    $configItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $configItem.Text = 'Open config'
    $configItem.add_Click({
        try {
            Open-TextFile -Path $ConfigPath
        } catch {
            Write-TrayLog "Open config failed: $($_.Exception.Message)"
        }
    })
    [void]$menu.Items.Add($configItem)

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $restartItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $restartItem.Text = 'Restart watcher'
    $restartItem.add_Click({
        try {
            Stop-Watcher
            Start-Watcher
            Update-TrayState
        } catch {
            Write-TrayLog "Restart watcher failed: $($_.Exception.Message)"
        }
    })
    [void]$menu.Items.Add($restartItem)

    $exitItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $exitItem.Text = 'Exit'
    $exitItem.add_Click({
        try {
            Stop-Watcher
            Write-TrayLog 'Tray supervisor exiting.'
            $script:notify.Visible = $false
            $script:context.ExitThread()
        } catch {
            $script:context.ExitThread()
        }
    })
    [void]$menu.Items.Add($exitItem)

    $script:notify.ContextMenuStrip = $menu
    $script:notify.add_DoubleClick({
        try {
            Open-TextFile -Path $script:config.logPath
        } catch {
        }
    })

    $script:context = New-Object System.Windows.Forms.ApplicationContext
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 2000
    $timer.add_Tick({
        try {
            Update-TrayState
        } catch {
            Write-TrayLog "Tray update failed: $($_.Exception.Message)"
        }
    })
    $timer.Start()

    Update-TrayState
    [System.Windows.Forms.Application]::Run($script:context)

    $timer.Stop()
    $timer.Dispose()
    if ($null -ne $script:notify) {
        $script:notify.Visible = $false
        $script:notify.Dispose()
    }

    Write-TrayLog 'Tray supervisor stopped.'
    exit 0
} finally {
    if ($mutexAcquired) {
        try { $script:mutex.ReleaseMutex() } catch { }
    }
    if ($null -ne $script:mutex) {
        $script:mutex.Dispose()
    }
}
