# Applying the GitHub Actions hotfix

This is an overlay patch for the current `mehrdadmb2/omniroute-claude-code-manager` repository. It is not a full source snapshot; it contains the files that must be added or replaced.

1. Download and extract this ZIP.
2. Copy the contents of the extracted folder into the root of your existing repository, preserving the `.github` and `scripts` folders. Allow the files to be replaced.
3. Review the diff, then commit and push the changes:

```powershell
git status
git add .
git commit -m "fix(actions): remove unsupported matrix shell context"
git push origin main
```

4. Open Actions and inspect the new `CI` run. It should create these jobs: `workflow-lint`, `validate-powershell-51`, `validate-powershell-7`, and `package-smoke-test`.
5. Do not push or recreate a version tag until CI is green. This hotfix does not change the application version; it keeps `VERSION.txt` at `8.0.0`.

The workflow fix replaces matrix-based shell selection with explicit shell declarations. `scripts/Test-WorkflowConfig.ps1` is an additional regression guard. The Release workflow also scopes `contents: write` to the publish job and writes `$GITHUB_OUTPUT` as UTF-8 without a BOM under Windows PowerShell 5.1.
