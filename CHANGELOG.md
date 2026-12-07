# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.3] - 2026-12-07

### Changed

- Added a dedicated multi-size tray icon with a simplified blue sync mark so the notification-area icon stays legible at 16/20/24/32 px.
- Kept the phone + sync brand icon for the README, installer, and Start Menu.

## [0.1.2] - 2026-12-07

### Fixed

- Include the full icon asset set (`icon.ico`, `icon.png`, `logo.png`) in the installer and portable package so the bundled README renders correctly offline.

## [0.1.1] - 2026-12-07

### Changed

- Updated the application icon to the phone + sync mark used by the tray, installer, and README.

## [0.1.0] - 2026-12-07

### Added

- Automatic screenshot-to-KDE-Connect sync for Windows.
- Dark-only tray supervisor with a **Select devices** side panel.
- Per-device checkboxes, Select all, Clear all, and saved device selection.
- New connected devices ticked by default.
- Pause/resume from the tray or `Pause.cmd`/`Resume.cmd`.
- Watcher lifecycle tied to KDE Connect (`kdeconnect-indicator.exe`).
- 200 ms screenshot polling with file-stability checks.
- Per-device retries and detailed `sync.log` output.
- Inno Setup installer and portable ZIP packaging.
- Pester test suite and GitHub Actions CI.
- MIT license, KDE Connect credits, and Windows-only documentation.
