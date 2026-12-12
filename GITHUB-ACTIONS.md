# GitHub Actions Operations and Recovery Guide

This repository uses separate workflows: **CI** validates source changes, while **Release** builds and publishes the versioned Windows package. CI never publishes a release.

## CI workflow

File: `.github/workflows/ci.yml`

### Triggers

| Event | Behavior |
|---|---|
| Push to any branch | Workflow lint, PowerShell 5.1 and 7 checks, package smoke test |
| Pull request | Same read-only validation; no release is published |
| Push a `v*` tag | Same validation; Release runs independently |
| Actions → CI → Run workflow | Manual validation of the selected branch/ref |
| Weekly schedule | Detects workflow and validation regressions |

### Jobs

1. `workflow-lint` — validates workflow syntax and expressions with actionlint.
2. `validate-powershell-51` — runs on Windows using the literal `shell: powershell` (Windows PowerShell Desktop 5.1).
3. `validate-powershell-7` — runs on Windows using the literal `shell: pwsh` (PowerShell Core 7+).
4. `package-smoke-test` — waits for all three jobs, builds the ZIP, checks SHA-256, extracts the package, and runs the packaged test script.

The PowerShell jobs are intentionally separate. **Do not use `shell: ${{ matrix.shell }}`.** GitHub's expression-context availability depends on the exact workflow property; the `matrix` context is not valid in the step-level `shell` property. A workflow containing that expression can fail at startup before any job or runner is created. `scripts/Test-WorkflowConfig.ps1` checks for this regression.

The smoke-test artifact is named `windows-release-smoke-<run-id>` and is retained for 14 days. It is not the public Release download.

## Release workflow

File: `.github/workflows/release.yml`

| Event | Behavior |
|---|---|
| Push a `v*` tag | Validates and publishes the versioned ZIP, SHA-256 file, and release notes |
| Actions → Release → Run workflow | Builds an existing tag entered in the `tag` input; optionally creates/updates a draft |
| Publish a Release in GitHub UI | `release.published` validates the tagged commit and adds or updates assets |

The workflow defaults to read-only contents permission. Only the `publish` job receives `contents: write`. Checkout credentials are not persisted.

Pre-release tags such as `v8.1.0-rc.1` are marked as pre-releases. The tag must match `VERSION.txt`, `$script:AppVersion`, and a heading in `CHANGELOG.md`.

## Standard release procedure

1. Update `VERSION.txt`, `$script:AppVersion`, and the current `CHANGELOG.md` section to the same version.
2. Push the source commit to `main` and wait for CI to pass.
3. Create and push an annotated version tag pointing at that exact commit.
4. Inspect the Release workflow. Assets are attached only after validation and package checks pass.

Example for `8.0.0`:

```powershell
git add .
git commit -m "release: v8.0.0"
git push origin main

git tag -a v8.0.0 -m "OmniRoute + Claude Code Manager v8.0.0"
git push origin v8.0.0
```

## Recovery by failure type

### `Invalid workflow file` / `Unrecognized named-value: 'matrix'`

This is a workflow-definition error, not a PowerShell runtime failure. No runner starts when GitHub cannot parse the workflow. Do not use `matrix.*` in the step-level `shell:` property. This repository defines explicit jobs with literal shell values:

- Windows PowerShell 5.1: `shell: powershell`
- PowerShell 7: `shell: pwsh`

If the error persists, confirm the run is using the latest `main` commit and not an old branch or tag that still contains the previous workflow.

### Run conclusion is `startup_failure` and there are no jobs

GitHub rejected the workflow before scheduling a runner. Inspect the **Invalid workflow file** annotation, including line and column. Fix YAML or invalid expression contexts in the workflow source; rerunning the same commit cannot fix a definition error.

### PowerShell parser or safeguard failure

Inspect the first failing file and line in the failed validation job. Reproduce locally in Windows PowerShell 5.1:

```powershell
.\Test-Manager.ps1
.\scripts\Test-WorkflowConfig.ps1
```

A script must parse in Windows PowerShell 5.1 even if it also parses in PowerShell 7.

### Package smoke test failure

Inspect the build, archive verification, and embedded-test steps. The build script validates its distribution manifest and archive entries. The smoke test reopens the ZIP, validates SHA-256, extracts it, and executes the packaged test script.

### Release tag/version mismatch

The tag must be `v` plus the exact value in `VERSION.txt`, e.g. `v8.0.0`. Ensure the tag points to the commit containing the updated workflow and source files.

### The tag points to an old commit

A tag-triggered workflow checks out the tag, not the newest `main`. Pushing a fix to `main` does not move an existing tag. If an unpublished tag is safe to replace, recreate it to point to the fixed commit. For an already-published or immutable release, prepare a new patch version instead.

### Release upload reports insufficient permission

The `publish` job declares `contents: write`. Check **Settings → Actions → General → Workflow permissions** and ensure repository policy allows `GITHUB_TOKEN` to write contents. Do not add a PAT unless your repository policy explicitly requires one.

### Re-running a release

Use **Actions → Release → Run workflow** and enter an existing tag. Same-named assets are replaced when GitHub permits asset updates. Immutable published releases may not allow replacement; create a new patch version if required.

### Manual release is unavailable

`workflow_dispatch` must exist on the default branch. Enter an existing version tag in the `tag` input; the workflow checks out and validates that tag rather than silently packaging the current branch.

## Security notes

- CI receives read-only `contents` permission.
- Only the Release publish job receives `contents: write`.
- Checkout credentials are not persisted.
- No PAT or custom secret is required for normal releases.
- Never upload `.omniroute`, `.claude`, backups, raw logs, API keys, or OAuth tokens as workflow artifacts or public issue attachments.
