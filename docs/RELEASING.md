# Releasing

## Versioning

Use Semantic Versioning and tags of the form `v0.1.0`.

## Local build

Install Inno Setup 6, then run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\packaging\build-release.ps1 -Version 0.1.0
```

Artifacts are written to `artifacts/`:

- `KdeConnectScreenshotSync-Setup-0.1.0.exe`
- `KdeConnectScreenshotSync-0.1.0-portable.zip`
- `SHA256SUMS.txt`

## GitHub release

1. Update `CHANGELOG.md`.
2. Commit and push `main`.
3. Create and push an annotated tag:

```powershell
git tag -a v0.1.0 -m "v0.1.0"
git push origin v0.1.0
```

The `release.yml` workflow runs tests, builds the installer and portable ZIP,
generates checksums, and publishes the GitHub Release.

## Verify a release

- Download every asset.
- Compare SHA256 against `SHA256SUMS.txt`.
- Test install, upgrade, and uninstall on a clean Windows profile.
- Verify KDE Connect credit and Windows-only wording in the README.
