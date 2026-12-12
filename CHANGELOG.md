# Changelog

All notable changes to this project are documented in this file.

## [Unreleased]

### Fixed
- Removed unsupported `matrix` context expressions from the CI step-level `shell` property by splitting Windows PowerShell 5.1 and PowerShell 7 validation into independent jobs.
- Added a workflow configuration guard to detect a regression to matrix-based shell selection.
- Scoped GitHub Release write permission to the publish job only.
- Updated English and Persian README documentation and the GitHub Actions recovery guide.

## [8.0.0] - 2026-12-12

### Added
- Live side-by-side component monitor in the main menu.
- Installed-version and status detection for Claude Code, OmniRoute, Node.js, npm, WinGet, Git for Windows, PowerShell, and the local OmniRoute API.
- Monitor refresh shortcut (`R`) and detailed monitor menu option.
- Individual component install, update, reinstall, and uninstall operations.
- User-data backup and restore with manifest metadata, SHA-256 verification, pre-restore safety backup, and rollback attempt.
- Network diagnostics with structured JSON reporting.

### Changed
- WinGet is the primary fresh-install route for Claude Code.
- Added bounded WinGet retries and backoff for transient failures.
- A working WinGet installation is accepted when the catalog is behind the latest upstream release; stale catalog data is reported as a warning rather than a failed installation.
- Existing Native, WinGet, and npm installations preserve their installation channel where possible.
- Direct binary fallback validates its SHA-256 and executable version before replacing an existing Native binary.
- Safe one-click setup retains user data and avoids destructive cleanup.

### Preserved
- Full interactive manager menu and one-click launcher.
- PATH repair, diagnostics, online version audit, local dashboard launcher, and OmniRoute runtime check.
- Logs, reports, temporary download storage, and user-data safety mechanisms.
