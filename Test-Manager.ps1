#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$scriptPath = Join-Path $root 'OmniRoute-ClaudeCode-Manager.ps1'
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) { throw 'Main manager script not found.' }
$powerShellFiles = @(Get-ChildItem -LiteralPath $root -Filter '*.ps1' -File -Recurse | Sort-Object FullName)
if ($powerShellFiles.Count -eq 0) { throw 'No PowerShell files were found.' }
foreach ($powerShellFile in $powerShellFiles) {
    $tokens = $null; $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($powerShellFile.FullName,[ref]$tokens,[ref]$parseErrors)
    if (@($parseErrors).Count -gt 0) {
        foreach ($item in $parseErrors) { Write-Host ('Syntax error in {0} at line {1}: {2}' -f $powerShellFile.Name,$item.Extent.StartLineNumber,$item.Message) -ForegroundColor Red }
        throw ('PowerShell syntax validation failed: ' + $powerShellFile.FullName)
    }
    Write-Host ('PASS: PowerShell syntax parser: ' + $powerShellFile.Name) -ForegroundColor Green
}
$required = @('OneClick-Install.cmd','Run-Manager.cmd','Advanced-Manager.cmd','Run-Claude-via-OmniRoute.cmd','README.md','README.fa.md','GITHUB-ACTIONS.md','CHANGELOG.md','CONTRIBUTING.md','SECURITY.md','LICENSE','VERSION.txt')
foreach ($file in $required) { if (-not (Test-Path -LiteralPath (Join-Path $root $file) -PathType Leaf)) { throw ('Missing package file: ' + $file) } }
Write-Host 'PASS: Required files.' -ForegroundColor Green
foreach ($file in @('OneClick-Install.cmd','Run-Manager.cmd','Advanced-Manager.cmd','Run-Claude-via-OmniRoute.cmd')) {
    $bytes = [IO.File]::ReadAllBytes((Join-Path $root $file))
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) { throw ('CMD file must be BOM-free ASCII: ' + $file) }
    if ($bytes | Where-Object { $_ -gt 127 }) { throw ('CMD file contains non-ASCII bytes: ' + $file) }
}
Write-Host 'PASS: CMD launchers are ASCII and BOM-free.' -ForegroundColor Green
$source = Get-Content -LiteralPath $scriptPath -Raw
$version = (Get-Content -LiteralPath (Join-Path $root 'VERSION.txt') -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$') { throw ('VERSION.txt is not a valid semantic version: ' + $version) }
# Escape the dollar sign for the REGEX engine. A PowerShell backtick alone only
# prevents PowerShell interpolation; it does not make '$' literal to Regex.
$versionAssignmentPattern = [regex]::Escape('$script:AppVersion') + "\s*=\s*'([^']+)'"
$scriptVersionMatches = [regex]::Matches($source, $versionAssignmentPattern)
if ($scriptVersionMatches.Count -ne 1 -or $scriptVersionMatches[0].Groups[1].Value -ne $version) {
    throw ('VERSION.txt (' + $version + ') and the single $script:AppVersion declaration must match.')
}
$scriptVersionMatch = $scriptVersionMatches[0]
$changelog = Get-Content -LiteralPath (Join-Path $root 'CHANGELOG.md') -Raw
if ($changelog -notmatch ('(?m)^## \[' + [regex]::Escape($version) + '\]')) { throw 'CHANGELOG.md is missing the current VERSION.txt section.' }
$monitorLabels = @('Claude Code','OmniRoute','Node.js','npm','WinGet','Git','PowerShell','OmniRoute API')
$monitorLabelsOk = (@($monitorLabels | Where-Object { -not $source.Contains($_) }).Count -eq 0)
$checks = [ordered]@{
    'Version metadata is valid and synchronized' = ($scriptVersionMatch.Success -and $scriptVersionMatch.Groups[1].Value -eq $version)
    'Full menu remains present' = ($source -match 'FULL CLEAN REINSTALL' -and $source -match 'SMART INSTALL / REPAIR' -and $source -match 'ONE-CLICK SMART SETUP')
    'Backup and restore remain present' = ($source -match 'BACKUP USER DATA' -and $source -match 'RESTORE USER DATA' -and $source -match 'function New-UserDataBackup' -and $source -match 'function Invoke-RestoreDataMenu')
    'Individual component manager remains present' = ($source -match 'function Invoke-ComponentManagerMenu' -and $source -match 'function Invoke-ComponentUninstall')
    'Network diagnostics remain present' = ($source -match 'function Invoke-NetworkDiagnostics' -and $source -match 'downloads.claude.ai')
    'WinGet is the first fresh Claude install channel' = ($source.IndexOf('if (Try-InstallClaudeWinGet -State $state) { return $true }') -ge 0 -and $source.IndexOf('if (Try-InstallClaudeWinGet -State $state) { return $true }') -lt $source.IndexOf('Try-InstallClaudeDirectBinary) { return $true }'))
    'WinGet has four attempts and backoff schedule' = ($source -match '\$retryDelays\s*=\s*@\(5,15,30\)' -and $source -match '\$attempt\s+-le\s+4' -and $source -match 'Waiting \{0\} seconds before WinGet retry' -and $source -match 'HTTP_403_CDN_FORBIDDEN' -and $source -match 'HTTP_429_RATE_LIMITED')
    'WinGet accepts usable catalog behind latest but blocks downgrade' = ($source -match 'allowed fallback candidate' -and $source -match 'downgrade was blocked' -and $source -match 'usable but behind latest release')
    'Existing install channels are not automatically duplicated' = ($source -match 'avoid duplicate commands' -and $source -match 'No parallel Native or WinGet installation was created' -and $source -match 'DestinationMode ''Native''' -and $source -match 'nativeUpdateVerified')
    'Direct official binary SHA256 validation remains present' = ($source -match 'Get-ClaudeBinaryManifestInfo' -and $source -match 'SHA256 mismatch' -and $source -match 'function Invoke-ResumableHttpDownload')
    'PowerShell and CMD bootstrap fallbacks remain present' = ($source -match 'function Try-DownloadClaudeNativeInstaller' -and $source -match 'function Try-InstallClaudeCmdBootstrap')
    'npm remains final compatibility fallback' = ($source -match 'npm compatibility fallback' -and $source -match 'Try-InstallClaudeNpm -AllowBehindRelease')
    'Component monitoring and colored states are present' = ($source -match 'function Get-ComponentMonitorSnapshot' -and $source -match 'function Show-MainMenuWithMonitor' -and $source -match 'NOT INSTALLED' -and $source -match 'INCOMPATIBLE')
    'Monitor includes Claude, OmniRoute, Node, npm, WinGet, Git, PowerShell and API status' = $monitorLabelsOk
    'Main menu has detail and refresh controls' = ($source -match "'15'\s*\{\s*\[void\]\(Show-ComponentMonitor -Detailed\)" -and $source.Contains("if (`$choice -ieq 'r') { continue }"))
    'One-click remains no prompt and non-destructive' = ($source -match '\[switch\]\$OneClick' -and $source -match 'function Invoke-OneClickSafeSetup' -and $source -notmatch 'ServerCertificateValidationCallback\s*=')
    'Restore SHA256 checks and safety backups remain present' = ($source -match 'SHA256 verification' -and $source -match 'pre-restore' -and $source -match 'function Test-BackupPathOverlap')
}
foreach ($check in $checks.GetEnumerator()) {
    if ($check.Value) { Write-Host ('PASS: ' + $check.Key) -ForegroundColor Green }
    else { Write-Host ('FAIL: ' + $check.Key) -ForegroundColor Red; throw ('Validation failed: ' + $check.Key) }
}
$oneClickFunction = [regex]::Match($source,'(?s)function Invoke-OneClickSafeSetup\s*\{.*?(?=^function\s+[A-Za-z0-9_-]+\s*\{|\z)',[System.Text.RegularExpressions.RegexOptions]::Multiline)
if (-not $oneClickFunction.Success -or $oneClickFunction.Value -match 'Read-Host|Invoke-CleanResetAdvanced|Invoke-FullCleanReinstall|Remove-Item.+\.omniroute|Remove-Item.+\.claude') {
    throw 'One-click safe setup must not prompt for input or call destructive cleanup.'
}
Write-Host 'PASS: One-click path contains no destructive cleanup or Read-Host.' -ForegroundColor Green
$oneClick = Get-Content -LiteralPath (Join-Path $root 'OneClick-Install.cmd') -Raw
if ($oneClick -notmatch '-OneClick\s+-NoPause') { throw 'One-click launcher does not use no-prompt mode.' }
$runManager = Get-Content -LiteralPath (Join-Path $root 'Run-Manager.cmd') -Raw
if ($runManager -match 'OneClick-Install\.cmd') { throw 'Run-Manager must open the restored menu, not force one-click mode.' }
Write-Host 'PASS: Separate menu and one-click launchers.' -ForegroundColor Green
if ($runManager -notmatch 'mode con: cols=150 lines=48') { throw 'Run-Manager does not set a wide console for the side-by-side monitor.' }
Write-Host 'PASS: Monitor console width.' -ForegroundColor Green
Write-Host ''
Write-Host 'All static package checks passed. This does not replace a real Windows installation test.' -ForegroundColor Cyan
