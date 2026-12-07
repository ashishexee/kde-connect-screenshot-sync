# Architecture

KDE Connect Screenshot Sync is a Windows tray companion for KDE Connect.

## Components

```text
KdeScreenshotSyncTray.vbs
  └─ launches KdeScreenshotSyncTray.ps1 hidden (STA)

KdeScreenshotSyncTray.ps1
  ├─ NotifyIcon + dark tray menu
  ├─ Select devices side panel
  ├─ starts/stops KdeScreenshotSync.ps1
  └─ tracks kdeconnect-indicator.exe

KdeScreenshotSync.ps1
  ├─ loads config.json
  ├─ single-instance mutex
  └─ runs KdeScreenshotSync.psm1

KdeScreenshotSync.psm1
  ├─ config + logging
  ├─ screenshot detection + stability
  ├─ device discovery + selection JSON
  ├─ kdeconnect-cli invocation
  └─ watcher loop
```

## Lifecycle

1. The scheduled task starts `KdeScreenshotSyncTray.vbs` at logon after a delay.
2. The VBS starts the tray supervisor with a hidden PowerShell window.
3. The tray supervisor reads `config.json` and creates the initial
   `selected-devices.json` from connected KDE Connect devices.
4. While `kdeconnect-indicator.exe` is running, the supervisor starts the watcher
   as a hidden child process.
5. When KDE Connect exits, the supervisor stops the watcher.
6. The supervisor stays in the notification area so it can restart the watcher
   when KDE Connect comes back.
7. **Exit** stops the watcher and removes the tray icon.

## Screenshot flow

1. Poll `screenshotDir` every `pollMilliseconds`.
2. Find image files newer than the last scan that are not already processed.
3. Open the file with `FileShare.Read`, wait for a stable size, and keep the
   handle open through the send.
4. Read selected device IDs from `selected-devices.json`.
5. Intersect with reachable KDE Connect devices.
6. For each device, run:

```text
kdeconnect-cli -d <device-id> --share "<screenshot>"
```

7. Capture stdout/stderr, retry on failure, and log the result.
8. Mark the file with its final size and timestamp signature.

## Failure behavior

- KDE Connect not running: watcher is not started.
- No selected device reachable: file is skipped and logged.
- File still being written: wait up to `fileReadyTimeoutSeconds`.
- CLI nonzero exit: retry `retryCount` times.
- Unexpected error: log `ERROR:` and keep the watcher alive.
