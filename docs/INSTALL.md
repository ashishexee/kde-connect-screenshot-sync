# Installation

## Requirements

- Windows 10/11 x64
- KDE Connect for Windows installed and running
- At least one paired device
- KDE Connect Share plugin enabled on the receiving device
- Windows PowerShell 5.1 (included with Windows)

## Installer

Download `KdeConnectScreenshotSync-Setup-<version>.exe` from the latest release
and run it. The installer is per-user and installs to:

```text
%LOCALAPPDATA%\KdeScreenshotSync
```

It registers the scheduled task, creates the Start Menu shortcut, and starts the
tray supervisor.

The installer is unsigned. SmartScreen may warn. Verify the release SHA256 if you
want to check the download.

## Portable ZIP

1. Extract `KdeConnectScreenshotSync-<version>-portable.zip`.
2. Open PowerShell in the extracted folder.
3. Run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-KdeScreenshotSync.ps1
```

## From source

```powershell
git clone https://github.com/ashishexee/kde-connect-screenshot-sync.git
cd kde-connect-screenshot-sync
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\Install-KdeScreenshotSync.ps1
```

## First run

1. Start KDE Connect and pair your device.
2. Install this app.
3. Open the tray icon.
4. Hover **Select devices** and tick the devices you want.
5. Take a screenshot.

The first time KDE Connect is detected, all currently connected devices are
ticked. New devices are ticked by default.

## Uninstall

Use the installer uninstaller or:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-KdeScreenshotSync.ps1
```
