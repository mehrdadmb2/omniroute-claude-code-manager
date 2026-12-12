<div align="center">

# OmniRoute + Claude Code Manager

**A Windows PowerShell control center for installing, maintaining, monitoring, and safely backing up OmniRoute and Claude Code CLI.**

[![Release](https://img.shields.io/github/v/release/mehrdadmb2/omniroute-claude-code-manager?display_name=tag)](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest)
[![Release workflow](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/release.yml/badge.svg)](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/release.yml)
[![CI](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/ci.yml/badge.svg)](https://github.com/mehrdadmb2/omniroute-claude-code-manager/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Windows](https://img.shields.io/badge/platform-Windows-0078D6?logo=windows)](https://www.microsoft.com/windows)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell)](https://learn.microsoft.com/powershell/)

[فارسی](README.fa.md) · [Download latest release](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest) · [Report a bug](https://github.com/mehrdadmb2/omniroute-claude-code-manager/issues/new?template=bug_report.yml) · [Request a feature](https://github.com/mehrdadmb2/omniroute-claude-code-manager/issues/new?template=feature_request.yml)

</div>

---

## Overview

OmniRoute + Claude Code Manager is an **unofficial Windows utility** built with Windows PowerShell 5.1. It provides one place to install and update OmniRoute and Claude Code CLI, inspect the local toolchain, diagnose common network/download failures, and protect user data before maintenance operations.

The manager is designed for Windows users who want more control than a one-command installer provides—without silently deleting existing settings or creating competing CLI installations.

> **Current project version:** `8.0.0` · See [`VERSION.txt`](VERSION.txt) and [`CHANGELOG.md`](CHANGELOG.md).

## Highlights

- **Live component monitor** — displays locally detected versions and status for Claude Code, OmniRoute, Node.js, npm, WinGet, Git for Windows, PowerShell, and the local OmniRoute API endpoint.
- **WinGet-first Claude installation** — retries transient failures with bounded backoff, records HTTP/network error categories, and accepts a usable WinGet version even when its catalog is behind the latest upstream release.
- **Installation-channel awareness** — updates an existing Native, WinGet, or npm installation through its existing channel where possible, reducing duplicate `claude` commands and PATH conflicts.
- **Verified fallback paths** — can fall back to an official versioned Claude binary with SHA-256 verification, validated official bootstrap installers, and npm as a final compatibility route.
- **Separate component operations** — install, update, reinstall, or uninstall supported components individually.
- **Backup and restore** — backs up relevant OmniRoute and Claude user data, records file metadata and SHA-256 hashes, validates backups, creates a pre-restore safety copy, and attempts rollback if restoration fails.
- **Network diagnostics** — checks DNS/HTTPS reachability for important installation endpoints and writes a JSON report.
- **Safe one-click setup** — provides a non-interactive setup route that preserves user data and does not invoke the destructive clean-reinstall flow.
- **Detailed logs and reports** — stores local run logs, diagnostics, and structured JSON reports for troubleshooting.

## Download and install

1. Open the [latest GitHub Release](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest).
2. Download `OmniRoute-Claude-Code-Manager-<version>.zip` and, optionally, `SHA256SUMS.txt`.
3. Extract the ZIP to a normal folder. Do not run the manager from inside the ZIP preview.
4. Double-click **`Run-Manager.cmd`** to open the full menu and live component monitor.
5. Review the monitor and choose the action you need. Press **`R`** in the main menu to refresh it.

For unattended safe setup, run `OneClick-Install.cmd`. It uses the non-interactive safe path and preserves existing user data. For an alternate full-menu launcher, use `Advanced-Manager.cmd`.

### Verify the release archive

On Windows PowerShell:

```powershell
Get-FileHash .\OmniRoute-Claude-Code-Manager-8.0.0.zip -Algorithm SHA256
```

Compare the hash with the matching line in `SHA256SUMS.txt` attached to the same GitHub Release. Replace the filename with the version you downloaded.

## Main menu

| Option | Action | Purpose |
|---:|---|---|
| 1 | Full clean reinstall | Advanced reset with explicit typed confirmations and backup safeguards. |
| 2 | Smart install / repair | Standard setup or repair while retaining user data. |
| 3 | Diagnostics / version audit | Inspect installed tools and compare versions where online information is available. |
| 4 | Update / reinstall | Maintain components while preserving user data. |
| 5 | Uninstall | Remove selected packages; deleting user data requires separate confirmation and backup safeguards. |
| 6 | Repair User PATH | Repair command discovery for the current user. |
| 7 | One-click Smart Setup | Non-interactive safe setup. |
| 8 | OmniRoute runtime check | Run the user-approved runtime check. |
| 9 | Open dashboard | Open the local OmniRoute dashboard at `http://127.0.0.1:20128`. |
| 10 | Run Claude through OmniRoute | Launch `omniroute run claude` in the current terminal. |
| 11 | Component manager | Install, update, reinstall, or uninstall supported components individually. |
| 12 | Backup user data | Create a verified backup of all supported data, Claude data, or OmniRoute data. |
| 13 | Restore user data | Validate a backup, create a safety backup, restore, and attempt rollback if needed. |
| 14 | Network diagnostics | Test key DNS/HTTPS endpoints and save a JSON report. |
| 15 | Component monitor details | Show detailed local detection information. |
| R | Refresh monitor | Refresh the component panel without leaving the main menu. |

## Component monitor

The monitor performs **local detection** and does not require an online version lookup just to render the panel.

| Component | What is displayed |
|---|---|
| Claude Code | Detected CLI version, resolved executable path, installation channel, and PATH availability. |
| OmniRoute | Detected CLI version and command/PATH availability. |
| Node.js and npm | Installed versions and command availability; Node compatibility is relevant to OmniRoute's npm route. |
| WinGet | Installed version and package-manager availability. |
| Git for Windows | Installed version; optional but recommended for Claude Code's Bash tool. |
| PowerShell | Current host version and support status. |
| OmniRoute API | TCP availability at `127.0.0.1:20128`. A stopped API is normal when the runtime is not running. |

**Status colors:** green = ready/available; yellow = warning or optional component; red = missing/incompatible/unavailable; gray = optional and not installed. The panel reports locally detected versions, not a guarantee that they are the latest upstream versions. Use the version audit for online comparisons.

## Requirements and compatibility

- Windows with **Windows PowerShell 5.1 or later**. Windows 10/11 is the primary target.
- A working internet connection for package installation, version checks, and downloads.
- **WinGet** is the preferred Claude Code installation route. If it is unavailable or fails, the manager can try its documented fallback routes.
- **Node.js and npm** are needed for OmniRoute's npm installation route. Claude Code installed through Native or WinGet does not require the user's Node.js/npm installation.
- **Git for Windows** is optional but recommended if you want Claude Code to use its Bash tool. PowerShell remains available without Git.
- Administrator privileges are not normally required for per-user installation routes. A package manager or machine-wide configuration may request elevation depending on the selected operation.

The manager is designed for Windows PowerShell 5.1 compatibility. It is not a macOS/Linux installer.

## Claude Code installation strategy

For a fresh installation, the manager prefers WinGet and retries transient failures using bounded delays. It does not treat a catalog that is merely behind the newest upstream release as a complete installation failure when the installed CLI is valid and callable. It still blocks a downgrade below a healthy existing installation.

If WinGet cannot install Claude Code, the manager can try the following supported fallback sequence:

1. Official versioned Claude Code binary with trusted SHA-256 verification and resumable download where supported.
2. Validated official Native PowerShell installer bootstrap.
3. Official CMD bootstrap installer.
4. npm compatibility fallback as the last route.

For an existing installation, the manager attempts to preserve its installation channel (Native, WinGet, or npm) rather than silently adding a second installation beside it. Unknown third-party/PATH installations are treated conservatively.

A `403 Forbidden` response does not necessarily mean the entire internet connection is offline. DNS, TCP, and TLS may work while a CDN, proxy, or security layer rejects a particular request. The network diagnostics report helps isolate this distinction.

## Manual Claude Code installation

You can install Claude Code separately from this manager.

### Native PowerShell installer

Open a new PowerShell window and run the official installer command documented by Anthropic:

```powershell
irm https://claude.ai/install.ps1 | iex
```

Then reopen PowerShell and verify:

```powershell
claude --version
claude doctor
```

### WinGet

```powershell
winget install Anthropic.ClaudeCode
```

Update a WinGet installation:

```powershell
winget upgrade Anthropic.ClaudeCode
```

Avoid installing Native and WinGet copies side by side unless you understand the PATH order. Multiple installations can cause Windows to resolve an unexpected `claude` executable.

## Backup, restore, and sensitive data

The backup system can include these user-data locations when present:

- `%USERPROFILE%\.omniroute`
- `%APPDATA%\omniroute`
- `%USERPROFILE%\.claude`
- `%USERPROFILE%\.claude.json`
- `%USERPROFILE%\.local\share\claude`

A backup manifest records target paths, file counts, lengths, and SHA-256 hashes. Restore validates the selected backup and makes a safety backup of currently present data before replacing targets. Close OmniRoute and Claude Code before restoring so they cannot write to those folders during the operation.

> **Important security warning:** These folders may contain API keys, OAuth/login tokens, provider credentials, conversation history, and other private data. Backups are plain files—not an encrypted vault. Keep them in a private, encrypted location. **Never commit backup folders, logs containing sensitive data, tokens, or credentials to a public repository.**

## Logs and reports

The manager stores its working files under:

```text
%USERPROFILE%\OmniRoute-ClaudeCode-Manager\
```

- `Logs\` — timestamped run and external-process logs.
- `Reports\` — diagnostic, monitoring, and installation JSON reports.
- `Temp\` — temporary downloads, resumable partial files, and validated installer scripts.
- `Backups\` — user-data backups and safety copies.

Review logs locally before sharing them. Redact usernames, local paths, private repository names, provider information, tokens, and any other sensitive values.

## Troubleshooting

### Check which Claude executable Windows resolves

```powershell
Get-Command claude -All | Format-Table CommandType,Name,Source -AutoSize
where.exe claude
winget list --id Anthropic.ClaudeCode --exact
```

### Test the main download endpoints

```powershell
Test-NetConnection downloads.claude.ai -Port 443
Test-NetConnection storage.googleapis.com -Port 443
curl.exe -I --max-time 20 https://downloads.claude.ai/claude-code-releases/latest
```

### Configure an HTTP proxy for the current PowerShell session

Use the actual HTTP/Mixed proxy port configured in your proxy client. Do not guess the port or use a SOCKS-only port as an HTTP proxy.

```powershell
$env:HTTPS_PROXY = 'http://127.0.0.1:PORT'
$env:HTTP_PROXY = $env:HTTPS_PROXY
```

Replace `PORT` with your configured port. These commands apply to the current PowerShell process and its child processes; they do not permanently change Windows proxy settings.

If installation fails, attach the relevant sanitized report from `Reports\` and the matching log from `Logs\` to your issue. Never upload an unredacted backup.

[Detailed workflow and recovery guide](GITHUB-ACTIONS.md)

## CI, validation, and automated releases

The repository has two separate GitHub Actions workflows:

### CI (`.github/workflows/ci.yml`)

CI runs on every branch push, pull request, version-tag push, manual dispatch, and a weekly schedule. It:

- Lints all GitHub Actions workflow files with `actionlint`.
- Parses every `.ps1` source file on both Windows PowerShell 5.1 and PowerShell 7.
- Runs `Test-Manager.ps1` in both PowerShell versions.
- Builds a release ZIP without publishing it, extracts it, runs the packaged test script, verifies SHA-256, and uploads a 14-day smoke-test artifact.

### Release (`.github/workflows/release.yml`)

A release can be prepared through any of these supported paths:

1. **Recommended — push a version tag.** Create a tag that exactly matches `VERSION.txt` and push it.
2. **Manual recovery — Actions → Release → Run workflow.** Enter an existing tag such as `v8.0.0`. This is useful to retry a failed package/release run without creating a new tag. You can optionally keep the result as a draft.
3. **GitHub Releases UI — publish a release manually.** The `release.published` event validates the tagged commit and adds or updates the generated ZIP/checksum assets. For repositories with immutable releases, use the recommended tag-push path so assets can be built before publication.

Before publishing, the workflow validates the semantic tag, confirms that the tag points to the checked-out commit, checks the single `$script:AppVersion` assignment against `VERSION.txt`, checks the current `CHANGELOG.md` section, runs Windows PowerShell 5.1 parser and project safeguards, builds the versioned ZIP, and verifies its checksum. It then publishes or updates the GitHub Release with the ZIP, `SHA256SUMS.txt`, and release notes. Pre-release tags such as `v8.1.0-rc.1` are automatically marked as pre-releases. Re-running a tag workflow replaces same-named assets.

### Preparing a version

Keep these three locations synchronized before creating a release:

1. `VERSION.txt`
2. `$script:AppVersion` in `OmniRoute-ClaudeCode-Manager.ps1`
3. The top version section in `CHANGELOG.md`

Run the local check on Windows PowerShell 5.1:

```powershell
.\Test-Manager.ps1
```

Then commit and push the source before pushing the version tag. Example:

```powershell
git add .
git commit -m "release: v8.0.0"
git push origin main

git tag -a v8.0.0 -m "OmniRoute + Claude Code Manager v8.0.0"
git push origin v8.0.0
```

The release workflow uses the repository-provided `GITHUB_TOKEN` with `contents: write`; no personal access token or custom secret is required.

## Validation and known limitations

`Test-Manager.ps1` uses the PowerShell language parser and static checks to validate syntax and key project safeguards. GitHub Actions runs it on a Windows runner before publishing a release. A successful static test does **not** prove every installation route will work on every Windows/network configuration; real installation tests are still needed across different Windows versions, proxy setups, architectures, and package-manager states.

The manager depends on third-party services (Anthropic download endpoints, Microsoft WinGet infrastructure, npm, and GitHub APIs). Availability, rate limits, CDN behavior, and upstream packaging can change independently of this project.

## Contributing

Bug reports, reproducible diagnostics, and focused pull requests are welcome. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md) before submitting. Do not include secrets, unredacted logs, or personal backups in issues or pull requests.

## License and trademarks

This project is distributed under the [MIT License](LICENSE).

This is an independent, unofficial community utility. It is **not affiliated with, endorsed by, or sponsored by Anthropic, Microsoft, or the OmniRoute project maintainers**. Claude, Claude Code, Windows, WinGet, and OmniRoute are names or marks of their respective owners.
