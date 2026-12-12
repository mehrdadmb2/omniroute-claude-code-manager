<div align="center">

# OmniRoute + Claude Code Manager

**A Windows PowerShell control center for installing, maintaining, monitoring, and safely backing up OmniRoute and Claude Code CLI.**

[![Release](https://img.shields.io/github/v/release/mehrdadmb2/omniroute-claude-code-manager?display_name=tag)](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest)
[![CI](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/ci.yml/badge.svg)](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/ci.yml)
[![Release workflow](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/release.yml/badge.svg)](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Windows](https://img.shields.io/badge/platform-Windows-0078D6?logo=windows)](https://www.microsoft.com/windows)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell)](https://learn.microsoft.com/powershell/)

[فارسی](README.fa.md) · [Latest release](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest) · [Report a bug](https://github.com/mehrdadmb2/omniroute-claude-code-manager/issues)

</div>

---

## Overview

OmniRoute + Claude Code Manager is an **unofficial Windows utility** built with Windows PowerShell 5.1. It provides one place to install and update OmniRoute and Claude Code CLI, inspect the local toolchain, diagnose common network/download failures, and protect user data before maintenance operations.

> **Current application version:** `8.0.0` — see [`VERSION.txt`](VERSION.txt) and [`CHANGELOG.md`](CHANGELOG.md).

## Features

- **Live component monitor:** locally detected versions and status for Claude Code, OmniRoute, Node.js, npm, WinGet, Git for Windows, PowerShell, and the local OmniRoute API.
- **WinGet-first Claude installation:** retries transient failures with bounded delays and accepts a usable WinGet version even when its catalog is behind the latest upstream release.
- **Installation-channel awareness:** attempts to update an existing Native, WinGet, or npm installation through its existing channel to reduce duplicate CLI entries and PATH conflicts.
- **Verified fallback routes:** official versioned Claude binary with SHA-256 verification, validated official bootstrap installers, and npm as a final compatibility path.
- **Individual component operations:** install, update, reinstall, and uninstall supported components separately.
- **Backup and restore:** backup manifests, file metadata, SHA-256 verification, a pre-restore safety copy, and a rollback attempt if restoration fails.
- **Network diagnostics:** DNS/HTTPS checks for key installation endpoints with JSON reports.
- **Safe one-click setup:** non-interactive setup that preserves user data and avoids the destructive clean-reinstall route.
- **Logs and reports:** timestamped operation logs and structured diagnostic reports.

## Download and run

1. Open [GitHub Releases](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest).
2. Download `OmniRoute-Claude-Code-Manager-<version>.zip` and optionally `SHA256SUMS.txt`.
3. Extract the archive to a normal folder. Do not run it from the ZIP preview.
4. Double-click `Run-Manager.cmd` to open the full menu and component monitor.
5. Press `R` in the main menu to refresh the monitor.

For unattended safe setup, use `OneClick-Install.cmd`. For an alternate full-menu launcher, use `Advanced-Manager.cmd`.

### Verify a downloaded release

```powershell
Get-FileHash .\OmniRoute-Claude-Code-Manager-8.0.0.zip -Algorithm SHA256
```

Compare the result with the matching ZIP entry in `SHA256SUMS.txt` from the same Release. Replace the filename with the version you downloaded.

## Main menu

| Option | Action |
|---:|---|
| 1 | Full clean reinstall with explicit confirmations and backup safeguards |
| 2 | Smart install / repair while retaining user data |
| 3 | Diagnostics and version audit |
| 4 | Update / reinstall components |
| 5 | Uninstall selected components |
| 6 | Repair current-user PATH |
| 7 | One-click Smart Setup |
| 8 | OmniRoute runtime check |
| 9 | Open local dashboard (`http://127.0.0.1:20128`) |
| 10 | Run Claude through OmniRoute |
| 11 | Individual component manager |
| 12 | Back up user data |
| 13 | Restore user data |
| 14 | Network diagnostics |
| 15 | Detailed component monitor |
| R | Refresh monitor |

## Component monitoring

The monitor performs local detection. It does not need an internet version lookup just to display the panel.

| Component | Information |
|---|---|
| Claude Code | Version, resolved executable path, installation channel, PATH availability |
| OmniRoute | Version and command availability |
| Node.js / npm | Installed versions and command availability |
| WinGet | Version and package-manager availability |
| Git for Windows | Installed version; optional but recommended for Claude's Bash tool |
| PowerShell | Current host version and support status |
| OmniRoute API | TCP availability at `127.0.0.1:20128` |

**Status colors:** green = ready/available; yellow = warning or optional component; red = missing/incompatible/unavailable; gray = optional and not installed. Detected versions are local versions, not a guarantee that they are the latest upstream releases.

## Requirements

- Windows 10/11 with Windows PowerShell 5.1 or later.
- Internet access for installation, updates, and online diagnostics.
- WinGet is the preferred fresh-install route for Claude Code.
- Node.js and npm are required for OmniRoute's npm installation route. Native and WinGet Claude Code installations do not require the system Node.js installation.
- Git for Windows is optional but recommended when using Claude Code's Bash tool.
- Administrator privileges are not normally needed for per-user installs; machine-wide operations may request elevation.

This is a Windows utility, not a macOS/Linux installer.

## Claude Code installation behavior

For a fresh installation, WinGet is attempted first with bounded retries for transient errors. A working WinGet version is accepted when the catalog is behind the newest upstream release; a healthy existing installation is not downgraded.

If WinGet cannot install Claude Code, the manager can try an official versioned binary with SHA-256 validation, a validated official Native PowerShell bootstrap, the official CMD bootstrap, and npm as the final compatibility route.

For existing Native, WinGet, and npm installations, the manager tries to preserve the existing installation channel. Avoid installing Native and WinGet copies side by side unless you intentionally manage PATH precedence.

A `403 Forbidden` response does not necessarily mean the whole internet connection is offline. DNS/TCP/TLS may work while a CDN, proxy, or security layer rejects a particular request.

## Manual Claude Code installation

Official Native PowerShell installer:

```powershell
irm https://claude.ai/install.ps1 | iex
```

Then reopen PowerShell and verify:

```powershell
claude --version
claude doctor
```

WinGet alternative:

```powershell
winget install Anthropic.ClaudeCode
winget upgrade Anthropic.ClaudeCode
```

Avoid installing Native and WinGet copies side by side unless you understand command resolution and PATH order.

## Backup and sensitive data

Backups may include these user locations when present:

- `%USERPROFILE%\.omniroute`
- `%APPDATA%\omniroute`
- `%USERPROFILE%\.claude`
- `%USERPROFILE%\.claude.json`
- `%USERPROFILE%\.local\share\claude`

Backup manifests record paths, file counts, lengths, and SHA-256 hashes. Restore validates the selected backup, creates a safety copy of current data, then attempts restoration. Close OmniRoute and Claude Code before restoring so those applications cannot write to the same folders.

> **Security warning:** these locations may contain API keys, OAuth/login tokens, provider credentials, conversation history, and other private data. Backups are plain files, not an encrypted vault. Store them in a private encrypted location. Never commit backups, raw logs, tokens, or credentials to a public repository.

## Logs and reports

The manager stores its working files under:

```text
%USERPROFILE%\OmniRoute-ClaudeCode-Manager\
```

- `Logs\` — timestamped run and external-process logs.
- `Reports\` — diagnostic, monitoring, and installation JSON reports.
- `Temp\` — temporary downloads and validated installer files.
- `Backups\` — user-data backups and safety copies.

Redact usernames, local paths, private repository names, provider information, tokens, and other sensitive values before sharing logs.

## GitHub Actions and automated releases

The repository contains two independent workflows:

### CI — `.github/workflows/ci.yml`

CI runs on branch pushes, pull requests, version-tag pushes, manual dispatch, and a weekly schedule. It contains four jobs:

1. `workflow-lint` checks workflow syntax and expressions with actionlint.
2. `validate-powershell-51` runs on Windows using the literal `shell: powershell`.
3. `validate-powershell-7` runs on Windows using the literal `shell: pwsh`.
4. `package-smoke-test` waits for all validation jobs, builds the ZIP, checks SHA-256, extracts the package, and runs its embedded test script.

The PowerShell checks are separate jobs by design. Do not use `${{ matrix.shell }}` in a step's `shell` property: GitHub's expression-context availability depends on the exact workflow property, and the `matrix` context is not valid for this field. `scripts/Test-WorkflowConfig.ps1` guards against reintroducing that configuration error.

### Release — `.github/workflows/release.yml`

A release can be triggered by:

- Pushing a version tag such as `v8.0.0` (recommended).
- Actions → Release → Run workflow, entering an existing tag; an optional draft can be requested.
- Publishing a release through the GitHub UI, which triggers the `release.published` recovery path.

Before publishing, the workflow validates the semantic version, tag commit, `VERSION.txt`, `$script:AppVersion`, and `CHANGELOG.md`. It runs Windows PowerShell 5.1 checks, builds the versioned ZIP, verifies SHA-256, and attaches the ZIP and checksum. The workflow has read-only contents permission by default; only the publish job receives `contents: write`.

### Preparing a version

Keep these three locations synchronized:

1. `VERSION.txt`
2. `$script:AppVersion` in `OmniRoute-ClaudeCode-Manager.ps1`
3. The current version section in `CHANGELOG.md`

Run the local check on Windows PowerShell 5.1:

```powershell
.\Test-Manager.ps1
.\scripts\Test-WorkflowConfig.ps1
```

Then commit and push source changes before pushing the version tag:

```powershell
git add .
git commit -m "release: v8.0.0"
git push origin main

git tag -a v8.0.0 -m "OmniRoute + Claude Code Manager v8.0.0"
git push origin v8.0.0
```

The Release workflow uses the repository-provided `GITHUB_TOKEN`; no personal access token or custom secret is required. See [`GITHUB-ACTIONS.md`](GITHUB-ACTIONS.md) for recovery scenarios.

## Troubleshooting

Check which Claude executable Windows resolves:

```powershell
Get-Command claude -All | Format-Table CommandType,Name,Source -AutoSize
where.exe claude
winget list --id Anthropic.ClaudeCode --exact
```

Test the main download endpoint:

```powershell
Test-NetConnection downloads.claude.ai -Port 443
curl.exe -I --max-time 20 https://downloads.claude.ai/claude-code-releases/latest
```

For a proxy, set the actual HTTP/Mixed proxy port for the current PowerShell session; do not guess the port or use a SOCKS-only port as an HTTP proxy:

```powershell
$env:HTTPS_PROXY = 'http://127.0.0.1:PORT'
$env:HTTP_PROXY = $env:HTTPS_PROXY
```

## Contributing, security, and license

Bug reports and focused pull requests are welcome. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md) before submitting. Do not attach backups or unredacted logs.

Distributed under the [MIT License](LICENSE). This is an independent, unofficial community utility and is not affiliated with or endorsed by Anthropic, Microsoft, or the OmniRoute project maintainers. Product and company names belong to their respective owners.
