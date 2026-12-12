# GitHub Actions operations and recovery guide

This repository uses two independent workflows. CI validates source changes; Release creates GitHub Release assets. A failed CI run never publishes a release.

## CI workflow

File: `.github/workflows/ci.yml`

| Event | What happens |
|---|---|
| Push to any branch | Workflow lint, Windows PowerShell 5.1 and PowerShell 7 validation, release-package smoke test |
| Pull request | Same read-only validation; no release is published |
| Push a `v*` tag | Same validation and package smoke test; the Release workflow runs separately |
| Actions → CI → Run workflow | Manual validation of the selected branch/ref |
| Weekly schedule | Detects validation regressions without a code push |

The CI artifact named `windows-release-smoke-<run-id>` is retained for 14 days. It is a test artifact, not the public Release download.

## Release workflow

File: `.github/workflows/release.yml`

| Event | What happens |
|---|---|
| Push a `v*` tag | Validates the tag and publishes the versioned ZIP, SHA-256 file, and release notes |
| Actions → Release → Run workflow | Builds an existing tag entered in the `tag` input; optionally keeps it as a draft |
| Publish a release in the GitHub UI | The `release.published` event validates the tagged commit and adds or updates build assets |

Pre-release tags such as `v8.1.0-rc.1` are marked as pre-releases. The tag must match `VERSION.txt`, the manager script version, and a heading in `CHANGELOG.md`.

## Standard release procedure

1. Update `VERSION.txt`, `$script:AppVersion`, and the top section of `CHANGELOG.md` to the same version.
2. Push the source commit to the default branch and wait for CI to pass.
3. Create and push an annotated version tag pointing at that exact commit.
4. Open Actions and inspect the Release workflow. The release is published only after the package and checksum checks pass.

Example for version `8.0.0`:

```powershell
git add .
git commit -m "release: v8.0.0"
git push origin main

git tag -a v8.0.0 -m "OmniRoute + Claude Code Manager v8.0.0"
git push origin v8.0.0
```

## Recovery by failure type

### CI reports `VERSION.txt and $script:AppVersion must match`

The version checker uses a literal-dollar escaped Regex. Ensure the source contains exactly one assignment like `$script:AppVersion = '8.0.0'` and `VERSION.txt` contains exactly `8.0.0`. Do not include a leading `v` in `VERSION.txt`.

### Release reports a tag/version mismatch

The tag must be `v` followed by the exact value in `VERSION.txt`, for example `v8.0.0`. Check that the release tag points to the commit containing the updated workflow and source files.

### The tag points to an older commit

A workflow triggered by a tag checks out that tag, not the newest `main` branch. Pushing a fix to `main` does not move an existing tag. If the tag has not been published and is safe to replace, delete and recreate it so that it points to the fixed commit. If it has already been published or should remain immutable, prepare a new patch version instead.

### Package build or ZIP verification fails

Inspect the `Build versioned ZIP` and `Verify release assets` steps. The build script checks the required distribution manifest, archive entries, and SHA-256. CI also extracts the package and runs the packaged `Test-Manager.ps1` before the artifact is accepted.

### Release upload reports insufficient permission

The Release workflow declares `contents: write`. In repository settings, open **Settings → Actions → General → Workflow permissions** and ensure the repository is not configured to deny write access to `GITHUB_TOKEN`. Do not add a personal access token unless the repository policy explicitly requires one.

### Re-running an existing release

Use Actions → Release → Run workflow and enter the existing tag. Same-named release assets are replaced. If immutable releases are enabled, published assets may be locked; use the tag-push path before publication or create a new patch version.

### A manual release is not triggered

`workflow_dispatch` must exist on the default branch. For manual recovery, enter an existing tag in the `tag` input; the workflow checks out and validates that tag rather than silently packaging the current branch.

## Security notes

- CI runs with read-only `contents` permission.
- Only Release receives `contents: write`.
- Checkout credentials are not persisted.
- No PAT or custom repository secret is required for normal releases.
- Do not upload `.omniroute`, `.claude`, backups, raw logs, API keys, or OAuth tokens as workflow artifacts or public issue attachments.
