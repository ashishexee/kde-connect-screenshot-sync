# Troubleshooting

## The tray icon is missing

- Check the overflow area (`^`) in the notification area.
- Check the scheduled task:

```powershell
Get-ScheduledTask -TaskName 'KDE Screenshot Sync' | Select-Object TaskName, State
```

- Check the log for `[tray]` lines:

```text
%LOCALAPPDATA%\KdeScreenshotSync\sync.log
```

- Relaunch from the Start Menu shortcut **KDE Screenshot Sync**.

## No devices in Select devices

- KDE Connect must be running.
- The device must be paired and currently reachable.
- The KDE Connect Share plugin must be enabled on the device.
- Offline devices are not shown; they keep their previous tick.

## Screenshots are not arriving

- Check that KDE Connect shows the device as paired and reachable.
- Check the log for `Queued:` or `FAILED:` lines.
- `Queued` means KDE Connect accepted the file, not that the device finished saving it.
- Check the device notification/Downloads folder.
- If KDE Connect was closed when the screenshot was taken, the watcher was stopped by design.
- Screenshots already in the folder before the watcher starts are ignored.

## The app says “KDE Connect not running”

Start KDE Connect. The tray supervisor will restart the watcher automatically.

## SmartScreen or antivirus warning

Release installers are currently unsigned. Verify the release SHA256. If your
antivirus blocks hidden PowerShell, allow the app or run the scripts visibly once
to inspect the log.

## Reset the device selection

Use **Select devices** in the tray. To reset completely, close the tray, delete
`selected-devices.json`, and restart the app. The next initialization seeds from
`deviceIds` or all currently connected devices.
