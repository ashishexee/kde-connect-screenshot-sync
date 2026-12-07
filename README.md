<p align="center">
  <img src="assets/logo.png" width="140" alt="KDE Connect Screenshot Sync logo">
</p>

# KDE Connect Screenshot Sync

**Take a screenshot on Windows. It lands on your chosen KDE Connect phone or tablet in about a second — no Send File dialog, no file picker, no dragging.**

[![CI](https://github.com/ashishexee/kde-connect-screenshot-sync/actions/workflows/ci.yml/badge.svg)](https://github.com/ashishexee/kde-connect-screenshot-sync/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/ashishexee/kde-connect-screenshot-sync)](https://github.com/ashishexee/kde-connect-screenshot-sync/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Platform: Windows 10/11](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D4)

> **Windows 10/11 x64 only.**
>
> **KDE Connect for Windows must be installed and running.** This is a companion utility, not a replacement for KDE Connect. It does not bundle KDE Connect and does not modify your pairing.

## Features

- Watches your Windows Screenshots folder and sends new screenshots automatically.
- Dark-only tray UI with a **Select devices** side panel.
- Tick exactly which connected devices receive screenshots.
- Newly connected devices are ticked by default.
- Selection is saved immediately and remembered across restarts.
- Pause/resume from the tray or `Pause.cmd`/`Resume.cmd`.
- Watcher starts only while KDE Connect is running; it stops when KDE Connect exits.
- Small tray supervisor stays available to restart the watcher when KDE Connect comes back.
- No terminal window.
- No cloud service, no account, no telemetry. Files go through your existing KDE Connect connection.
- 200 ms polling with a file-stability check so partially written screenshots are not sent.

## Requirements

- **Windows 10 or Windows 11, 64-bit.**
- **KDE Connect for Windows installed and running.** Download it from [kdeconnect.kde.org](https://kdeconnect.kde.org/).
- At least one device paired in KDE Connect.
- The KDE Connect **Share** plugin enabled on the receiving device.
- Windows PowerShell 5.1 (included with Windows 10/11). No separate .NET install is required.

The app uses the official `kdeconnect-cli.exe` from your installed KDE Connect. It does not include KDE Connect itself.

## Install

### Option 1 — Installer (recommended)

1. Install KDE Connect for Windows and pair your device(s).
2. Download the latest `KdeConnectScreenshotSync-Setup-x.y.z.exe` from [Releases](https://github.com/ashishexee/kde-connect-screenshot-sync/releases/latest).
3. Run the installer. It installs per-user and does not require administrator rights.
4. Open the tray icon and choose **Select devices** if you want to change the defaults.
5. Take a screenshot.

The installer is currently unsigned, so Windows SmartScreen may warn. Verify the SHA256 checksum from the release assets if you want to be certain of the download.

### Option 2 — Portable ZIP

1. Download and extract `KdeConnectScreenshotSync-x.y.z-portable.zip`.
2. Open PowerShell in the extracted folder.
3. Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-KdeScreenshotSync.ps1
```

The portable package still uses Windows PowerShell 5.1.

### Option 3 — From source

```powershell
git clone https://github.com/ashishexee/kde-connect-screenshot-sync.git
cd kde-connect-screenshot-sync
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\Install-KdeScreenshotSync.ps1
```

## Quick start

1. Pair your phone/tablet in KDE Connect.
2. Install this app.
3. Right-click the **KDE Screenshot Sync** tray icon.
4. Hover **Select devices** and tick the devices you want.
5. Take a screenshot with Snipping Tool, `Win+Shift+S`, or `PrtScn`.
6. The screenshot is sent automatically.

## How it works

```text
Screenshot saved
      ↓
%USERPROFILE%\Pictures\Screenshots
      ↓
Screenshot watcher (200 ms poll)
      ↓
Wait for stable file + selected devices
      ↓
kdeconnect-cli -d <device-id> --share "<file>"
      ↓
Phone / tablet
```

Only selected devices that are currently reachable receive the file.

## Device selection

Hover **Select devices** in the tray menu to open the dark side panel.

- Tick a device to send screenshots to it.
- Untick it to stop.
- Changes are saved immediately to `selected-devices.json`.
- Newly connected devices are ticked by default.
- **Select all** and **Clear all** apply to the currently connected devices.
- Offline devices are not shown, but their previous tick is remembered.

## KDE Connect lifecycle

- The watcher starts only while `kdeconnect-indicator.exe` is running.
- If you quit KDE Connect, the watcher is destroyed.
- The small tray supervisor stays in the notification area so it can restart the watcher when you reopen KDE Connect.
- Choosing **Exit** stops everything and removes the tray icon. Relaunch it from the Start Menu shortcut **KDE Screenshot Sync**.
- No console/terminal window is created.

## Configuration

The app creates `config.json` next to the installed scripts. `config.example.json` is included in the repository.

| Field | Meaning |
|---|---|
| `kdeconnectCli` | Full path to `kdeconnect-cli.exe`. Environment variables such as `%ProgramFiles%` are expanded. |
| `screenshotDir` | Folder to watch. Defaults to your Pictures\Screenshots folder in the example config. |
| `deviceIds` | Seed allowlist used only when the selection file does not exist yet. |
| `allowAllDevices` | Set to `true` only if you intentionally want every reachable device selected. Default `false`. |
| `deviceSelectionPath` | JSON file that remembers the tray menu selection. Defaults next to the app. |
| `extensions` | File types to send. |
| `pollMilliseconds` | Screenshot folder polling interval. Current default: `200`. |
| `fileReadyTimeoutSeconds` | How long to wait for a file to finish writing. |
| `stableChecks` | Number of stable size checks before sending. |
| `checkIntervalMs` | Delay between file-readiness checks. Current default: `100`. |
| `retryCount` | Retries per device after a CLI failure. |
| `retryDelaySeconds` | Delay between retries. |
| `logPath` | Log file location. Defaults next to the app. |
| `pauseFile` | Pause flag location. Defaults next to the app. |
| `logMaxBytes` | Rotate the log when it grows beyond this size. |

Example `config.example.json`:

```json
{
  "kdeconnectCli": "%ProgramFiles%\\KDE Connect\\bin\\kdeconnect-cli.exe",
  "screenshotDir": "%USERPROFILE%\\Pictures\\Screenshots",
  "deviceIds": [],
  "allowAllDevices": false,
  "extensions": [".png", ".jpg", ".jpeg"],
  "pollMilliseconds": 200,
  "fileReadyTimeoutSeconds": 20,
  "stableChecks": 2,
  "checkIntervalMs": 100,
  "retryCount": 2,
  "retryDelaySeconds": 3,
  "logMaxBytes": 2097152
}
```

On first run, all currently connected devices are ticked. New devices are ticked by default. Use the tray panel to change this.

## Logs and troubleshooting

Open the log from the tray menu, or inspect:

```text
%LOCALAPPDATA%\KdeScreenshotSync\sync.log
```

Log lines:

- `Queued:` — KDE Connect accepted the file for that device.
- `FAILED:` — the CLI call failed after retries.
- `No target devices reachable` — no selected device was online, or no selection exists yet.
- `File not ready` — the screenshot was still being written or locked.
- `Paused` — the pause flag exists.
- `ERROR:` — an unexpected CLI/config problem; the watcher keeps running.
- `[tray]` — tray supervisor lifecycle events.

`Queued` means the file was handed to KDE Connect, not that the device has finished saving it.

Common checks:

- KDE Connect must show the target device as **paired and reachable**.
- The tray menu's **Select devices** panel shows only currently connected devices.
- If you quit KDE Connect, the watcher stops by design. Reopen KDE Connect to restart it.
- If the tray icon is missing, check `Get-ScheduledTask -TaskName 'KDE Screenshot Sync'` and the `[tray]` log lines. Relaunch from the Start Menu shortcut.
- Windows may hide new tray icons in the `^` overflow.
- Screenshots taken before the watcher starts are ignored; only new files are sent.
- Screenshots that stay on the clipboard and never become files are not captured.
- If you annotate a screenshot, KDE Connect may receive the original auto-saved file.

## Privacy and security

- Screenshots go only to the devices you tick and only through your existing paired KDE Connect connection.
- No cloud service, no account, and no telemetry.
- The log records screenshot filenames and device IDs. Treat it as private.
- Pause sending when handling passwords, private messages, or other sensitive material.
- The app does not bundle KDE Connect and does not modify pairing.

## Uninstall

Run the installer's uninstaller, or:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-KdeScreenshotSync.ps1
```

This stops the tray/watcher, removes the scheduled task and Start Menu shortcut, and clears the pause flag. Remove `%LOCALAPPDATA%\KdeScreenshotSync` manually if you also want to delete the config, selection, and logs.

## Build from source

Tests use Pester 3.4.0 and Windows PowerShell 5.1:

```powershell
Invoke-Pester -Path .\tests -Verbose
```

Build the installer and portable ZIP (requires Inno Setup 6):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\packaging\build-release.ps1 -Version 0.1.0
```

Release artifacts are written to `artifacts/`:

- `KdeConnectScreenshotSync-Setup-<version>.exe`
- `KdeConnectScreenshotSync-<version>-portable.zip`
- `SHA256SUMS.txt`

## Credits

Built on top of **KDE Connect**, the open-source device integration project by KDE.

- KDE Connect: https://kdeconnect.kde.org/
- KDE Connect source: https://invent.kde.org/network/kdeconnect-kde
- KDE e.V.: https://ev.kde.org/

This project is independent and is not affiliated with, endorsed by, or sponsored by KDE. KDE Connect is a trademark of KDE e.V.

## License

This project's own code is released under the [MIT License](LICENSE).

KDE Connect itself is not bundled with this project and remains under its own license. See the KDE Connect project for details.
