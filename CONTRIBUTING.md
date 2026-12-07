# Contributing

Thanks for considering a contribution.

## Requirements

- Windows 10/11 x64
- Windows PowerShell 5.1
- KDE Connect for Windows installed
- Pester 3.4.0 for the current test suite
- Inno Setup 6 only if you are building the installer

## Development

```powershell
git clone https://github.com/ashishexee/kde-connect-screenshot-sync.git
cd kde-connect-screenshot-sync
Invoke-Pester -Path .\tests -Verbose
```

Run the app from source:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\Install-KdeScreenshotSync.ps1
```

## Pull requests

- Keep changes focused and explain the user-facing effect.
- Add or update Pester tests for behavior changes.
- Run the full test suite before opening a PR.
- Do not commit personal device IDs, device names, local paths, logs, config files, or screenshots.
- Do not commit KDE Connect binaries or KDE assets.
- Update `CHANGELOG.md` for user-facing changes.

## Commit style

Use short, imperative commit messages, for example:

- `Add device selection panel`
- `Fix partial screenshot sends`
- `Document KDE Connect lifecycle`

## Reporting bugs

Use the GitHub issue template and include:

- Windows version
- KDE Connect version
- Whether the device shows as paired and reachable
- Relevant `sync.log` lines with personal data removed
