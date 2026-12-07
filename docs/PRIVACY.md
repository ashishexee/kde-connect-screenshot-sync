# Privacy

KDE Connect Screenshot Sync is local-only.

- It reads image files from the configured screenshots folder.
- It sends them only to selected devices through the installed KDE Connect CLI.
- It does not run a cloud service, account system, telemetry endpoint, or analytics.
- It does not capture the clipboard.
- It stores config, selection, and logs under `%LOCALAPPDATA%\KdeScreenshotSync`.
- Logs contain screenshot filenames and device IDs. Treat the log as private.
- Use **Pause** before handling passwords, private messages, or other sensitive material.

KDE Connect handles the encrypted transport and pairing. Review KDE Connect's
own privacy and security documentation for details about the device connection.
