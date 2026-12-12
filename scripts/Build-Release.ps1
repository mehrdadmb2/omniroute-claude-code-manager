#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Tag,

    [string]$OutputDirectory = 'dist'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$versionFile = Join-Path $repoRoot 'VERSION.txt'
$managerFile = Join-Path $repoRoot 'OmniRoute-ClaudeCode-Manager.ps1'
$changelogFile = Join-Path $repoRoot 'CHANGELOG.md'

foreach ($path in @($versionFile, $managerFile, $changelogFile)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required release input is missing: $path"
    }
}

$version = (Get-Content -LiteralPath $versionFile -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$') {
    throw "VERSION.txt is not a valid semantic version: $version"
}
if ($Tag -ne ('v' + $version)) {
    throw "Release tag '$Tag' does not match VERSION.txt (expected 'v$version')."
}

$managerSource = Get-Content -LiteralPath $managerFile -Raw
$versionAssignmentPattern = [regex]::Escape('$script:AppVersion') + "\s*=\s*'([^']+)'"
$scriptVersionMatches = [regex]::Matches($managerSource, $versionAssignmentPattern)
$scriptVersion = if ($scriptVersionMatches.Count -eq 1) { $scriptVersionMatches[0] } else { $null }
if (-not $scriptVersion -or $scriptVersion.Groups[1].Value -ne $version) {
    throw 'VERSION.txt and $script:AppVersion are not synchronized.'
}

$distributionFiles = @(
    'OmniRoute-ClaudeCode-Manager.ps1',
    'Run-Manager.cmd',
    'OneClick-Install.cmd',
    'Advanced-Manager.cmd',
    'Run-Claude-via-OmniRoute.cmd',
    'Test-Manager.ps1',
    'VERSION.txt',
    'README.md',
    'README.fa.md',
    'GITHUB-ACTIONS.md',
    'CHANGELOG.md',
    'CONTRIBUTING.md',
    'SECURITY.md',
    'LICENSE'
)
foreach ($file in $distributionFiles) {
    $path = Join-Path $repoRoot $file
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Distribution file is missing: $file"
    }
}

$changelogLines = @(Get-Content -LiteralPath $changelogFile)
$heading = '## [' + $version + ']'
$startIndex = -1
for ($i = 0; $i -lt $changelogLines.Count; $i++) {
    if ($changelogLines[$i].StartsWith($heading, [StringComparison]::Ordinal)) {
        $startIndex = $i
        break
    }
}
if ($startIndex -lt 0) {
    throw "CHANGELOG.md does not contain a section for version $version."
}
$endIndex = $changelogLines.Count
for ($i = $startIndex + 1; $i -lt $changelogLines.Count; $i++) {
    if ($changelogLines[$i] -match '^## \[') {
        $endIndex = $i
        break
    }
}
$releaseNotes = @($changelogLines[$startIndex..($endIndex - 1)]) -join [Environment]::NewLine
if ([string]::IsNullOrWhiteSpace($releaseNotes)) {
    throw 'The current release notes section is empty.'
}

if (-not [IO.Path]::IsPathRooted($OutputDirectory)) {
    $OutputDirectory = Join-Path $repoRoot $OutputDirectory
}
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null

$stageRoot = Join-Path $OutputDirectory ('stage\OmniRoute-Claude-Code-Manager-' + $version)
if (Test-Path -LiteralPath $stageRoot) {
    Remove-Item -LiteralPath $stageRoot -Recurse -Force
}
New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null

foreach ($file in $distributionFiles) {
    Copy-Item -LiteralPath (Join-Path $repoRoot $file) -Destination (Join-Path $stageRoot $file) -Force
}

$zipPath = Join-Path $OutputDirectory ('OmniRoute-Claude-Code-Manager-' + $version + '.zip')
if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}
Compress-Archive -LiteralPath $stageRoot -DestinationPath $zipPath -CompressionLevel Optimal -Force
if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf) -or (Get-Item -LiteralPath $zipPath).Length -le 0) {
    throw 'Release ZIP was not created or is empty.'
}

# Verify the archive can be opened and contains every file in the distribution manifest.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    $entryNames = @($archive.Entries | ForEach-Object { $_.FullName.Replace('/', '\') })
    foreach ($file in $distributionFiles) {
        $expectedEntry = ('OmniRoute-Claude-Code-Manager-' + $version + '\' + $file)
        if ($entryNames -notcontains $expectedEntry) { throw ('Release ZIP is missing required file: ' + $file) }
    }
}
finally {
    $archive.Dispose()
}

$zipName = [IO.Path]::GetFileName($zipPath)
$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
$checksumPath = Join-Path $OutputDirectory 'SHA256SUMS.txt'
[IO.File]::WriteAllText($checksumPath, ($hash + '  ' + $zipName + [Environment]::NewLine), [Text.Encoding]::ASCII)

$releaseNotesPath = Join-Path $OutputDirectory 'RELEASE_NOTES.md'
[IO.File]::WriteAllText($releaseNotesPath, ($releaseNotes + [Environment]::NewLine), [Text.Encoding]::UTF8)

Write-Host ('Release package: ' + $zipPath) -ForegroundColor Green
Write-Host ('SHA-256: ' + $hash) -ForegroundColor Cyan
Write-Host ('Release notes: ' + $releaseNotesPath) -ForegroundColor Green
