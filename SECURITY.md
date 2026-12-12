# Security Policy

## Supported versions

Security fixes are applied to the latest published release where practical. Users should update to the latest release before reporting an issue.

## Reporting a vulnerability

Please do not publish exploitable vulnerabilities, credential exposure, or sensitive attack details in a public issue.

Use GitHub's **Report a vulnerability** option under the repository's **Security** tab to submit a private report. Repository maintainers should enable private vulnerability reporting in the repository settings.

Include the affected version, Windows/PowerShell version, impact, and a minimal reproduction where possible. Never include real API keys, OAuth tokens, passwords, private backups, or unredacted personal logs.

## Sensitive data

The manager may read or back up user configuration folders containing provider credentials, OAuth tokens, and conversation data. Backup output is not encrypted. Keep it private and do not upload it to GitHub Issues, pull requests, or the public repository.
