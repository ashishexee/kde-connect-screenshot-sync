# Configuration

The app reads `config.json` from the installed application folder. If it is
missing, `Install-KdeScreenshotSync.ps1` creates it from `config.example.json`.

Environment variables in paths are expanded, for example `%ProgramFiles%` and
`%USERPROFILE%`.

| Field | Default | Meaning |
|---|---|---|
| `kdeconnectCli` | `%ProgramFiles%\KDE Connect\bin\kdeconnect-cli.exe` | KDE Connect CLI path. |
| `screenshotDir` | `%USERPROFILE%\Pictures\Screenshots` | Folder to watch. |
| `deviceIds` | `[]` | Seed selection for first run. |
| `allowAllDevices` | `false` | Select every reachable device. |
| `deviceSelectionPath` | next to app | JSON selection file. |
| `extensions` | `.png`, `.jpg`, `.jpeg` | File types to send. |
| `pollMilliseconds` | `200` | Folder polling interval. |
| `fileReadyTimeoutSeconds` | `20` | Maximum wait for a stable file. |
| `stableChecks` | `2` | Stable size checks. |
| `checkIntervalMs` | `100` | Delay between stability checks. |
| `retryCount` | `2` | Retries per device. |
| `retryDelaySeconds` | `3` | Delay between retries. |
| `logPath` | next to app | Log file. |
| `pauseFile` | next to app | Pause flag. |
| `logMaxBytes` | `2097152` | Log rotation threshold. |

## Device selection file

`selected-devices.json` remembers the tray panel ticks:

```json
{
  "devices": [
    { "id": "11111111111111111111111111111111", "name": "Test Phone", "selected": false },
    { "id": "22222222222222222222222222222222", "name": "Test Tablet", "selected": true }
  ]
}
```

- Only selected devices receive screenshots.
- Newly connected devices are added selected.
- Offline devices stay in the file with their previous choice.
- Deleting the file causes the next tray initialization to seed it again.

## After editing config

Restart the tray task:

```powershell
Stop-ScheduledTask -TaskName 'KDE Screenshot Sync'
Start-ScheduledTask -TaskName 'KDE Screenshot Sync'
```

Or re-run `Install-KdeScreenshotSync.ps1`, which stops the old instance first.
