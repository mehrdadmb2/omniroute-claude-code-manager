# Contributing

Thank you for helping improve OmniRoute + Claude Code Manager.

## Before opening an issue or pull request

- Search existing issues to avoid duplicates.
- Do not include API keys, OAuth tokens, provider credentials, personal backups, or unredacted logs.
- For a reproducible bug, include Windows version, `$PSVersionTable.PSVersion`, the manager version, the selected operation, and a sanitized error excerpt.
- Do not attach full user-data backup folders.

## Development requirements

- Keep the manager compatible with Windows PowerShell 5.1 unless a documented compatibility change is proposed.
- Prefer built-in PowerShell/.NET functionality. Do not add a dependency without documenting why it is required.
- Preserve user data by default. Destructive operations must have explicit confirmations and appropriate backup safeguards.
- Do not weaken SHA-256 verification, TLS validation, or installer-source validation.
- Do not add untrusted download mirrors or silently execute downloaded content.
- Keep command launchers ASCII and BOM-free.

## Validation

Run this on Windows PowerShell 5.1:

```powershell
.\Test-Manager.ps1
```

Also test changed behavior on a Windows machine before claiming it is verified. Static parser checks alone do not prove installer success under real network conditions.

## Version changes

For a release, update all of the following consistently:

1. `VERSION.txt`
2. `$script:AppVersion` in `OmniRoute-ClaudeCode-Manager.ps1`
3. The top release section in `CHANGELOG.md`

The release workflow checks that the pushed tag (for example `v8.1.0`) matches `VERSION.txt` and the manager script. CI runs on branch pushes, pull requests, tags, manual dispatch, and weekly schedule. It validates workflow YAML/expressions, tests Windows PowerShell 5.1 and PowerShell 7, and smoke-tests the generated ZIP. The release workflow can also be manually re-run for an existing tag from Actions, or can recover a release published through the GitHub Releases UI.
