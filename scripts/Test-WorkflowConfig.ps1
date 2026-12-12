#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$workflowRoot = Join-Path $RepositoryRoot '.github\workflows'
$ciPath = Join-Path $workflowRoot 'ci.yml'
$releasePath = Join-Path $workflowRoot 'release.yml'

foreach ($requiredPath in @($ciPath, $releasePath)) {
    if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)) {
        throw "Required GitHub Actions workflow is missing: $requiredPath"
    }
}

$ci = Get-Content -LiteralPath $ciPath -Raw
$release = Get-Content -LiteralPath $releasePath -Raw

# GitHub does not expose the matrix context to every workflow property.
# In particular, step-level shell must use a supported literal shell value.
if ($ci -match '(?im)^\s*shell\s*:\s*\$\{\{\s*matrix\.') {
    throw 'CI regression: do not use the matrix context in a step-level shell property.'
}

$requiredJobs = @('workflow-lint', 'validate-powershell-51', 'validate-powershell-7', 'package-smoke-test')
foreach ($jobName in $requiredJobs) {
    $pattern = '(?m)^  ' + [regex]::Escape($jobName) + ':\s*$'
    if ($ci -notmatch $pattern) {
        throw "CI is missing required job: $jobName"
    }
}

if ($ci -notmatch '(?s)validate-powershell-51:.*?shell:\s*powershell') {
    throw 'The Windows PowerShell 5.1 job must use the literal shell: powershell.'
}
if ($ci -notmatch '(?s)validate-powershell-7:.*?shell:\s*pwsh') {
    throw 'The PowerShell 7 job must use the literal shell: pwsh.'
}
if ($ci -notmatch '(?s)package-smoke-test:.*?needs:.*?validate-powershell-51.*?validate-powershell-7') {
    throw 'The package smoke test must depend on both PowerShell validation jobs.'
}

if ($release -notmatch '(?m)^permissions:[ \t]*\r?\n[ \t]+contents:[ \t]*read[ \t]*$') {
    throw 'Release workflow must default to read-only contents permission.'
}
if ($release -notmatch '(?s)publish:.*?permissions:[ \t]*\r?\n[ \t]+contents:[ \t]*write') {
    throw 'Only the publish job should explicitly request contents: write.'
}

Write-Host 'PASS: CI has explicit PowerShell 5.1 and PowerShell 7 jobs.' -ForegroundColor Green
Write-Host 'PASS: No unsupported matrix expression is used in step-level shell.' -ForegroundColor Green
Write-Host 'PASS: Package smoke test waits for both PowerShell validation jobs.' -ForegroundColor Green
Write-Host 'PASS: Release write permission is scoped to the publish job.' -ForegroundColor Green
