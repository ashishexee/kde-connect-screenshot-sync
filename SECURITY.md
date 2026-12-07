# Security Policy

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private
security advisory feature:

https://github.com/ashishexee/kde-connect-screenshot-sync/security/advisories/new

Include:

- a description of the issue
- steps to reproduce
- the affected version
- any suggested fix

## Scope

This project is a local Windows companion for KDE Connect. It:

- reads files from the configured screenshots folder
- sends them to selected paired devices through the installed `kdeconnect-cli`
- stores config, selection, and logs under `%LOCALAPPDATA%\KdeScreenshotSync`
- does not run a network server, cloud service, or telemetry endpoint

KDE Connect itself is a separate project. Report KDE Connect vulnerabilities to
the KDE security team.
