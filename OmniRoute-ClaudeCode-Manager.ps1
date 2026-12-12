#requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$OneClick,
    [switch]$NoPause,
    [switch]$WhatIf
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

$script:AppVersion = '8.0.0'
$script:UserRoot = if ($env:USERPROFILE) { $env:USERPROFILE } else { [Environment]::GetFolderPath('UserProfile') }
$script:RootDir = Join-Path $script:UserRoot 'OmniRoute-ClaudeCode-Manager'
$script:LogDir = Join-Path $script:RootDir 'Logs'
$script:ReportDir = Join-Path $script:RootDir 'Reports'
$script:TempDir = Join-Path $script:RootDir 'Temp'
$script:RunId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-PID' + $PID
$script:LogFile = Join-Path $script:LogDir ("Run-{0}.log" -f $script:RunId)
$script:ReportFile = Join-Path $script:ReportDir ("Report-{0}.json" -f $script:RunId)
$script:Errors = New-Object 'System.Collections.Generic.List[string]'
$script:Warnings = New-Object 'System.Collections.Generic.List[string]'
$script:Actions = New-Object 'System.Collections.Generic.List[string]'
$script:Outcomes = [ordered]@{
    OmniRoute = 'Not checked'
    ClaudeCode = 'Not checked'
    OmniRouteVersion = $null
    ClaudeCodeVersion = $null
    OmniRouteTarget = $null
    ClaudeCodeTarget = $null
    OmniRouteSkipped = $false
    ClaudeCodeSkipped = $false
    OmniRouteLatestMatch = $false
    ClaudeCodeLatestMatch = $false
    UserPathUpdated = $false
    RuntimeCheck = 'Not run automatically (may migrate settings); manual check remains available'
}
$script:Online = $null
$script:NpmPath = $null
$script:ProgressEstimateNoteShown = $false
$script:ProgressLast = 0
$script:ExitCode = 0
$script:MinimumFreeGB = 5
$script:CleanResetCompleted = $false
$script:ForceClaudeInstall = $false
$script:ForceOmniRouteInstall = $false
$script:ProxyUri = $null
$script:ClaudeInstallWatch = $null
$proxyValueAtStartup = if ($env:HTTPS_PROXY) { $env:HTTPS_PROXY } elseif ($env:HTTP_PROXY) { $env:HTTP_PROXY } elseif ($env:ALL_PROXY) { $env:ALL_PROXY } else { $null }
if ($proxyValueAtStartup) {
    try {
        $script:ProxyUri = [uri]$proxyValueAtStartup
        $PSDefaultParameterValues['Invoke-RestMethod:Proxy'] = $script:ProxyUri
        $PSDefaultParameterValues['Invoke-WebRequest:Proxy'] = $script:ProxyUri
    } catch { $script:ProxyUri = $null }
}

New-Item -ItemType Directory -Path $script:LogDir,$script:ReportDir,$script:TempDir -Force | Out-Null

function Write-Log {
    param(
        [Parameter(Mandatory=$true)][string]$Message,
        [ValidateSet('INFO','OK','WARN','ERROR','STEP')][string]$Level = 'INFO'
    )
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Level,$Message
    $color = switch ($Level) { 'OK' {'Green'} 'WARN' {'Yellow'} 'ERROR' {'Red'} 'STEP' {'Cyan'} default {'Gray'} }
    Write-Host $line -ForegroundColor $color
    try { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 } catch { }
    if ($Level -eq 'ERROR') { [void]$script:Errors.Add($Message) }
    if ($Level -eq 'WARN') { [void]$script:Warnings.Add($Message) }
}


function Add-Action {
    param([Parameter(Mandatory=$true)][string]$Message)
    [void]$script:Actions.Add($Message)
    Write-Log -Message $Message -Level INFO
}

function Write-Banner {
    Clear-Host
    Write-Host ''
    Write-Host '====================================================================' -ForegroundColor DarkCyan
    Write-Host '       OmniRoute + Claude Code CLI | ONE-CLICK SETUP MANAGER' -ForegroundColor Cyan
    Write-Host ('                              Version {0}' -f $script:AppVersion) -ForegroundColor Gray
    Write-Host '  Resumable downloads | Verified backup/restore | Component manager' -ForegroundColor Gray
    Write-Host '====================================================================' -ForegroundColor DarkCyan
    if ($WhatIf) { Write-Host '  PREVIEW MODE: no changes will be made.' -ForegroundColor Yellow }
    Write-Host ('  Log: {0}' -f $script:LogFile) -ForegroundColor DarkGray
    Write-Host ''
}

function Set-TaskProgress {
    param(
        [string]$Activity,
        [string]$Status,
        [int]$Percent,
        [int]$Id = 1
    )
    $bounded = [int][math]::Max(0,[math]::Min(100,$Percent))
    if ($Id -eq 1) {
        if ($bounded -lt $script:ProgressLast) { $bounded = $script:ProgressLast }
        if ($bounded -gt $script:ProgressLast) { $script:ProgressLast = $bounded }
    }
    Write-Progress -Id $Id -Activity $Activity -Status ("{0}% | {1}" -f $bounded,$Status) -PercentComplete $bounded
}

function Complete-TaskProgress {
    param([string]$Activity,[int]$Id = 1)
    Write-Progress -Id $Id -Activity $Activity -Completed
}

function Get-CommandPaths {
    param([Parameter(Mandatory=$true)][string]$Name)
    $paths = New-Object 'System.Collections.Generic.List[string]'
    try {
        foreach ($item in @(Get-Command -Name $Name -All -ErrorAction SilentlyContinue)) {
            foreach ($propName in @('Path','Source','Definition')) {
                $prop = $item.PSObject.Properties[$propName]
                if ($prop -and $prop.Value -is [string] -and (Test-Path -LiteralPath $prop.Value -PathType Leaf)) {
                    [void]$paths.Add($prop.Value)
                }
            }
        }
    } catch { }
    try {
        $whereExe = Join-Path $env:SystemRoot 'System32\where.exe'
        if (Test-Path -LiteralPath $whereExe) {
            foreach ($line in @(& $whereExe $Name 2>$null)) {
                if ($line -is [string] -and (Test-Path -LiteralPath $line.Trim() -PathType Leaf)) { [void]$paths.Add($line.Trim()) }
            }
        }
    } catch { }
    return @($paths | Select-Object -Unique)
}

function Resolve-CommandPath {
    param([Parameter(Mandatory=$true)][string]$Name)
    $candidates = @(Get-CommandPaths -Name $Name)
    $preferred = switch -Regex ($Name) {
        '^(npm|omniroute|claude)$' { @('.cmd','.exe','.ps1','.bat'); break }
        default { @('.exe','.cmd','.bat','.ps1') }
    }
    foreach ($ext in $preferred) {
        $found = @($candidates | Where-Object { [IO.Path]::GetExtension($_).Equals($ext,[StringComparison]::OrdinalIgnoreCase) })
        if ($found.Count -gt 0) { return [string]$found[0] }
    }
    if ($candidates.Count -gt 0) { return [string]$candidates[0] }
    return $null
}

function Refresh-ProcessPath {
    $machinePath = [Environment]::GetEnvironmentVariable('Path','Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path','User')
    $parts = @()
    if ($env:Path) { $parts += ($env:Path -split ';') }
    if ($machinePath) { $parts += ($machinePath -split ';') }
    if ($userPath) { $parts += ($userPath -split ';') }
    $clean = @($parts | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_.Trim().Trim('"').TrimEnd('\')) } | Select-Object -Unique)
    $env:Path = $clean -join ';'
}

function Test-PathContains {
    param([AllowNull()][string]$PathValue,[Parameter(Mandatory=$true)][string]$Directory)
    if ([string]::IsNullOrWhiteSpace($PathValue) -or [string]::IsNullOrWhiteSpace($Directory)) { return $false }
    $target = [Environment]::ExpandEnvironmentVariables($Directory).Trim().Trim('"').TrimEnd('\')
    foreach ($part in ($PathValue -split ';')) {
        if ([string]::IsNullOrWhiteSpace($part)) { continue }
        $candidate = [Environment]::ExpandEnvironmentVariables($part).Trim().Trim('"').TrimEnd('\')
        if ($candidate.Equals($target,[StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Add-UserPathEntry {
    param([Parameter(Mandatory=$true)][string]$Directory,[switch]$Prepend)
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return $false }
    if ($WhatIf) {
        Write-Log -Level WARN -Message ('WhatIf: would add current-user PATH entry: ' + $Directory)
        return $false
    }
    $userPath = [Environment]::GetEnvironmentVariable('Path','User')
    $machinePath = [Environment]::GetEnvironmentVariable('Path','Machine')
    if ($Prepend) {
        $parts = @()
        $parts += $Directory
        if ($userPath) { $parts += @($userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and -not (Test-PathContains -PathValue $_ -Directory $Directory) }) }
        $newValue = (@($parts | ForEach-Object { $_.Trim().Trim('"') } | Select-Object -Unique) -join ';')
        if ($newValue.Length -gt 30000) { Write-Log -Level ERROR -Message 'User PATH is near the Windows length limit. Priority PATH change was blocked.'; return $false }
        try {
            [Environment]::SetEnvironmentVariable('Path',$newValue,'User')
            $processParts = @($env:Path -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and -not (Test-PathContains -PathValue $_ -Directory $Directory) })
            $env:Path = (@($Directory) + $processParts) -join ';'
            Refresh-ProcessPath
            $script:Outcomes.UserPathUpdated = $true
            Write-Log -Level OK -Message ('Moved directory to the front of current-user PATH: ' + $Directory)
            return $true
        } catch { Write-Log -Level ERROR -Message ('Could not prioritize User PATH: ' + $_.Exception.Message); return $false }
    }
    if ((Test-PathContains -PathValue $userPath -Directory $Directory) -or (Test-PathContains -PathValue $machinePath -Directory $Directory)) {
        Refresh-ProcessPath
        return $true
    }
    $parts = @()
    if ($userPath) { $parts += ($userPath -split ';') }
    $parts += $Directory
    $newValue = (@($parts | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim().Trim('"') } | Select-Object -Unique) -join ';')
    if ($newValue.Length -gt 30000) {
        Write-Log -Level ERROR -Message 'User PATH is near the Windows length limit. Automatic PATH modification was blocked.'
        return $false
    }
    try {
        [Environment]::SetEnvironmentVariable('Path',$newValue,'User')
        Refresh-ProcessPath
        $script:Outcomes.UserPathUpdated = $true
        Write-Log -Level OK -Message ('Added directory to User PATH: ' + $Directory)
        return $true
    } catch {
        Write-Log -Level ERROR -Message ('Could not update User PATH: ' + $_.Exception.Message)
        return $false
    }
}

function Invoke-Capture {
    param([Parameter(Mandatory=$true)][string]$FilePath,[string[]]$Arguments = @())
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        return [pscustomobject]@{ ExitCode=127; Text='Executable not found'; FilePath=$FilePath }
    }
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $global:LASTEXITCODE = $null
        if ([IO.Path]::GetExtension($FilePath).ToLowerInvariant() -in @('.cmd','.bat')) {
            # Run npm-style command shims through cmd.exe explicitly.
            # PowerShell 5.1 does not expose batch-shim execution consistently through direct invocation.
            $cmdExe = Join-Path $env:SystemRoot 'System32\cmd.exe'
            if (-not (Test-Path -LiteralPath $cmdExe -PathType Leaf)) {
                return [pscustomobject]@{ ExitCode=127; Text='cmd.exe not found'; FilePath=$FilePath }
            }
            $parts = @((Quote-CmdToken -Value $FilePath))
            foreach ($arg in $Arguments) { $parts += (Quote-CmdToken -Value ([string]$arg)) }
            $commandLine = $parts -join ' '
            $output = @(& $cmdExe /d /s /c ('"' + $commandLine + '"') 2>&1 | ForEach-Object { [string]$_ })
        } else {
            $output = @(& $FilePath @Arguments 2>&1 | ForEach-Object { [string]$_ })
        }
        $success = $?
        $code = 0
        if ($null -ne $global:LASTEXITCODE) { $code = [int]$global:LASTEXITCODE }
        elseif (-not $success) { $code = 1 }
        return [pscustomobject]@{ ExitCode=$code; Text=($output -join [Environment]::NewLine).Trim(); FilePath=$FilePath }
    } catch {
        return [pscustomobject]@{ ExitCode=1; Text=$_.Exception.Message; FilePath=$FilePath }
    } finally { $ErrorActionPreference = $previous }
}

function Quote-CmdToken {
    param([string]$Value)
    if ($Value -match '[\s&()<>^|]') { return '"' + ($Value -replace '"','""') + '"' }
    return $Value
}

function Invoke-LongCommand {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [Parameter(Mandatory=$true)][string]$Description,
        [int]$ProgressStart = 0,
        [int]$ProgressEnd = 90,
        [int]$ExpectedSeconds = 600,
        [int]$TimeoutSeconds = 5400,
        [int]$IdleTimeoutSeconds = 0,
        [int[]]$SuccessExitCodes = @(0),
        [switch]$NonFatal
    )
    if ($WhatIf) {
        Write-Log -Level WARN -Message ('WhatIf: skipped command: ' + $Description)
        return [pscustomobject]@{ ExitCode=0; Output=''; OutputFile=$null }
    }
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        Write-Log -Level ERROR -Message ('Executable not found for task: ' + $FilePath)
        return [pscustomobject]@{ ExitCode=127; Output='Executable not found'; OutputFile=$null }
    }
    $outFile = Join-Path $script:LogDir ("Task-{0}-{1}.log" -f ($Description -replace '[^A-Za-z0-9_-]','_'),(Get-Date -Format 'HHmmss'))
    $cmdExe = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $parts = @((Quote-CmdToken -Value $FilePath))
    foreach ($arg in $Arguments) { $parts += (Quote-CmdToken -Value ([string]$arg)) }
    $commandBody = ($parts -join ' ') + ' 1> ' + (Quote-CmdToken -Value $outFile) + ' 2>&1'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $cmdExe
    $psi.Arguments = '/d /s /c "' + $commandBody + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $script:RootDir
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    Write-Log -Level STEP -Message ('Starting task: ' + $Description)
    Write-Log -Message ('Command: {0} {1}' -f $FilePath,($Arguments -join ' '))
    try { [void]$process.Start() }
    catch {
        if ($NonFatal) { Write-Log -Level WARN -Message ('Could not start fallback task {0}: {1}' -f $Description,$_.Exception.Message) } else { Write-Log -Level ERROR -Message ('Could not start {0}: {1}' -f $Description,$_.Exception.Message) }
        return [pscustomobject]@{ ExitCode=1; Output=$_.Exception.Message; OutputFile=$null }
    }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $lastPercent = 0
    $lastTail = ''
    $lastWriteUtc = [datetime]::MinValue
    $lastOutputChange = [datetime]::UtcNow
    $timedOut = $false
    $timeoutReason = $null
    $overallActivity = 'One-click setup: ' + $Description
    if (-not $script:ProgressEstimateNoteShown) {
        Write-Host 'Progress uses download percentages/byte counts when reported by the tool; otherwise it is a time-based estimate.' -ForegroundColor DarkGray
        $script:ProgressEstimateNoteShown = $true
    }
    while (-not $process.HasExited) {
        $process.Refresh()
        if ($TimeoutSeconds -gt 0 -and $watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            $timedOut = $true
            $timeoutReason = 'overall timeout'
            if ($NonFatal) { Write-Log -Level WARN -Message ('Task timeout reached; stopping fallback process tree: ' + $Description) } else { Write-Log -Level ERROR -Message ('Task timeout reached; stopping process tree: ' + $Description) }
            try {
                $taskkill = Join-Path $env:SystemRoot 'System32\taskkill.exe'
                if (Test-Path -LiteralPath $taskkill) {
                    $killArgs = @('/PID',[string]$process.Id,'/T','/F')
                    [void](Invoke-Capture -FilePath $taskkill -Arguments $killArgs)
                } else {
                    $process.Kill()
                }
            } catch {
                try { $process.Kill() } catch { }
            }
            break
        }
        $elapsed = $watch.Elapsed.ToString('hh\:mm\:ss')
        try {
            $outItem = Get-Item -LiteralPath $outFile -ErrorAction SilentlyContinue
            if ($outItem -and $outItem.LastWriteTimeUtc -gt $lastWriteUtc) {
                $lastWriteUtc = $outItem.LastWriteTimeUtc
                $lastOutputChange = [datetime]::UtcNow
            }
            $tail = Get-Content -LiteralPath $outFile -Tail 1 -ErrorAction SilentlyContinue
            if ($tail) { $lastTail = [string]$tail }
        } catch { }

        # Prefer actual percentage or transferred/total byte counts when the package manager
        # writes them to stdout/stderr. If not, use a clearly labelled monotonic time estimate.
        $reportedPercent = $null
        if ($lastTail) {
            $percentMatches = [regex]::Matches($lastTail,'(?i)(?<![\d.])(\d{1,3}(?:[.,]\d+)?)\s*%')
            if ($percentMatches.Count -gt 0) {
                $rawPercent = $percentMatches[$percentMatches.Count-1].Groups[1].Value.Replace(',','.')
                try { $reportedPercent = [double]::Parse($rawPercent,[Globalization.CultureInfo]::InvariantCulture) } catch { $reportedPercent = $null }
            }
            if ($null -eq $reportedPercent) {
                $transfer = [regex]::Match($lastTail,'(?i)(?<done>\d+(?:[.,]\d+)?)\s*(?<doneUnit>B|KB|MB|GB)\s*/\s*(?<total>\d+(?:[.,]\d+)?)\s*(?<totalUnit>B|KB|MB|GB)')
                if ($transfer.Success) {
                    $scale = @{ B=1.0; KB=1KB; MB=1MB; GB=1GB }
                    $doneNumber = [double]::Parse($transfer.Groups['done'].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
                    $totalNumber = [double]::Parse($transfer.Groups['total'].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
                    $doneBytes = $doneNumber * $scale[$transfer.Groups['doneUnit'].Value.ToUpperInvariant()]
                    $totalBytes = $totalNumber * $scale[$transfer.Groups['totalUnit'].Value.ToUpperInvariant()]
                    if ($totalBytes -gt 0) { $reportedPercent = 100.0 * $doneBytes / $totalBytes }
                }
            }
        }
        if ($null -ne $reportedPercent) {
            $inner = [int][math]::Floor([math]::Min(98.0,[math]::Max(1.0,$reportedPercent)))
            $progressLabel = 'Reported download progress'
        } else {
            $expected = [math]::Max(60.0,[double]$ExpectedSeconds)
            $ratio = [math]::Max(0.0,($watch.Elapsed.TotalSeconds / $expected))
            if ($ratio -le 1.0) {
                $normalizer = (1.0 - [math]::Exp(-3.0))
                $fraction = 0.88 * (1.0 - [math]::Exp(-3.0 * $ratio)) / $normalizer
            } else {
                $overrun = $ratio - 1.0
                $fraction = 0.88 + (0.11 * (1.0 - [math]::Exp(-1.0 * $overrun / 2.0)))
            }
            $inner = [int][math]::Floor([math]::Min(98.0,[math]::Max(1.0,99.0 * $fraction)))
            $progressLabel = 'Estimated task progress'
        }
        if ($inner -lt $lastPercent) { $inner = $lastPercent }
        $lastPercent = $inner
        $overall = [int]($ProgressStart + (($ProgressEnd - $ProgressStart) * ($inner / 100.0)))
        $idle = [datetime]::UtcNow - $lastOutputChange
        if ($IdleTimeoutSeconds -gt 0 -and $idle.TotalSeconds -ge $IdleTimeoutSeconds) {
            $timedOut = $true
            $timeoutReason = ('no output for {0} seconds' -f $IdleTimeoutSeconds)
            if ($NonFatal) { Write-Log -Level WARN -Message ('Silent-process watchdog stopped task after {0}: {1}' -f $timeoutReason,$Description) } else { Write-Log -Level ERROR -Message ('Silent-process watchdog stopped task after {0}: {1}' -f $timeoutReason,$Description) }
            try { $taskkill = Join-Path $env:SystemRoot 'System32\taskkill.exe'; if (Test-Path -LiteralPath $taskkill) { [void](Invoke-Capture -FilePath $taskkill -Arguments @('/PID',[string]$process.Id,'/T','/F')) } else { $process.Kill() } } catch { try { $process.Kill() } catch { } }
            break
        }
        $status = "$progressLabel`: $inner% | Elapsed: $elapsed"
        if ($idle.TotalMinutes -ge 2) { $status += (' | No new output for {0:mm\:ss}; process still active' -f $idle) }
        if ($lastTail) {
            $shortTail = $lastTail.Trim()
            if ($shortTail.Length -gt 90) { $shortTail = $shortTail.Substring(0,87) + '...' }
            $status += ' | ' + $shortTail
        } else { $status += ' | Working...' }
        Set-TaskProgress -Activity $overallActivity -Status $status -Percent $overall
        Start-Sleep -Milliseconds 900
    }
    try { $process.WaitForExit() } catch { }
    $watch.Stop()
    $exitCode = if ($timedOut) { 1460 } else { [int]$process.ExitCode }
    if ($timedOut -and $timeoutReason) { Write-Log -Level WARN -Message ('Task stopped by watchdog: ' + $timeoutReason) }
    $outputText = ''
    try {
        if (Test-Path -LiteralPath $outFile) {
            $outputText = (Get-Content -LiteralPath $outFile -Raw -ErrorAction SilentlyContinue)
            Write-Host ''
            Write-Host ('--- Last output from: {0} ---' -f $Description) -ForegroundColor DarkGray
            foreach ($line in @(Get-Content -LiteralPath $outFile -Tail 12 -ErrorAction SilentlyContinue)) { Write-Host $line }
            Write-Host '----------------------------------------' -ForegroundColor DarkGray
        }
    } catch { }
    Complete-TaskProgress -Activity $overallActivity
    if ($SuccessExitCodes -contains $exitCode) {
        Write-Log -Level OK -Message ('Completed: {0} (exit code {1}; elapsed {2})' -f $Description,$exitCode,$watch.Elapsed.ToString('hh\:mm\:ss'))
    } else {
        if ($NonFatal) { Write-Log -Level WARN -Message ('Fallback attempt failed: {0}; exit code {1}; output log: {2}' -f $Description,$exitCode,$outFile) }
        else { Write-Log -Level ERROR -Message ('Failed: {0}; exit code {1}; output log: {2}' -f $Description,$exitCode,$outFile) }
    }
    return [pscustomobject]@{ ExitCode=$exitCode; Output=$outputText; OutputFile=$outFile; ElapsedSeconds=[math]::Round($watch.Elapsed.TotalSeconds,1) }
}

function Get-SemVer {
    param([AllowNull()][string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $m = [regex]::Match($Text,'(?<!\d)(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)(?!\d)')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Get-VersionObject {
    param([AllowNull()][string]$Text)
    $v = Get-SemVer $Text
    if (-not $v) { return $null }
    try { return [version]($v -replace '-.*$','') } catch { return $null }
}

function Get-GitHubAtomReleaseVersion {
    param([Parameter(Mandatory=$true)][string]$Repository)
    try {
        $uri = 'https://github.com/{0}/releases.atom' -f $Repository
        $response = Invoke-WebRequest -Uri $uri -Method Get -UseBasicParsing -TimeoutSec 15 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0' }
        if ($response.StatusCode -ge 200 -and $response.StatusCode -lt 300 -and $response.Content) {
            [xml]$feed = $response.Content
            $entry = @($feed.feed.entry) | Select-Object -First 1
            if ($entry) {
                $version = Get-SemVer ([string]$entry.title)
                if (-not $version) { $version = Get-SemVer ([string]$entry.id) }
                return $version
            }
        }
    } catch { }
    return $null
}

function Test-VersionAtLeast {
    param([AllowNull()][string]$Installed,[AllowNull()][string]$Target)
    $installedVersion = Get-VersionObject $Installed
    $targetVersion = Get-VersionObject $Target
    if (-not $installedVersion -or -not $targetVersion) { return $false }
    return ($installedVersion -ge $targetVersion)
}

function Get-OnlineVersions {
    Write-Log -Level STEP -Message 'Checking official npm and GitHub release metadata.'
    $result = [ordered]@{
        OmniRouteNpm = $null
        OmniRouteUnpackedSizeBytes = $null
        OmniRouteGitHubRelease = $null
        OmniRouteGitHubBranch = $null
        OmniRouteGitHubBranchName = $null
        OmniRouteGitHubCommit = $null
        ClaudeGitHubRelease = $null
        ClaudeNpmLatest = $null
        ClaudeNpmUnpackedSizeBytes = $null
        CheckedAt = (Get-Date).ToString('o')
    }
    if ($OneClick) { Set-TaskProgress -Activity 'One-click setup' -Status 'Querying npm registry for OmniRoute...' -Percent 13 }
    try {
        $data = Invoke-RestMethod -Uri 'https://registry.npmjs.org/omniroute/latest' -Method Get -TimeoutSec 15 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0'; 'Accept'='application/json' }
        if ($data.version) { $result.OmniRouteNpm = [string]$data.version }
        if ($data.dist -and $data.dist.unpackedSize) { $result.OmniRouteUnpackedSizeBytes = [int64]$data.dist.unpackedSize }
        Write-Log -Level OK -Message ('OmniRoute npm latest: ' + $result.OmniRouteNpm)
    } catch { Write-Log -Level WARN -Message ('OmniRoute npm lookup failed: ' + $_.Exception.Message) }
    if ($OneClick) { Set-TaskProgress -Activity 'One-click setup' -Status 'Checking OmniRoute GitHub Release...' -Percent 15 }
    try {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/cheaper-inference/OmniRoute/releases/latest' -Method Get -TimeoutSec 15 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0'; 'Accept'='application/vnd.github+json' }
        $result.OmniRouteGitHubRelease = Get-SemVer ([string]$rel.tag_name)
    } catch {
        Write-Log -Level WARN -Message ('OmniRoute GitHub release API unavailable: ' + $_.Exception.Message)
        $result.OmniRouteGitHubRelease = Get-GitHubAtomReleaseVersion -Repository 'cheaper-inference/OmniRoute'
        if ($result.OmniRouteGitHubRelease) { Write-Log -Level OK -Message ('OmniRoute GitHub Release (Atom fallback): ' + $result.OmniRouteGitHubRelease) }
    }
    if ($OneClick) { Set-TaskProgress -Activity 'One-click setup' -Status 'Checking OmniRoute GitHub branch metadata...' -Percent 16 }
    try {
        $repo = Invoke-RestMethod -Uri 'https://api.github.com/repos/cheaper-inference/OmniRoute' -Method Get -TimeoutSec 15 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0'; 'Accept'='application/vnd.github+json' }
        if ($repo.default_branch) {
            $result.OmniRouteGitHubBranchName = [string]$repo.default_branch
            $branchEscaped = [uri]::EscapeDataString([string]$repo.default_branch).Replace('%2F','/')
            $pkg = Invoke-RestMethod -Uri ("https://raw.githubusercontent.com/cheaper-inference/OmniRoute/{0}/package.json" -f $branchEscaped) -Method Get -TimeoutSec 15
            if ($pkg.version) { $result.OmniRouteGitHubBranch = [string]$pkg.version }
            try {
                $commit = Invoke-RestMethod -Uri ("https://api.github.com/repos/cheaper-inference/OmniRoute/commits?sha={0}&per_page=1" -f $branchEscaped) -Method Get -TimeoutSec 15 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0' }
                if (@($commit).Count -gt 0) { $result.OmniRouteGitHubCommit = [string]$commit[0].sha }
            } catch { }
        }
    } catch { Write-Log -Level WARN -Message ('OmniRoute branch metadata unavailable: ' + $_.Exception.Message) }
    if ($OneClick) { Set-TaskProgress -Activity 'One-click setup' -Status 'Querying official Claude Code npm package...' -Percent 18 }
    try {
        $claudePkg = Invoke-RestMethod -Uri 'https://registry.npmjs.org/@anthropic-ai%2fclaude-code/latest' -Method Get -TimeoutSec 15 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0'; 'Accept'='application/json' }
        if ($claudePkg.version) { $result.ClaudeNpmLatest = [string]$claudePkg.version }
        if ($claudePkg.dist -and $claudePkg.dist.unpackedSize) { $result.ClaudeNpmUnpackedSizeBytes = [int64]$claudePkg.dist.unpackedSize }
        Write-Log -Level OK -Message ('Claude Code npm latest: ' + $result.ClaudeNpmLatest)
    } catch { Write-Log -Level WARN -Message ('Claude Code npm registry lookup failed: ' + $_.Exception.Message) }
    if ($OneClick) { Set-TaskProgress -Activity 'One-click setup' -Status 'Checking Claude Code GitHub Release...' -Percent 19 }
    try {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/anthropics/claude-code/releases/latest' -Method Get -TimeoutSec 15 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0'; 'Accept'='application/vnd.github+json' }
        $result.ClaudeGitHubRelease = Get-SemVer ([string]$rel.tag_name)
        Write-Log -Level OK -Message ('Claude Code GitHub latest release: ' + $result.ClaudeGitHubRelease)
    } catch {
        Write-Log -Level WARN -Message ('Claude Code GitHub release API unavailable: ' + $_.Exception.Message)
        $result.ClaudeGitHubRelease = Get-GitHubAtomReleaseVersion -Repository 'anthropics/claude-code'
        if ($result.ClaudeGitHubRelease) { Write-Log -Level OK -Message ('Claude Code GitHub Release (Atom fallback): ' + $result.ClaudeGitHubRelease) }
    }
    return [pscustomobject]$result
}

function Get-NpmGlobalPrefix {
    if (-not $script:NpmPath) { $script:NpmPath = Resolve-CommandPath 'npm' }
    if (-not $script:NpmPath) { return $null }
    $r = Invoke-Capture -FilePath $script:NpmPath -Arguments @('prefix','-g')
    if ($r.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($r.Text)) { return $null }
    return (($r.Text -split '[\r\n]+')[0]).Trim().Trim('"')
}

function Get-NpmGlobalRoot {
    if (-not $script:NpmPath) { $script:NpmPath = Resolve-CommandPath 'npm' }
    if (-not $script:NpmPath) { return $null }
    $r = Invoke-Capture -FilePath $script:NpmPath -Arguments @('root','-g')
    if ($r.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($r.Text)) { return $null }
    return (($r.Text -split '[\r\n]+')[0]).Trim().Trim('"')
}

function Get-NpmPackageInfo {
    param([Parameter(Mandatory=$true)][string]$PackageName)
    $root = Get-NpmGlobalRoot
    $prefix = Get-NpmGlobalPrefix
    $result = [ordered]@{ Version=$null; Root=$null; PackageJson=$null; Prefix=$prefix; GitHead=$null }
    $relative = $PackageName.Replace('/','\')
    $candidateRoots = New-Object 'System.Collections.Generic.List[string]'
    if ($root) { [void]$candidateRoots.Add($root) }
    if ($prefix) {
        foreach ($candidateRoot in @((Join-Path $prefix 'node_modules'),(Join-Path $prefix 'lib\node_modules'))) {
            if (-not $candidateRoots.Contains($candidateRoot)) { [void]$candidateRoots.Add($candidateRoot) }
        }
    }
    foreach ($candidateRoot in $candidateRoots) {
        $packageRoot = Join-Path $candidateRoot $relative
        $packageJson = Join-Path $packageRoot 'package.json'
        if (Test-Path -LiteralPath $packageJson -PathType Leaf) {
            try {
                $p = Get-Content -LiteralPath $packageJson -Raw -ErrorAction Stop | ConvertFrom-Json
                $result.Version = [string]$p.version
                $result.Root = $packageRoot
                $result.PackageJson = $packageJson
                if ($p.gitHead) { $result.GitHead = [string]$p.gitHead }
                break
            } catch {
                Write-Log -Level WARN -Message ('Could not parse package metadata at ' + $packageJson)
            }
        }
    }
    return [pscustomobject]$result
}

function Get-ToolVersion {
    param([AllowNull()][string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $r = Invoke-Capture -FilePath $Path -Arguments @('--version')
    if ($r.ExitCode -ne 0) { return $null }
    return Get-SemVer $r.Text
}

function Get-OmniRouteState {
    Refresh-ProcessPath
    $npmInfo = Get-NpmPackageInfo -PackageName 'omniroute'
    $prefix = $npmInfo.Prefix
    $shim = $null
    if ($prefix) {
        foreach ($candidate in @((Join-Path $prefix 'omniroute.cmd'),(Join-Path $prefix 'omniroute.exe'),(Join-Path $prefix 'omniroute.ps1'))) {
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { $shim = $candidate; break }
        }
    }
    if (-not $shim) { $shim = Resolve-CommandPath 'omniroute' }
    $cliVersion = Get-ToolVersion -Path $shim
    if (-not $prefix -and $shim) { $prefix = Split-Path -Parent $shim }
    $pathUser = if ($prefix) { Test-PathContains -PathValue ([Environment]::GetEnvironmentVariable('Path','User')) -Directory $prefix } else { $false }
    $pathMachine = if ($prefix) { Test-PathContains -PathValue ([Environment]::GetEnvironmentVariable('Path','Machine')) -Directory $prefix } else { $false }
    $pathProcess = if ($prefix) { Test-PathContains -PathValue $env:Path -Directory $prefix } else { $false }
    $commandVisible = $false
    if ($shim) {
        foreach ($p in @(Get-CommandPaths -Name 'omniroute')) {
            if ($p.Equals($shim,[StringComparison]::OrdinalIgnoreCase)) { $commandVisible = $true; break }
        }
        if (-not $commandVisible -and $pathProcess) {
            Refresh-ProcessPath
            foreach ($p in @(Get-CommandPaths -Name 'omniroute')) { if ($p.Equals($shim,[StringComparison]::OrdinalIgnoreCase)) { $commandVisible=$true; break } }
        }
    }
    $versionConsistent = $null
    if ($npmInfo.Version -and $cliVersion) { $versionConsistent = ($npmInfo.Version -eq $cliVersion) }
    return [pscustomobject]@{
        PackageVersion=$npmInfo.Version
        CliVersion=$cliVersion
        GitHead=$npmInfo.GitHead
        PackageRoot=$npmInfo.Root
        ShimPath=$shim
        Prefix=$prefix
        PathUser=[bool]$pathUser
        PathMachine=[bool]$pathMachine
        PathProcess=[bool]$pathProcess
        CommandVisible=[bool]$commandVisible
        MetadataFound=[bool]$npmInfo.Version
        VersionConsistent=$versionConsistent
        Callable=[bool]($shim -and $cliVersion)
    }
}

function Get-ClaudeState {
    Refresh-ProcessPath
    $npmInfo = Get-NpmPackageInfo -PackageName '@anthropic-ai/claude-code'
    $prefix = $npmInfo.Prefix
    $native = Join-Path $script:UserRoot '.local\bin\claude.exe'
    $nativeExists = Test-Path -LiteralPath $native -PathType Leaf
    $nativeVersion = $null
    if ($nativeExists) { $nativeVersion = Get-ToolVersion -Path $native }

    $shim = $null
    $kind = 'Unknown'
    $version = $null

    # Prefer the first valid command Windows/PowerShell would resolve from PATH.
    # This avoids reporting a hidden Native copy when CMD actually resolves WinGet/npm first.
    foreach ($candidate in @(Get-CommandPaths -Name 'claude')) {
        $candidateVersion = Get-ToolVersion -Path $candidate
        if (-not $candidateVersion) { continue }
        $shim = $candidate
        $version = $candidateVersion
        if ($candidate.Equals($native,[StringComparison]::OrdinalIgnoreCase)) {
            $kind = 'Native'
        } elseif ($prefix -and (Test-PathContains -PathValue $prefix -Directory (Split-Path -Parent $candidate))) {
            $kind = 'npm'
        } else {
            $kind = 'PATH/Other'
        }
        break
    }

    # If no command is currently on PATH, still detect a valid per-user Native install
    # so the manager can repair PATH without downloading or replacing the executable.
    if (-not $shim -and $nativeVersion) {
        $shim = $native
        $kind = 'Native'
        $version = $nativeVersion
    }

    # Last fallback: npm command shim may exist outside the currently loaded PATH.
    if (-not $shim -and $prefix) {
        foreach ($candidate in @((Join-Path $prefix 'claude.cmd'),(Join-Path $prefix 'claude.exe'),(Join-Path $prefix 'claude.ps1'))) {
            if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
            $candidateVersion = Get-ToolVersion -Path $candidate
            if ($candidateVersion) {
                $shim = $candidate
                $kind = 'npm'
                $version = $candidateVersion
                break
            }
        }
    }

    # Remember an invalid Native file, but never treat it as callable.
    if (-not $shim -and $nativeExists) {
        $shim = $native
        $kind = 'Native'
        $version = $nativeVersion
    }

    $pathDir = if ($shim) { Split-Path -Parent $shim } else { $null }
    $pathUser = if ($pathDir) { Test-PathContains -PathValue ([Environment]::GetEnvironmentVariable('Path','User')) -Directory $pathDir } else { $false }
    $pathMachine = if ($pathDir) { Test-PathContains -PathValue ([Environment]::GetEnvironmentVariable('Path','Machine')) -Directory $pathDir } else { $false }

    return [pscustomobject]@{
        Version=$version
        Kind=$kind
        ShimPath=$shim
        NativePath=$(if ($nativeExists) { $native } else { $null })
        NativeCallable=[bool]$nativeVersion
        NpmVersion=$npmInfo.Version
        NpmPrefix=$prefix
        NpmPackageRoot=$npmInfo.Root
        PathPersistent=[bool]($pathUser -or $pathMachine)
        Callable=[bool]($shim -and $version)
    }
}

function Test-NodeCompatibility {
    $nodePath = Resolve-CommandPath 'node'
    if (-not $nodePath) { return [pscustomobject]@{ Compatible=$false; Version=$null; Reason='Node.js was not found.' } }
    $r = Invoke-Capture -FilePath $nodePath -Arguments @('--version')
    $v = Get-SemVer $r.Text
    if (-not $v) { return [pscustomobject]@{ Compatible=$false; Version=$r.Text; Reason='Node.js version could not be parsed.' } }
    $parsed = Get-VersionObject $v
    $ok = (($parsed.Major -eq 22 -and $parsed -ge [version]'22.22.2' -and $parsed -lt [version]'23.0.0') -or ($parsed.Major -ge 24 -and $parsed -lt [version]'27.0.0'))
    return [pscustomobject]@{ Compatible=$ok; Version=$v; Reason='Supported: >=22.22.2 <23 or >=24 <27.' }
}

function Get-DriveFreeGB {
    param([string]$PathValue)
    try {
        $full = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($PathValue))
        $driveRoot = [IO.Path]::GetPathRoot($full)
        $drive = New-Object -TypeName System.IO.DriveInfo -ArgumentList $driveRoot
        if ($drive.IsReady) { return [math]::Round(($drive.AvailableFreeSpace / 1GB),2) }
    } catch { }
    return $null
}

function Test-DiskPreflight {
    param([string[]]$Paths,[int]$RequiredGB = $script:MinimumFreeGB)
    $drives = @{}
    foreach ($path in $Paths) {
        if ([string]::IsNullOrWhiteSpace($path)) { continue }
        try {
            $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($path))
            if ($root) { $drives[$root] = $true }
        } catch { }
    }
    $ok = $true
    foreach ($root in $drives.Keys) {
        $free = Get-DriveFreeGB -PathValue $root
        if ($null -eq $free) {
            Write-Log -Level WARN -Message ('Free disk space could not be measured for ' + $root)
            continue
        }
        Write-Log -Message ('Available disk space on {0}: {1} GB' -f $root,$free)
        if ($free -lt $RequiredGB) {
            Write-Log -Level ERROR -Message ('Install blocked: {0} has only {1} GB free; {2} GB is required by the package-size preflight.' -f $root,$free,$RequiredGB)
            $ok = $false
        }
    }
    return $ok
}

function Get-InstallLocations {
    $prefix = Get-NpmGlobalPrefix
    $cache = $null
    if ($script:NpmPath) {
        $r = Invoke-Capture -FilePath $script:NpmPath -Arguments @('config','get','cache')
        if ($r.ExitCode -eq 0) { $cache = ($r.Text -split '[\r\n]+')[0].Trim() }
    }
    return @($prefix,$env:TEMP,$cache) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
}

function Get-FolderSizeBytes {
    param([string]$PathValue)
    try {
        $sum = (Get-ChildItem -LiteralPath $PathValue -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        if ($null -eq $sum) { return [int64]0 }
        return [int64]$sum
    } catch { return [int64]0 }
}

function Backup-NpmPackage {
    param(
        [AllowNull()][string]$PackageRoot,
        [AllowNull()][string]$Prefix,
        [Parameter(Mandatory=$true)][string]$Label
    )
    if ([string]::IsNullOrWhiteSpace($PackageRoot) -or -not (Test-Path -LiteralPath $PackageRoot -PathType Container)) { return $null }
    $size = Get-FolderSizeBytes -PathValue $PackageRoot
    $parent = Split-Path -Parent $PackageRoot
    $freeGB = Get-DriveFreeGB -PathValue $parent
    $sizeGB = [math]::Round(($size / 1GB),2)
    if ($null -ne $freeGB -and ($freeGB - $sizeGB) -lt 3.0) {
        Write-Log -Level ERROR -Message ("Update blocked: backing up the existing {0} package ({1} GB) would leave less than 3 GB free." -f $Label,$sizeGB)
        return [pscustomobject]@{ Success=$false; PackageRoot=$PackageRoot; BackupPath=$null; Prefix=$Prefix }
    }
    $backupFolder = Join-Path (Join-Path $script:RootDir 'Backups\Packages') ("{0}-{1}" -f $Label,$script:RunId)
    $backupPackage = Join-Path $backupFolder (Split-Path -Leaf $PackageRoot)
    $backupShims = Join-Path $backupFolder 'shims'
    try {
        New-Item -ItemType Directory -Path $backupFolder -Force | Out-Null
        Write-Log -Level INFO -Message ("Creating a rollback copy of installed package {0} ({1} GB)." -f $Label,$sizeGB)
        $robocopy = Resolve-CommandPath 'robocopy.exe'
        if ($robocopy) {
            $copyResult = Invoke-LongCommand -FilePath $robocopy -Arguments @($PackageRoot,$backupPackage,'/E','/COPY:DAT','/DCOPY:DAT','/R:1','/W:1','/XJ') -Description ('Backup npm package ' + $Label) -ProgressStart 3 -ProgressEnd 12 -ExpectedSeconds 180 -TimeoutSeconds 1800 -SuccessExitCodes @(0,1,2,3,4,5,6,7)
            if ($copyResult.ExitCode -gt 7) { throw ('Robocopy failed with exit code ' + $copyResult.ExitCode) }
        } else {
            Copy-Item -LiteralPath $PackageRoot -Destination $backupFolder -Recurse -Force -ErrorAction Stop
        }
        if (-not (Test-Path -LiteralPath (Join-Path $backupPackage 'package.json') -PathType Leaf)) {
            throw 'Package backup verification failed: package.json is missing.'
        }
        if ($Prefix -and (Test-Path -LiteralPath $Prefix -PathType Container)) {
            New-Item -ItemType Directory -Path $backupShims -Force | Out-Null
            foreach ($ext in @('.cmd','.ps1','.exe','.bat')) {
                $shim = Join-Path $Prefix ((Split-Path -Leaf $PackageRoot) + $ext)
                if (Test-Path -LiteralPath $shim -PathType Leaf) { Copy-Item -LiteralPath $shim -Destination $backupShims -Force }
            }
            if ($Label -eq 'claude-code') {
                foreach ($ext in @('.cmd','.ps1','.exe','.bat')) {
                    $shim = Join-Path $Prefix ('claude' + $ext)
                    if (Test-Path -LiteralPath $shim -PathType Leaf) { Copy-Item -LiteralPath $shim -Destination $backupShims -Force }
                }
            }
        }
        Add-Action ("Created rollback backup for {0} package at {1}" -f $Label,$backupFolder)
        return [pscustomobject]@{ Success=$true; PackageRoot=$PackageRoot; BackupPath=$backupPackage; BackupFolder=$backupFolder; BackupShims=$backupShims; Prefix=$Prefix }
    } catch {
        Write-Log -Level ERROR -Message ("Could not back up existing {0} package: {1}" -f $Label,$_.Exception.Message)
        return [pscustomobject]@{ Success=$false; PackageRoot=$PackageRoot; BackupPath=$null; Prefix=$Prefix }
    }
}

function Restore-NpmPackageBackup {
    param($Backup)
    if (-not $Backup -or -not $Backup.Success -or -not $Backup.BackupPath) { return $false }
    try {
        $original = [string]$Backup.PackageRoot
        if (Test-Path -LiteralPath $original) { Remove-Item -LiteralPath $original -Recurse -Force -ErrorAction Stop }
        $originalParent = Split-Path -Parent $original
        New-Item -ItemType Directory -Path $originalParent -Force | Out-Null
        Copy-Item -LiteralPath $Backup.BackupPath -Destination $originalParent -Recurse -Force -ErrorAction Stop
        if ($Backup.Prefix -and $Backup.BackupShims -and (Test-Path -LiteralPath $Backup.BackupShims -PathType Container)) {
            foreach ($file in @(Get-ChildItem -LiteralPath $Backup.BackupShims -File -ErrorAction SilentlyContinue)) {
                Copy-Item -LiteralPath $file.FullName -Destination $Backup.Prefix -Force
            }
        }
        Refresh-ProcessPath
        Write-Log -Level OK -Message ('Rollback restored previous package files: ' + $original)
        Add-Action ('Restored previous ' + (Split-Path -Leaf $original) + ' package after failed update.')
        return $true
    } catch {
        Write-Log -Level ERROR -Message ('Automatic package rollback failed: ' + $_.Exception.Message)
        return $false
    }
}

function Get-OmniRoutePackageTarget {
    if ($script:Online -and $script:Online.OmniRouteNpm) { return [string]$script:Online.OmniRouteNpm }
    return $null
}

function Install-OrUpdateOmniRoute {
    param($State)
    if (-not $script:NpmPath) { $script:NpmPath = Resolve-CommandPath 'npm' }
    if (-not $script:NpmPath) {
        Write-Log -Level ERROR -Message 'npm was not found. OmniRoute installation cannot proceed. Node.js/npm were left untouched.'
        $script:Outcomes.OmniRoute = 'Blocked: npm missing'
        return $false
    }
    $node = Test-NodeCompatibility
    if (-not $node.Compatible) {
        Write-Log -Level ERROR -Message ('OmniRoute installation blocked: ' + $node.Reason)
        $script:Outcomes.OmniRoute = 'Blocked: incompatible Node.js'
        return $false
    }
    $target = Get-OmniRoutePackageTarget
    if (-not $target) {
        Write-Log -Level ERROR -Message 'OmniRoute latest version could not be verified from npm. No installation was attempted.'
        $script:Outcomes.OmniRoute = 'Blocked: latest version unavailable'
        return $false
    }
    $script:Outcomes.OmniRouteTarget = $target
    $locations = Get-InstallLocations
    $requiredGB = [double]$script:MinimumFreeGB
    if ($script:Online -and $script:Online.OmniRouteUnpackedSizeBytes) {
        $unpackedGB = [double]$script:Online.OmniRouteUnpackedSizeBytes / 1GB
        $dynamicRequirement = [math]::Ceiling(($unpackedGB * 2.0) + 2.0)
        $requiredGB = [math]::Max($requiredGB,$dynamicRequirement)
    }
    if (-not (Test-DiskPreflight -Paths $locations -RequiredGB ([int]$requiredGB))) {
        $script:Outcomes.OmniRoute = 'Blocked: low disk space'
        return $false
    }
    # Follow the current stable release guidance: block lifecycle scripts and include optional dependencies.
    $backup = $null
    if ($State -and $State.ShimPath -and -not $State.PackageRoot) {
        $script:Outcomes.OmniRoute = 'Blocked: existing package location is unknown'
        Write-Log -Level ERROR -Message 'An OmniRoute command shim exists but its package directory could not be identified. The existing installation was preserved; automatic overwrite was blocked.'
        return $false
    }
    if ($State -and $State.PackageRoot -and ($script:ForceOmniRouteInstall -or ($State.PackageVersion -and $State.PackageVersion -ne $target) -or -not $State.Callable)) {
        $backup = Backup-NpmPackage -PackageRoot $State.PackageRoot -Prefix $State.Prefix -Label 'omniroute'
        if ($backup -and -not $backup.Success) {
            $script:Outcomes.OmniRoute = 'Blocked: existing package backup failed'
            Write-Log -Level ERROR -Message 'Existing OmniRoute files were preserved; update was not attempted because rollback backup could not be verified.'
            return $false
        }
    }
    # An explicitly requested reinstall first removes only the application package after a
    # verified package+shim backup. User configuration folders remain untouched.
    if ($script:ForceOmniRouteInstall -and $State -and $State.PackageRoot -and (Test-Path -LiteralPath $State.PackageRoot -PathType Container)) {
        if (-not $backup -or -not $backup.Success) {
            Write-Log -Level ERROR -Message 'OmniRoute reinstall blocked: a verified rollback package backup is required.'
            return $false
        }
        $removeOld = Invoke-LongCommand -FilePath $script:NpmPath -Arguments @('uninstall','-g','omniroute') -Description 'Remove OmniRoute package before requested reinstall' -ProgressStart 14 -ProgressEnd 20 -ExpectedSeconds 120 -TimeoutSeconds 600 -NonFatal
        Refresh-ProcessPath
        $removedState = Get-OmniRouteState
        if ($removeOld.ExitCode -ne 0 -or $removedState.PackageRoot -or $removedState.Callable) {
            [void](Restore-NpmPackageBackup -Backup $backup)
            Write-Log -Level ERROR -Message 'OmniRoute package removal was not verified. The previous package was restored and reinstall was stopped.'
            return $false
        }
        Write-Log -Level OK -Message 'Previous OmniRoute package removed after a verified rollback backup; reinstall will now proceed.'
    }

    # Current upstream release guidance uses --ignore-scripts and --include=optional.
    $args = @('install','-g','--ignore-scripts','--include=optional','--no-fund','--no-audit','--progress=true',('omniroute@' + $target))
    $r = Invoke-LongCommand -FilePath $script:NpmPath -Arguments $args -Description ('Install/update OmniRoute ' + $target) -ProgressStart 22 -ProgressEnd 54 -ExpectedSeconds 1500
    if ($r.ExitCode -ne 0) {
        if ($backup -and $backup.Success) { [void](Restore-NpmPackageBackup -Backup $backup) }
        $script:Outcomes.OmniRoute = 'Failed: npm install exit ' + $r.ExitCode
        return $false
    }
    Refresh-ProcessPath
    $after = Get-OmniRouteState
    if ($after.ShimPath -and $after.Prefix -and -not ($after.PathUser -or $after.PathMachine)) {
        [void](Add-UserPathEntry -Directory $after.Prefix)
        $after = Get-OmniRouteState
    }
    if ($after.CliVersion -eq $target -and $after.Callable -and ($after.PathUser -or $after.PathMachine)) {
        $script:Outcomes.OmniRoute = 'Installed/updated and verified (official npm stable channel)'
        $script:Outcomes.OmniRouteVersion = $after.CliVersion
        $script:Outcomes.OmniRouteLatestMatch = [bool]($after.CliVersion -eq $target)
        Add-Action ('OmniRoute installed and verified: ' + $after.CliVersion)
        return $true
    }
    $script:Outcomes.OmniRoute = 'Install command succeeded but post-install verification failed'
    Write-Log -Level ERROR -Message ('OmniRoute post-install verification failed. CLI={0}; target={1}; shim={2}; persistentPATH={3}' -f $after.CliVersion,$target,$after.ShimPath,($after.PathUser -or $after.PathMachine))
    if ($backup -and $backup.Success) { [void](Restore-NpmPackageBackup -Backup $backup) }
    return $false
}

function Invoke-HttpDownloadWithProgress {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [Parameter(Mandatory=$true)][string]$Destination,
        [Parameter(Mandatory=$true)][string]$Description,
        [int]$ProgressStart = 0,
        [int]$ProgressEnd = 10
    )
    $request = $null
    $response = $null
    $inputStream = $null
    $outputStream = $null
    $downloaded = [int64]0
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force -ErrorAction Stop }
        $request = [System.Net.HttpWebRequest]::Create($Uri)
        $request.Method = 'GET'
        $request.UserAgent = 'OmniRoute-ClaudeCode-Manager/8.0.0'
        $request.Accept = 'text/plain, application/octet-stream, */*'
        $request.AllowAutoRedirect = $true
        $request.Timeout = 45000
        $request.ReadWriteTimeout = 45000

        $proxyValue = if ($env:HTTPS_PROXY) { $env:HTTPS_PROXY } elseif ($env:HTTP_PROXY) { $env:HTTP_PROXY } elseif ($env:ALL_PROXY) { $env:ALL_PROXY } else { $null }
        if ($proxyValue) {
            try { $request.Proxy = New-Object -TypeName System.Net.WebProxy -ArgumentList $proxyValue } catch { }
        } else {
            $request.Proxy = [System.Net.WebRequest]::DefaultWebProxy
        }

        Set-TaskProgress -Activity $Description -Status 'Connecting to the official HTTPS endpoint...' -Percent $ProgressStart
        $asyncResponse = $request.BeginGetResponse($null,$null)
        while (-not $asyncResponse.AsyncWaitHandle.WaitOne(900)) {
            if ($watch.Elapsed.TotalSeconds -ge 45) {
                try { $request.Abort() } catch { }
                throw 'Connection timed out after 45 seconds.'
            }
            $connectStep = [int][math]::Min([math]::Max(1,($ProgressEnd - $ProgressStart - 1)),[math]::Floor($watch.Elapsed.TotalSeconds / 20))
            $connectPercent = [int]($ProgressStart + $connectStep)
            Set-TaskProgress -Activity $Description -Status ('Connecting... elapsed {0}' -f $watch.Elapsed.ToString('hh\:mm\:ss')) -Percent $connectPercent
        }
        $response = [System.Net.HttpWebResponse]$request.EndGetResponse($asyncResponse)
        if ($response.StatusCode -ne [System.Net.HttpStatusCode]::OK) {
            throw ('HTTP status was ' + [int]$response.StatusCode + ' ' + $response.StatusDescription)
        }
        if (-not $response.ResponseUri -or $response.ResponseUri.Scheme -ne 'https') {
            throw 'The installer download did not remain on HTTPS after redirects.'
        }

        $total = [int64]$response.ContentLength
        $contentType = [string]$response.ContentType
        $inputStream = $response.GetResponseStream()
        $outputStream = New-Object -TypeName System.IO.FileStream -ArgumentList @($Destination,[System.IO.FileMode]::Create,[System.IO.FileAccess]::Write,[System.IO.FileShare]::None)
        $buffer = New-Object byte[] (65536)
        while (($read = $inputStream.Read($buffer,0,$buffer.Length)) -gt 0) {
            $outputStream.Write($buffer,0,$read)
            $downloaded += $read
            if ($total -gt 0) {
                $fraction = [double]$downloaded / [double]$total
                $localPercent = [int][math]::Min(99,[math]::Floor($fraction * 100))
                $overall = [int]($ProgressStart + (($ProgressEnd - $ProgressStart) * ($localPercent / 100.0)))
                $status = ('Downloaded {0:N1} / {1:N1} MB ({2}%) | {3}' -f ($downloaded/1MB),($total/1MB),$localPercent,$watch.Elapsed.ToString('hh\:mm\:ss'))
            } else {
                $localPercent = [int][math]::Min(95,(10 + ($watch.Elapsed.TotalSeconds / 4)))
                $overall = [int]($ProgressStart + (($ProgressEnd - $ProgressStart) * ($localPercent / 100.0)))
                $status = ('Downloaded {0:N1} MB | Size not advertised | {1}' -f ($downloaded/1MB),$watch.Elapsed.ToString('hh\:mm\:ss'))
            }
            Set-TaskProgress -Activity $Description -Status $status -Percent $overall
        }
        $outputStream.Flush()
        $outputStream.Close()
        $outputStream = $null
        if ($total -gt 0 -and $downloaded -ne $total) {
            throw ('Incomplete download: received {0} of {1} bytes.' -f $downloaded,$total)
        }
        $watch.Stop()
        Write-Log -Level OK -Message ('Downloaded {0} bytes from {1}; content-type={2}; elapsed={3}' -f $downloaded,$response.ResponseUri.Host,$contentType,$watch.Elapsed.ToString('hh\:mm\:ss'))
        return [pscustomobject]@{ Success=$true; Bytes=$downloaded; ContentType=$contentType; FinalUri=$response.ResponseUri.AbsoluteUri; ElapsedSeconds=[math]::Round($watch.Elapsed.TotalSeconds,1) }
    } catch {
        $message = $_.Exception.Message
        try {
            if ($_.Exception.Response -and $_.Exception.Response -is [System.Net.HttpWebResponse]) {
                $statusCode = [int]$_.Exception.Response.StatusCode
                $message = ('HTTP {0} {1}: {2}' -f $statusCode,$_.Exception.Response.StatusDescription,$message)
            }
        } catch { }
        Write-Log -Level WARN -Message ('Download failed: ' + $message)
        try { if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue } } catch { }
        $watch.Stop()
        return [pscustomobject]@{ Success=$false; Bytes=$downloaded; ContentType=$null; FinalUri=$null; ElapsedSeconds=[math]::Round($watch.Elapsed.TotalSeconds,1); Error=$message }
    } finally {
        if ($outputStream) { try { $outputStream.Dispose() } catch { } }
        if ($inputStream) { try { $inputStream.Dispose() } catch { } }
        if ($response) { try { $response.Dispose() } catch { } }
        if ($request) { try { $request.Abort() } catch { } }
        Complete-TaskProgress -Activity $Description
    }
}

function Invoke-ResumableHttpDownload {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [Parameter(Mandatory=$true)][string]$Destination,
        [Parameter(Mandatory=$true)][string]$Description,
        [int64]$ExpectedBytes = 0,
        [int]$ProgressStart = 0,
        [int]$ProgressEnd = 10,
        [int]$MaxAttempts = 3
    )
    $parent = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $lastProgress = $ProgressStart
    $lastError = $null
    for ($attempt=1; $attempt -le $MaxAttempts; $attempt++) {
        $request = $null; $response = $null; $inputStream = $null; $outputStream = $null
        $existing = 0L
        if (Test-Path -LiteralPath $Destination -PathType Leaf) {
            try { $existing = [int64](Get-Item -LiteralPath $Destination -Force).Length } catch { $existing = 0L }
        }
        try {
            $request = [System.Net.HttpWebRequest]::Create($Uri)
            $request.Method = 'GET'
            $request.UserAgent = 'OmniRoute-ClaudeCode-Manager/8.0.0'
            $request.Accept = 'application/octet-stream, application/json, */*'
            $request.AllowAutoRedirect = $true
            $request.Timeout = 45000
            $request.ReadWriteTimeout = 45000
            $request.KeepAlive = $true
            if ($existing -gt 0) { $request.AddRange([int64]$existing) }
            $proxyValue = if ($env:HTTPS_PROXY) { $env:HTTPS_PROXY } elseif ($env:HTTP_PROXY) { $env:HTTP_PROXY } elseif ($env:ALL_PROXY) { $env:ALL_PROXY } else { $null }
            if ($proxyValue) { try { $request.Proxy = New-Object -TypeName System.Net.WebProxy -ArgumentList $proxyValue } catch { } }
            else { $request.Proxy = [System.Net.WebRequest]::DefaultWebProxy }

            Set-TaskProgress -Activity $Description -Status ('Attempt {0}/{1}: connecting; elapsed {2}' -f $attempt,$MaxAttempts,$watch.Elapsed.ToString('hh\:mm\:ss')) -Percent $lastProgress
            $response = [System.Net.HttpWebResponse]$request.GetResponse()
            if ($response.StatusCode -notin @([System.Net.HttpStatusCode]::OK,[System.Net.HttpStatusCode]::PartialContent)) {
                throw ('Unexpected HTTP status: ' + [int]$response.StatusCode)
            }
            if (-not $response.ResponseUri -or $response.ResponseUri.Scheme -ne 'https') { throw 'Download redirected away from HTTPS.' }

            $append = ($existing -gt 0 -and $response.StatusCode -eq [System.Net.HttpStatusCode]::PartialContent)
            if ($append) {
                $contentRange = [string]$response.Headers['Content-Range']
                $rangeMatch = [regex]::Match($contentRange,'^bytes\s+(\d+)-(\d+)/(\d+|\*)$', 'IgnoreCase')
                if (-not $rangeMatch.Success -or [int64]$rangeMatch.Groups[1].Value -ne $existing) {
                    throw ('Server returned an invalid resume range. Existing={0}; Content-Range={1}' -f $existing,$contentRange)
                }
            }
            if (-not $append) { $existing = 0L }
            $remainingLength = [int64]$response.ContentLength
            $totalBytes = if ($ExpectedBytes -gt 0) { $ExpectedBytes } elseif ($remainingLength -gt 0) { $existing + $remainingLength } else { 0L }
            $mode = if ($append) { [System.IO.FileMode]::Append } else { [System.IO.FileMode]::Create }
            $inputStream = $response.GetResponseStream()
            $outputStream = New-Object -TypeName System.IO.FileStream -ArgumentList @($Destination,$mode,[System.IO.FileAccess]::Write,[System.IO.FileShare]::None)
            $receivedThisAttempt = 0L
            $buffer = New-Object byte[] (262144)
            $lastFlush = 0L
            while (($read = $inputStream.Read($buffer,0,$buffer.Length)) -gt 0) {
                $outputStream.Write($buffer,0,$read)
                $receivedThisAttempt += $read
                if (($receivedThisAttempt - $lastFlush) -ge 4194304) { $outputStream.Flush(); $lastFlush = $receivedThisAttempt }
                $currentBytes = $existing + $receivedThisAttempt
                if ($totalBytes -gt 0) {
                    $local = [int][math]::Min(99,[math]::Floor(($currentBytes / [double]$totalBytes) * 100.0))
                    $overall = [int]($ProgressStart + (($ProgressEnd - $ProgressStart) * ($local / 100.0)))
                    if ($overall -gt $lastProgress) { $lastProgress = $overall }
                    $status = ('Attempt {0}/{1}: {2:N1}/{3:N1} MB ({4}%) | elapsed {5}' -f $attempt,$MaxAttempts,($currentBytes/1MB),($totalBytes/1MB),$local,$watch.Elapsed.ToString('hh\:mm\:ss'))
                } else {
                    $currentFileBytes = $currentBytes
                    $local = [int][math]::Min(95,(10 + ($watch.Elapsed.TotalSeconds / 12)))
                    $overall = [int]($ProgressStart + (($ProgressEnd - $ProgressStart) * ($local / 100.0)))
                    if ($overall -gt $lastProgress) { $lastProgress = $overall }
                    $status = ('Attempt {0}/{1}: {2:N1} MB received; total size unknown; elapsed {3}' -f $attempt,$MaxAttempts,($currentFileBytes/1MB),$watch.Elapsed.ToString('hh\:mm\:ss'))
                }
                Set-TaskProgress -Activity $Description -Status $status -Percent $lastProgress
            }
            $outputStream.Flush()
            $outputStream.Dispose(); $outputStream=$null
            $inputStream.Dispose(); $inputStream=$null
            $response.Dispose(); $response=$null
            $actual = [int64](Get-Item -LiteralPath $Destination -Force).Length
            if ($ExpectedBytes -gt 0 -and $actual -ne $ExpectedBytes) {
                throw ('Incomplete download: expected {0} bytes but received {1} bytes.' -f $ExpectedBytes,$actual)
            }
            if ($totalBytes -gt 0 -and $actual -lt $totalBytes) { throw ('Incomplete HTTP body: expected at least {0} bytes but received {1} bytes.' -f $totalBytes,$actual) }
            $watch.Stop()
            Complete-TaskProgress -Activity $Description
            Write-Log -Level OK -Message ('Verified transfer completed: {0} bytes from {1}; elapsed {2}; attempts={3}' -f $actual,([uri]$Uri).Host,$watch.Elapsed.ToString('hh\:mm\:ss'),$attempt)
            return [pscustomobject]@{ Success=$true; Bytes=$actual; Attempts=$attempt; ElapsedSeconds=[math]::Round($watch.Elapsed.TotalSeconds,1); Uri=$Uri }
        } catch {
            $lastError = $_.Exception.Message
            $rangeResponse = $null
            try { $rangeResponse = $_.Exception.Response } catch { }
            if ($rangeResponse -and $rangeResponse -is [System.Net.HttpWebResponse] -and [int]$rangeResponse.StatusCode -eq 416 -and $ExpectedBytes -gt 0 -and (Test-Path -LiteralPath $Destination -PathType Leaf)) {
                $retainedLength = [int64](Get-Item -LiteralPath $Destination -Force).Length
                if ($retainedLength -eq $ExpectedBytes) {
                    try { $rangeResponse.Dispose() } catch { }
                    $watch.Stop(); Complete-TaskProgress -Activity $Description
                    Write-Log -Level OK -Message ('Retained partial file already has the expected byte length ({0}); SHA256 validation will decide whether it is usable.' -f $retainedLength)
                    return [pscustomobject]@{ Success=$true; Bytes=$retainedLength; Attempts=$attempt; ElapsedSeconds=[math]::Round($watch.Elapsed.TotalSeconds,1); Uri=$Uri; CompletedByRangeCheck=$true }
                }
            }
            try { if ($outputStream) { $outputStream.Flush(); $outputStream.Dispose(); $outputStream=$null } } catch { }
            try { if ($inputStream) { $inputStream.Dispose(); $inputStream=$null } } catch { }
            try { if ($response) { $response.Dispose(); $response=$null } } catch { }
            try { if ($request) { $request.Abort() } } catch { }
            if ($attempt -lt $MaxAttempts) {
                Write-Log -Level WARN -Message ('Download attempt {0}/{1} failed; preserving partial data and retrying: {2}' -f $attempt,$MaxAttempts,$lastError)
                $waitSeconds = [int][math]::Min(20,(2 * $attempt))
                $reached = [int]$ProgressStart + [int][math]::Min(2,($attempt-1))
                if ($reached -gt $lastProgress) { $lastProgress = $reached }
                Set-TaskProgress -Activity $Description -Status ('Retrying in {0}s; partial file retained; elapsed {1}' -f $waitSeconds,$watch.Elapsed.ToString('hh\:mm\:ss')) -Percent $lastProgress
                Start-Sleep -Seconds $waitSeconds
            }
        } finally {
            try { if ($outputStream) { $outputStream.Dispose() } } catch { }
            try { if ($inputStream) { $inputStream.Dispose() } } catch { }
            try { if ($response) { $response.Dispose() } } catch { }
            try { if ($request) { $request.Abort() } } catch { }
        }
    }
    $watch.Stop()
    Complete-TaskProgress -Activity $Description
    Write-Log -Level WARN -Message ('Resumable download failed after {0} attempts: {1}' -f $MaxAttempts,$lastError)
    return [pscustomobject]@{ Success=$false; Bytes=$(if (Test-Path -LiteralPath $Destination) { [int64](Get-Item -LiteralPath $Destination).Length } else { 0L }); Attempts=$MaxAttempts; ElapsedSeconds=[math]::Round($watch.Elapsed.TotalSeconds,1); Error=$lastError }
}

function Get-ClaudeBinaryManifestInfo {
    param([Parameter(Mandatory=$true)][string]$Version)
    $architecture = if ([Environment]::Is64BitOperatingSystem -and ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64')) { 'win32-arm64' } else { 'win32-x64' }
    $manifestUrls = @(
        ('https://downloads.claude.ai/claude-code-releases/{0}/manifest.json' -f $Version),
        ('https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases/{0}/manifest.json' -f $Version)
    )
    foreach ($manifestUri in $manifestUrls) {
        try {
            $manifest = Invoke-RestMethod -Uri $manifestUri -Method Get -TimeoutSec 25 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0'; 'Accept'='application/json' }
            $platformInfo = $null
            if ($manifest.platforms) {
                $platformProperty = $manifest.platforms.PSObject.Properties | Where-Object { $_.Name -eq $architecture } | Select-Object -First 1
                if ($platformProperty) { $platformInfo = $platformProperty.Value }
            }
            if (-not $platformInfo) {
                $platformProperty = $manifest.PSObject.Properties | Where-Object { $_.Name -eq $architecture } | Select-Object -First 1
                if ($platformProperty) { $platformInfo = $platformProperty.Value }
            }
            if ($platformInfo) {
                $checksum = $null; $size = 0L; $binaryUrl = $null
                foreach ($key in @('checksum','sha256','sha256sum','sha256Checksum','hash')) {
                    $property = $platformInfo.PSObject.Properties[$key]
                    if ($property -and [string]$property.Value -match '^[A-Fa-f0-9]{64}$') { $checksum = ([string]$property.Value).ToUpperInvariant(); break }
                }
                foreach ($key in @('size','bytes','sizeBytes','contentLength')) {
                    $property = $platformInfo.PSObject.Properties[$key]
                    if ($property) { try { $size = [int64]$property.Value } catch { } }
                }
                foreach ($key in @('url','downloadUrl','download_url')) {
                    $property = $platformInfo.PSObject.Properties[$key]
                    if ($property -and [string]$property.Value -match '^https://') { $binaryUrl = [string]$property.Value; break }
                }
                if ($checksum) {
                    if (-not $binaryUrl) {
                        $binaryUrl = 'https://downloads.claude.ai/claude-code-releases/{0}/{1}/claude.exe' -f $Version,$architecture
                    }
                    Write-Log -Level OK -Message ('Claude binary manifest verified for {0}; source={1}; expected-size={2}' -f $architecture,([uri]$manifestUri).Host,$size)
                    return [pscustomobject]@{ Version=$Version; Architecture=$architecture; SHA256=$checksum; Size=$size; Uri=$binaryUrl; ManifestUri=$manifestUri; Source='Anthropic release manifest' }
                }
            }
            Write-Log -Level WARN -Message ('Claude manifest did not contain a SHA256 for {0}: {1}' -f $architecture,$manifestUri)
        } catch {
            Write-Log -Level WARN -Message ('Claude manifest source unavailable ({0}): {1}' -f ([uri]$manifestUri).Host,$_.Exception.Message)
        }
    }

    # A pinned WinGet manifest is a secondary checksum source; it is not used to lower the target version.
    $wingetManifest = 'https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/a/Anthropic/ClaudeCode/{0}/Anthropic.ClaudeCode.installer.yaml' -f $Version
    try {
        $response = Invoke-WebRequest -Uri $wingetManifest -Method Get -UseBasicParsing -TimeoutSec 25 -Headers @{ 'User-Agent'='OmniRoute-ClaudeCode-Manager/8.0.0' }
        $yaml = [string]$response.Content
        $archToken = if ($architecture -eq 'win32-arm64') { 'arm64' } else { 'x64' }
        $blockPattern = '(?ms)^- Architecture:\s*' + [regex]::Escape($archToken) + '\s*\r?\n(?<body>.*?)(?=^- Architecture:|^ManifestType:|\z)'
        $block = [regex]::Match($yaml,$blockPattern)
        if ($block.Success) {
            $body = $block.Groups['body'].Value
            $urlMatch = [regex]::Match($body,'(?im)^\s*InstallerUrl:\s*(https://\S+)')
            $hashMatch = [regex]::Match($body,'(?im)^\s*InstallerSha256:\s*([A-Fa-f0-9]{64})')
            if ($urlMatch.Success -and $hashMatch.Success) {
                Write-Log -Level OK -Message ('Claude binary checksum found in the pinned Microsoft WinGet manifest for ' + $Version)
                return [pscustomobject]@{ Version=$Version; Architecture=$architecture; SHA256=$hashMatch.Groups[1].Value.ToUpperInvariant(); Size=0L; Uri=$urlMatch.Groups[1].Value; ManifestUri=$wingetManifest; Source='Microsoft WinGet manifest checksum' }
            }
        }
    } catch { Write-Log -Level WARN -Message ('Microsoft WinGet checksum manifest unavailable: ' + $_.Exception.Message) }
    return $null
}

function Try-InstallClaudeDirectBinary {
    param([ValidateSet('Default','Native')][string]$DestinationMode = 'Default')
    $target = if ($script:Online -and $script:Online.ClaudeGitHubRelease) { [string]$script:Online.ClaudeGitHubRelease } elseif ($script:Online -and $script:Online.ClaudeNpmLatest) { [string]$script:Online.ClaudeNpmLatest } else { $null }
    if (-not $target) {
        Write-Log -Level WARN -Message 'Direct Claude binary fallback requires a verified release/npm version; no target version is available.'
        return $false
    }
    $manifest = Get-ClaudeBinaryManifestInfo -Version $target
    if (-not $manifest -or -not $manifest.SHA256) {
        Write-Log -Level WARN -Message 'Direct Claude binary fallback was skipped because no trusted SHA256 manifest was available.'
        return $false
    }

    $locations = @((Join-Path $script:UserRoot '.local\bin'),$script:TempDir)
    if (-not (Test-DiskPreflight -Paths $locations -RequiredGB 3)) {
        $script:Outcomes.ClaudeCode = 'Blocked: insufficient disk space for verified direct binary install'
        return $false
    }

    $downloadPath = Join-Path $script:TempDir ('claude-{0}-{1}.exe.verified' -f $target,$manifest.Architecture)
    $reuseVerifiedDownload = $false
    if (Test-Path -LiteralPath $downloadPath -PathType Leaf) {
        try {
            $cachedLength = [int64](Get-Item -LiteralPath $downloadPath -Force).Length
            $cachedHash = (Get-FileHash -LiteralPath $downloadPath -Algorithm SHA256).Hash.ToUpperInvariant()
            if (($manifest.Size -le 0 -or $cachedLength -eq [int64]$manifest.Size) -and $cachedHash -eq $manifest.SHA256) {
                $reuseVerifiedDownload = $true
                Write-Log -Level OK -Message 'Reusing a previously completed Claude binary whose SHA256 still matches the current manifest.'
            } else { Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue }
        } catch { Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue }
    }
    $downloadUris = New-Object 'System.Collections.Generic.List[string]'
    if ($manifest.Uri) { [void]$downloadUris.Add([string]$manifest.Uri) }
    $fallbackUri = 'https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases/{0}/{1}/claude.exe' -f $target,$manifest.Architecture
    if (-not $downloadUris.Contains($fallbackUri)) { [void]$downloadUris.Add($fallbackUri) }
    $downloadsUri = 'https://downloads.claude.ai/claude-code-releases/{0}/{1}/claude.exe' -f $target,$manifest.Architecture
    if (-not $downloadUris.Contains($downloadsUri)) { [void]$downloadUris.Add($downloadsUri) }

    $download = if ($reuseVerifiedDownload) { [pscustomobject]@{ Success=$true; Bytes=(Get-Item -LiteralPath $downloadPath).Length; Attempts=0 } } else { $null }
    $sourceIndex = 0
    if (-not $reuseVerifiedDownload) {
    foreach ($uri in $downloadUris) {
        $candidatePart = Join-Path $script:TempDir ('claude-{0}-{1}.source{2}.part' -f $target,$manifest.Architecture,$sourceIndex)
        $download = Invoke-ResumableHttpDownload -Uri $uri -Destination $candidatePart -Description ('Download Claude Code binary ' + $target) -ExpectedBytes ([int64]$manifest.Size) -ProgressStart 58 -ProgressEnd 76 -MaxAttempts 2
        if ($download.Success -and (Test-Path -LiteralPath $candidatePart -PathType Leaf)) {
            Move-Item -LiteralPath $candidatePart -Destination $downloadPath -Force
            Write-Log -Level OK -Message ('Resumable download source selected: {0}; source index={1}' -f ([uri]$uri).Host,$sourceIndex)
            break
        }
        if (Test-Path -LiteralPath $candidatePart -PathType Leaf) {
            $candidateLength = [int64](Get-Item -LiteralPath $candidatePart -Force).Length
            Write-Log -Level WARN -Message ('Mirror {0} failed; preserving its {1:N1} MB partial file for a later retry from this same mirror.' -f ([uri]$uri).Host,($candidateLength/1MB))
        }
        $sourceIndex++
    }
    }
    if (-not $download -or -not $download.Success -or -not (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
        Write-Log -Level WARN -Message 'All official direct binary mirrors failed. Source-specific partial downloads were retained in the Temp directory for a later resume.'
        return $false
    }

    try { $actualHash = (Get-FileHash -LiteralPath $downloadPath -Algorithm SHA256).Hash.ToUpperInvariant() }
    catch { Write-Log -Level WARN -Message ('Could not calculate downloaded Claude binary hash: ' + $_.Exception.Message); return $false }
    if ($actualHash -ne $manifest.SHA256) {
        Write-Log -Level WARN -Message ('Claude binary SHA256 mismatch. Expected {0}; actual {1}. The file was rejected and fallback will continue.' -f $manifest.SHA256,$actualHash)
        Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
        return $false
    }
    Write-Log -Level OK -Message 'Claude binary SHA256 matches the trusted release manifest.'

    try {
        $signature = Get-AuthenticodeSignature -FilePath $downloadPath
        if ($signature.Status -eq 'Valid') {
            if ($signature.SignerCertificate.Subject -notmatch 'Anthropic') { throw 'The downloaded binary is signed by an unexpected publisher.' }
            Write-Log -Level OK -Message 'Claude binary Authenticode signature is valid and identifies Anthropic.'
        } elseif ($signature.Status -eq 'NotSigned') {
            Write-Log -Level WARN -Message 'Binary is not Authenticode-signed on this host; the exact SHA256 still matches the trusted release manifest.'
        } else { throw ('Binary Authenticode status is not acceptable: ' + $signature.Status) }
    } catch {
        Write-Log -Level WARN -Message ('Claude binary signature validation failed; this candidate was rejected: ' + $_.Exception.Message)
        Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
        return $false
    }

    $testVersion = Get-ToolVersion -Path $downloadPath
    if (-not $testVersion -or $testVersion -ne $target) {
        Write-Log -Level WARN -Message ('Downloaded Claude binary version validation failed. Expected {0}; received {1}. Candidate rejected.' -f $target,$testVersion)
        Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue
        return $false
    }

    $installDir = Join-Path $script:UserRoot '.local\bin'
    if ($DestinationMode -eq 'Native') { Write-Log -Message 'Direct checksum-verified update is targeting the existing Native Claude location.' }
    $destination = Join-Path $installDir 'claude.exe'
    New-Item -ItemType Directory -Path $installDir -Force | Out-Null
    $stage = Join-Path $installDir ('claude.exe.new-' + $script:RunId)
    $rollbackName = Join-Path $installDir ('claude.exe.rollback-' + $script:RunId)
    $nativeBackup = $null
    if (Test-Path -LiteralPath $destination -PathType Leaf) {
        $nativeBackup = Backup-ClaudeNativeExecutable -PathValue $destination
        if (-not $nativeBackup -or -not $nativeBackup.Success) {
            Write-Log -Level WARN -Message 'Direct binary installation blocked because the existing native executable could not be backed up; the existing file was preserved.'
            return $false
        }
    }

    $oldMoved = $false
    $installationSucceeded = $false
    try {
        Copy-Item -LiteralPath $downloadPath -Destination $stage -Force -ErrorAction Stop
        $stageHash = (Get-FileHash -LiteralPath $stage -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($stageHash -ne $manifest.SHA256) { throw 'Staged Claude binary hash changed during copy.' }
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            Move-Item -LiteralPath $destination -Destination $rollbackName -Force -ErrorAction Stop
            $oldMoved = $true
        }
        Move-Item -LiteralPath $stage -Destination $destination -Force -ErrorAction Stop
        $installedVersion = Get-ToolVersion -Path $destination
        $installedHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($installedVersion -ne $target -or $installedHash -ne $manifest.SHA256) { throw 'Installed Claude binary failed post-copy version/hash validation.' }
        if (-not (Add-UserPathEntry -Directory $installDir -Prepend)) { throw 'Could not add the Native Claude installation directory to persistent User PATH.' }
        Refresh-ProcessPath
        $state = Get-ClaudeState
        if (-not $state.Callable -or $state.Version -ne $target -or -not $state.PathPersistent) { throw 'Claude binary was copied, but command/PATH verification failed.' }
        if ($oldMoved -and (Test-Path -LiteralPath $rollbackName)) { Remove-Item -LiteralPath $rollbackName -Force -ErrorAction SilentlyContinue }
        $script:Outcomes.ClaudeCode = 'Installed from official release binary with SHA256 verification'
        $script:Outcomes.ClaudeCodeVersion = $installedVersion
        $script:Outcomes.ClaudeCodeLatestMatch = $true
        Add-Action ('Installed Claude Code directly from its official binary; SHA256 verified: ' + $installedVersion)
        Write-Log -Level OK -Message ('Direct Claude install completed and verified at ' + $destination)
        $installationSucceeded = $true
        return $true
    } catch {
        Write-Log -Level WARN -Message ('Direct Claude binary candidate installation failed; fallback will continue: ' + $_.Exception.Message)
        try {
            if (Test-Path -LiteralPath $destination -PathType Leaf) { Remove-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue }
            if ($oldMoved -and (Test-Path -LiteralPath $rollbackName -PathType Leaf)) { Move-Item -LiteralPath $rollbackName -Destination $destination -Force -ErrorAction Stop }
            elseif ($nativeBackup -and $nativeBackup.Success) { [void](Restore-ClaudeNativeExecutable -Backup $nativeBackup) }
        } catch { Write-Log -Level ERROR -Message ('Claude direct-binary rollback failed: ' + $_.Exception.Message) }
        return $false
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue }
        if ($installationSucceeded -and (Test-Path -LiteralPath $downloadPath)) { Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue }
    }
}

function Try-InstallClaudeCmdBootstrap {
    $installer = Join-Path $script:TempDir 'claude-install.cmd'
    $download = $null
    for ($attempt=1; $attempt -le 2; $attempt++) {
        $download = Invoke-HttpDownloadWithProgress -Uri 'https://claude.ai/install.cmd' -Destination $installer -Description 'Download official Claude Code CMD installer' -ProgressStart 89 -ProgressEnd 90
        if ($download.Success) { break }
        if ($attempt -lt 2) { Write-Log -Level WARN -Message ('CMD installer download attempt {0} failed; retrying once.' -f $attempt); Start-Sleep -Seconds (2*$attempt) }
    }
    if (-not $download -or -not $download.Success -or -not (Test-Path -LiteralPath $installer -PathType Leaf)) { return $false }
    $content = ''
    try { $content = Get-Content -LiteralPath $installer -Raw -ErrorAction Stop } catch { }
    if ($content.Length -lt 80 -or $content.Length -gt 200000 -or $content -match '(?is)<!doctype\s+html|<html\b|Access Denied|403 Forbidden' -or $content -notmatch '(?im)\b(claude|powershell|curl|download)\b') {
        Write-Log -Level WARN -Message 'Official Claude CMD bootstrap failed content validation and was not executed.'
        return $false
    }
    $target = if ($script:Online -and $script:Online.ClaudeGitHubRelease) { [string]$script:Online.ClaudeGitHubRelease } else { $null }
    $prior = Get-ClaudeState
    $backup = $null
    if ($prior.NativePath -and (Test-Path -LiteralPath $prior.NativePath -PathType Leaf)) {
        $backup = Backup-ClaudeNativeExecutable -PathValue $prior.NativePath
        if (-not $backup -or -not $backup.Success) { return $false }
    }
    $cmd = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $run = Invoke-LongCommand -FilePath $cmd -Arguments @('/d','/s','/c',('"' + $installer + '"')) -Description 'Run official Claude Code CMD bootstrap fallback' -ProgressStart 90 -ProgressEnd 95 -ExpectedSeconds 300 -TimeoutSeconds 360 -NonFatal
    Refresh-ProcessPath
    $after = Get-ClaudeState
    if ($run.ExitCode -eq 0 -and $after.Callable -and $after.PathPersistent -and (-not $target -or (Test-VersionAtLeast -Installed $after.Version -Target $target))) {
        $script:Outcomes.ClaudeCode = 'Installed through official Anthropic CMD bootstrap and verified'
        $script:Outcomes.ClaudeCodeVersion = $after.Version
        $script:Outcomes.ClaudeCodeLatestMatch = [bool]($target -and $after.Version -eq $target)
        Add-Action ('Claude Code CMD bootstrap verified: ' + $after.Version)
        return $true
    }
    if ($backup -and $backup.Success) { [void](Restore-ClaudeNativeExecutable -Backup $backup) }
    Write-Log -Level WARN -Message ('Official CMD bootstrap did not produce a verified target CLI. Current version={0}' -f $after.Version)
    return $false
}

function Try-DownloadClaudeNativeInstaller {
    $target = if ($script:Online -and $script:Online.ClaudeGitHubRelease) { [string]$script:Online.ClaudeGitHubRelease } else { $null }
    $installer = Join-Path $script:TempDir 'claude-install.ps1'
    $download = $null
    for ($attempt=1; $attempt -le 2; $attempt++) {
        $download = Invoke-HttpDownloadWithProgress -Uri 'https://claude.ai/install.ps1' -Destination $installer -Description 'Download official Claude Code PowerShell installer' -ProgressStart 83 -ProgressEnd 84
        if ($download.Success) { break }
        if ($attempt -lt 2) { Write-Log -Level WARN -Message 'Native installer script fetch failed; retrying once.'; Start-Sleep -Seconds (2*$attempt) }
    }
    if (-not $download -or -not $download.Success -or -not (Test-Path -LiteralPath $installer -PathType Leaf)) {
        Write-Log -Level WARN -Message 'Official Claude installer script could not be downloaded after two attempts. WinGet and other fallbacks will be tried.'
        return $false
    }
    $content = ''
    try { $content = Get-Content -LiteralPath $installer -Raw -ErrorAction Stop } catch { }
    $looksHtml = ($content -match '(?is)<!doctype\s+html|<html\b|<head\b|<body\b|403\s+Forbidden|Access Denied|Cloudflare')
    $looksPowerShell = ($content.Length -gt 1000 -and $content -match '(?im)^\s*(param\s*\(|\[CmdletBinding|function\s+|\$[A-Za-z_][A-Za-z0-9_]*\s*=)')
    if ($looksHtml -or -not $looksPowerShell) {
        Write-Log -Level WARN -Message 'Claude installer response failed content validation (HTML, access-denied page, or unexpected format). It was not executed.'
        return $false
    }
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($installer,[ref]$tokens,[ref]$parseErrors)
    if (@($parseErrors).Count -gt 0) {
        Write-Log -Level WARN -Message 'Downloaded Claude installer failed PowerShell syntax validation. It was not executed.'
        return $false
    }
    try {
        $signature = Get-AuthenticodeSignature -FilePath $installer
        if ($signature.Status -notin @('Valid','NotSigned')) {
            Write-Log -Level WARN -Message ('Claude installer signature status is not acceptable: ' + $signature.Status)
            return $false
        }
        if ($signature.Status -eq 'Valid') {
            Write-Log -Level OK -Message 'Claude installer Authenticode signature is valid.'
        } else {
            Write-Log -Level INFO -Message 'Claude installer is unsigned; it will be executed only from the fixed official HTTPS origin after content and syntax validation.'
        }
    } catch {
        Write-Log -Level WARN -Message ('Could not inspect Claude installer signature: ' + $_.Exception.Message)
    }
    $powershell = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path -LiteralPath $powershell)) { $powershell = Resolve-CommandPath 'powershell.exe' }
    if (-not $powershell) { Write-Log -Level WARN -Message 'Windows PowerShell executable was not found.'; return $false }

    $priorState = Get-ClaudeState
    $priorNativeBackup = $null
    if ($priorState.NativePath -and (Test-Path -LiteralPath $priorState.NativePath -PathType Leaf)) {
        $priorNativeBackup = Backup-ClaudeNativeExecutable -PathValue $priorState.NativePath
        if (-not $priorNativeBackup -or -not $priorNativeBackup.Success) {
            Write-Log -Level ERROR -Message 'An existing Native Claude executable could not be backed up; the installer was not allowed to overwrite it.'
            return $false
        }
    }

    $run = Invoke-LongCommand -FilePath $powershell -Arguments @('-NoLogo','-NoProfile','-ExecutionPolicy','Bypass','-File',$installer) -Description 'Run validated official Claude Code installer' -ProgressStart 84 -ProgressEnd 88 -ExpectedSeconds 300 -TimeoutSeconds 360 -NonFatal
    if ($run.ExitCode -ne 0) {
        Write-Log -Level WARN -Message 'Official Claude native installer returned a failure code.'
        if ($priorNativeBackup -and $priorNativeBackup.Success) {
            [void](Restore-ClaudeNativeExecutable -Backup $priorNativeBackup)
        } elseif (-not $priorState.NativePath) {
            $partialNative = Join-Path $script:UserRoot '.local\bin\claude.exe'
            if ((Test-Path -LiteralPath $partialNative -PathType Leaf) -and -not (Get-ToolVersion -Path $partialNative)) {
                Remove-Item -LiteralPath $partialNative -Force -ErrorAction SilentlyContinue
                Write-Log -Level WARN -Message 'Removed only the invalid Native executable created during this failed attempt; no pre-existing file was present.'
            }
        }
        return $false
    }
    Refresh-ProcessPath
    $state = Get-ClaudeState
    if ($state.Callable -and -not $state.PathPersistent) {
        $nativeDir = Split-Path -Parent $state.ShimPath
        if (Add-UserPathEntry -Directory $nativeDir) { $state = Get-ClaudeState }
    }
    if ($state.Callable) {
        $script:Outcomes.ClaudeCodeVersion = $state.Version
        if ($target -and -not (Test-VersionAtLeast -Installed $state.Version -Target $target)) {
            $script:Outcomes.ClaudeCode = ('Native installer completed, but version {0} does not match latest GitHub release {1}' -f $state.Version,$target)
            Write-Log -Level WARN -Message 'Native installer completed but did not reach the latest GitHub release version.'
            if ($priorNativeBackup -and $priorNativeBackup.Success) {
                [void](Restore-ClaudeNativeExecutable -Backup $priorNativeBackup)
            } elseif (-not $priorState.NativePath -and $state.NativePath -and (Test-Path -LiteralPath $state.NativePath -PathType Leaf)) {
                Remove-Item -LiteralPath $state.NativePath -Force -ErrorAction SilentlyContinue
                Write-Log -Level WARN -Message 'Removed the newly-created but outdated Native executable; no pre-existing Claude binary was replaced.'
            }
            return $false
        }
        $script:Outcomes.ClaudeCode = 'Installed with official Native installer'
        $script:Outcomes.ClaudeCodeLatestMatch = [bool]($target -and $state.Version -eq $target)
        Add-Action ('Claude Code Native installation verified: ' + $state.Version)
        return $true
    }
    Write-Log -Level WARN -Message 'Native installer exited successfully but the claude command could not be verified.'
    if ($priorNativeBackup -and $priorNativeBackup.Success) {
        [void](Restore-ClaudeNativeExecutable -Backup $priorNativeBackup)
    } elseif (-not $priorState.NativePath) {
        $partialNative = Join-Path $script:UserRoot '.local\bin\claude.exe'
        if (Test-Path -LiteralPath $partialNative -PathType Leaf) {
            Remove-Item -LiteralPath $partialNative -Force -ErrorAction SilentlyContinue
            Write-Log -Level WARN -Message 'Removed an unverifiable Native executable created by this installation attempt.'
        }
    }
    return $false
}

function Try-InstallClaudeWinGet {
    param($State)
    $winget = Resolve-CommandPath 'winget.exe'
    if (-not $winget) {
        Write-Log -Level WARN -Message 'WinGet is unavailable. The manager will continue with the verified direct binary and official installer fallbacks.'
        return $false
    }

    $before = if ($State) { $State } else { Get-ClaudeState }
    $target = if ($script:Online -and $script:Online.ClaudeGitHubRelease) { [string]$script:Online.ClaudeGitHubRelease } elseif ($script:Online -and $script:Online.ClaudeNpmLatest) { [string]$script:Online.ClaudeNpmLatest } else { $null }

    # Source refresh is best-effort. A transient source refresh failure must not block a cached package catalog.
    $sourceUpdate = Invoke-LongCommand -FilePath $winget -Arguments @('source','update','--disable-interactivity') -Description 'Refresh WinGet source metadata for Claude Code' -ProgressStart 42 -ProgressEnd 44 -ExpectedSeconds 35 -TimeoutSeconds 120 -NonFatal
    if ($sourceUpdate.ExitCode -ne 0) {
        Write-Log -Level WARN -Message 'WinGet source refresh did not complete successfully; cached catalog will still be tested.'
    }

    $listing = Invoke-Capture -FilePath $winget -Arguments @('list','--id','Anthropic.ClaudeCode','--exact','--source','winget')
    $isInstalled = ($listing.ExitCode -eq 0 -and $listing.Text -match '(?i)Anthropic[.]ClaudeCode')
    
    $show = Invoke-Capture -FilePath $winget -Arguments @('show','--id','Anthropic.ClaudeCode','--exact','--source','winget')
    $candidate = $null
    if ($show.ExitCode -eq 0) {
        $match = [regex]::Match($show.Text,'(?im)\bVersion\s*:\s*v?(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)')
        if ($match.Success) { $candidate = Get-SemVer $match.Groups[1].Value }
        if (-not $candidate) { $candidate = Get-SemVer $show.Text }
    }

    # Never downgrade a working installation. A catalog that is behind GitHub is still a valid
    # install candidate when no CLI exists, or when it is at least as new as the installed CLI.
    if ($before -and $before.Callable -and $before.Version -and $candidate -and -not (Test-VersionAtLeast -Installed $candidate -Target $before.Version)) {
        Write-Log -Level WARN -Message ('WinGet catalog {0} is older than the installed CLI {1}; downgrade was blocked.' -f $candidate,$before.Version)
        return $false
    }
    if ($target -and $candidate -and -not (Test-VersionAtLeast -Installed $candidate -Target $target)) {
        Write-Log -Level WARN -Message ('WinGet catalog {0} is behind public release {1}. It remains an allowed fallback candidate; the installed result will be reported as behind, not failed.' -f $candidate,$target)
    } elseif ($target -and -not $candidate) {
        Write-Log -Level WARN -Message 'WinGet did not expose a catalog version. It will still be attempted and the installed CLI will be validated after each run.'
    }

    if ($isInstalled) {
        $args = @('upgrade','--id','Anthropic.ClaudeCode','--exact','--source','winget','--silent','--accept-package-agreements','--accept-source-agreements','--disable-interactivity')
        $description = 'Upgrade Claude Code through WinGet'
    } else {
        $args = @('install','--id','Anthropic.ClaudeCode','--exact','--source','winget','--silent','--accept-package-agreements','--accept-source-agreements','--disable-interactivity')
        $description = 'Install Claude Code through WinGet'
    }

    # Retry transient 403/429/5xx/network failures. WinGet itself reuses package-manager
    # download/cache state; delays avoid hammering the same CDN route immediately.
    $retryDelays = @(5,15,30)
    $lastRun = $null
    $lastState = $before
    for ($attempt=1; $attempt -le 4; $attempt++) {
        if (-not (Test-ClaudeInstallTimeBudget -NextStage ('WinGet attempt ' + $attempt) -MaximumMinutes 36)) { break }
        Write-Log -Level STEP -Message ('Claude Code WinGet attempt {0}/4.' -f $attempt)
        $lastRun = Invoke-LongCommand -FilePath $winget -Arguments $args -Description ($description + ' (attempt ' + $attempt + '/4)') -ProgressStart 45 -ProgressEnd 72 -ExpectedSeconds 300 -TimeoutSeconds 480 -NonFatal
        Refresh-ProcessPath
        $lastState = Get-ClaudeState
        if ($lastState.Callable -and -not $lastState.PathPersistent -and $lastState.ShimPath) {
            [void](Add-UserPathEntry -Directory (Split-Path -Parent $lastState.ShimPath))
            $lastState = Get-ClaudeState
        }

        $notDowngraded = (-not $before -or -not $before.Callable -or -not $before.Version -or (Test-VersionAtLeast -Installed $lastState.Version -Target $before.Version))
        $verified = ($lastState.Callable -and $lastState.PathPersistent -and $notDowngraded)
        if ($verified -and ($lastRun.ExitCode -eq 0 -or ($candidate -and $lastState.Version -eq $candidate) -or (-not $isInstalled -and $lastState.Version))) {
            $script:Outcomes.ClaudeCodeVersion = $lastState.Version
            $script:Outcomes.ClaudeCodeLatestMatch = [bool]($target -and $lastState.Version -eq $target)
            if ($target -and -not (Test-VersionAtLeast -Installed $lastState.Version -Target $target)) {
                $script:Outcomes.ClaudeCode = ('Installed through WinGet and verified; usable but behind latest release ({0} < {1})' -f $lastState.Version,$target)
                Write-Log -Level WARN -Message ('WinGet installed a working Claude Code version {0}; the current public release is {1}. This is a usable installation, not an installation failure.' -f $lastState.Version,$target)
            } else {
                $script:Outcomes.ClaudeCode = 'Installed/updated through WinGet and verified'
                Write-Log -Level OK -Message ('WinGet Claude Code installation verified: ' + $lastState.Version)
            }
            Add-Action ('Claude Code WinGet installation verified: ' + $lastState.Version)
            return $true
        }

        $output = if ($lastRun) { [string]$lastRun.Output } else { '' }
        $failureClass = 'UNKNOWN_OR_PACKAGE_ERROR'
        if ($output -match '(?i)403|forbidden|0x80190193') { $failureClass = 'HTTP_403_CDN_FORBIDDEN' }
        elseif ($output -match '(?i)429|too many requests') { $failureClass = 'HTTP_429_RATE_LIMITED' }
        elseif ($output -match '(?i)5\d\d') { $failureClass = 'HTTP_5XX_SERVER_ERROR' }
        elseif ($output -match '(?i)timeout|timed out|0x80072ee2') { $failureClass = 'NETWORK_TIMEOUT' }
        elseif ($output -match '(?i)connection|0x80072efd|download request status') { $failureClass = 'CONNECTION_OR_DOWNLOAD_FAILURE' }
        Write-Log -Level WARN -Message ('WinGet attempt {0} did not verify a usable CLI. Exit={1}; detectedVersion={2}; pathPersistent={3}; classification={4}.' -f $attempt,$lastRun.ExitCode,$lastState.Version,$lastState.PathPersistent,$failureClass)

        if ($attempt -lt 4) {
            $delay = $retryDelays[$attempt-1]
            Write-Log -Level INFO -Message ('Waiting {0} seconds before WinGet retry {1}/4.' -f $delay,($attempt+1))
            Start-Sleep -Seconds $delay
        }
    }

    if ($lastState -and $lastState.Callable) {
        $script:Outcomes.ClaudeCodeVersion = $lastState.Version
        $script:Outcomes.ClaudeCode = ('Existing callable Claude Code retained at {0}; WinGet update was not verified' -f $lastState.Version)
        Write-Log -Level WARN -Message 'WinGet retries ended without a verified update. The existing callable Claude Code installation was preserved.'
    } else {
        Write-Log -Level WARN -Message 'WinGet attempts ended without a verified CLI. The manager will proceed to checksum-verified direct binary and official installer fallbacks.'
    }
    return $false
}

function Try-InstallClaudeNpm {
    param([switch]$AllowBehindRelease)
    if (-not $script:NpmPath) { $script:NpmPath = Resolve-CommandPath 'npm' }
    if (-not $script:NpmPath) {
        Write-Log -Level WARN -Message 'Claude Code npm fallback is unavailable because npm was not found.'
        return $false
    }
    $npmTarget = if ($script:Online -and $script:Online.ClaudeNpmLatest) { [string]$script:Online.ClaudeNpmLatest } else { $null }
    $releaseTarget = if ($script:Online -and $script:Online.ClaudeGitHubRelease) { [string]$script:Online.ClaudeGitHubRelease } else { $null }
    if (-not $npmTarget) {
        Write-Log -Level WARN -Message 'Claude Code npm latest version could not be verified; npm fallback was skipped.'
        return $false
    }
    $npmBehindRelease = [bool]($releaseTarget -and -not (Test-VersionAtLeast -Installed $npmTarget -Target $releaseTarget))
    if ($npmBehindRelease -and -not $AllowBehindRelease) {
        Write-Log -Level WARN -Message ('Official Claude Code npm package {0} is older than GitHub release {1}; strict npm update was skipped.' -f $npmTarget,$releaseTarget)
        return $false
    }
    if ($npmBehindRelease -and $AllowBehindRelease) {
        Write-Log -Level WARN -Message ('Trying npm as a last-resort usable fallback. It is behind the public GitHub release ({0} vs {1}) and will NOT be reported as latest.' -f $npmTarget,$releaseTarget)
    }

    $state = Get-ClaudeState
    if ($state.Callable -and $state.Kind -ne 'npm') {
        Write-Log -Level WARN -Message 'A callable non-npm Claude installation exists. The npm fallback will not overlay a different installation channel.'
        return $false
    }
    if ($state.Callable -and $state.Kind -eq 'npm' -and -not $state.NpmPackageRoot) {
        Write-Log -Level WARN -Message 'An npm-managed Claude CLI is callable but its package root cannot be located; npm update was blocked to avoid overwriting unknown files.'
        return $false
    }
    if ($state.NativePath -and (Test-Path -LiteralPath $state.NativePath -PathType Leaf) -and $state.NativeCallable -and $state.Kind -ne 'npm') {
        Write-Log -Level WARN -Message 'A callable Native Claude executable exists. npm fallback was skipped to avoid competing executable channels.'
        return $false
    }

    $backup = $null
    if ($state.NpmPackageRoot) {
        $backup = Backup-NpmPackage -PackageRoot $state.NpmPackageRoot -Prefix $state.NpmPrefix -Label 'claude-code'
        if (-not $backup -or -not $backup.Success) {
            Write-Log -Level ERROR -Message 'Claude Code npm package backup failed; existing files were preserved and npm fallback was blocked.'
            return $false
        }
    }

    $locations = Get-InstallLocations
    $requiredGB = [int]$script:MinimumFreeGB
    if ($script:Online.ClaudeNpmUnpackedSizeBytes) {
        $unpackedGB = [double]$script:Online.ClaudeNpmUnpackedSizeBytes / 1GB
        $requiredGB = [int][math]::Max($requiredGB,[math]::Ceiling(($unpackedGB * 2.0) + 1.0))
    }
    if (-not (Test-DiskPreflight -Paths $locations -RequiredGB $requiredGB)) {
        $script:Outcomes.ClaudeCode = 'Blocked: insufficient disk space for official npm fallback'
        return $false
    }

    Write-Log -Level STEP -Message ('Trying official Anthropic npm package fallback for Claude Code ' + $npmTarget)
    $args = @('install','-g','--no-fund','--no-audit','--progress=true',('@anthropic-ai/claude-code@' + $npmTarget))
    $run = Invoke-LongCommand -FilePath $script:NpmPath -Arguments $args -Description ('Install official Claude Code npm package ' + $npmTarget) -ProgressStart 96 -ProgressEnd 99 -ExpectedSeconds 300 -TimeoutSeconds 360 -NonFatal
    if ($run.ExitCode -ne 0) {
        if ($backup -and $backup.Success) { [void](Restore-NpmPackageBackup -Backup $backup) }
        Write-Log -Level WARN -Message ('Claude Code npm fallback failed with exit code ' + $run.ExitCode)
        return $false
    }

    Refresh-ProcessPath
    $after = Get-ClaudeState
    if ($after.Callable -and -not $after.PathPersistent -and $after.NpmPrefix) {
        [void](Add-UserPathEntry -Directory $after.NpmPrefix)
        $after = Get-ClaudeState
    }
    $verifiedAgainstNpm = ($after.Callable -and $after.Version -eq $npmTarget)
    $verifiedAgainstRelease = (-not $releaseTarget -or (Test-VersionAtLeast -Installed $after.Version -Target $releaseTarget))
    if ($verifiedAgainstNpm -and $after.PathPersistent) {
        $script:Outcomes.ClaudeCodeVersion = $after.Version
        $script:Outcomes.ClaudeCodeLatestMatch = [bool]($releaseTarget -and $after.Version -eq $releaseTarget)
        if ($verifiedAgainstRelease) {
            $script:Outcomes.ClaudeCode = 'Installed through official Anthropic npm package and verified'
            Add-Action ('Claude Code installed from official npm registry: ' + $after.Version)
        } else {
            $script:Outcomes.ClaudeCode = ('Installed through official npm fallback; usable but behind GitHub release {0}' -f $releaseTarget)
            Write-Log -Level WARN -Message ('Claude Code is callable at {0}, but the npm channel only supplied {1}; latest GitHub release is {2}.' -f $after.Version,$npmTarget,$releaseTarget)
            Add-Action ('Installed usable Claude Code npm fallback: ' + $after.Version)
        }
        return $true
    }

    Write-Log -Level ERROR -Message ('Claude Code npm post-install verification failed. CLI={0}; npm target={1}; release target={2}; persistentPATH={3}' -f $after.Version,$npmTarget,$releaseTarget,$after.PathPersistent)
    if ($backup -and $backup.Success) { [void](Restore-NpmPackageBackup -Backup $backup) }
    return $false
}

function Try-UpdateClaudeWinGet {
    param($State)
    $winget = Resolve-CommandPath 'winget.exe'
    if (-not $winget -or -not $State -or -not $State.Callable -or -not $State.ShimPath) { return $false }

    $listing = Invoke-Capture -FilePath $winget -Arguments @('list','--id','Anthropic.ClaudeCode','--exact','--source','winget')
    if ($listing.ExitCode -ne 0 -or $listing.Text -notmatch '(?i)Anthropic\.ClaudeCode') {
        Write-Log -Message 'The existing Claude command is not confirmed as an Anthropic.ClaudeCode WinGet installation; it was preserved.'
        return $false
    }
    $listedVersion = Get-SemVer $listing.Text
    if (-not $listedVersion -or $listedVersion -ne $State.Version) {
        Write-Log -Level WARN -Message ('WinGet installed version could not be tied to the command version (WinGet={0}; CLI={1}); update was skipped.' -f $listedVersion,$State.Version)
        return $false
    }

    $target = if ($script:Online.ClaudeGitHubRelease) { [string]$script:Online.ClaudeGitHubRelease } else { [string]$script:Online.ClaudeNpmLatest }
    if (-not $target) {
        Write-Log -Level WARN -Message 'Latest Claude Code version could not be verified online; existing WinGet installation was preserved.'
        return $false
    }
    $show = Invoke-Capture -FilePath $winget -Arguments @('show','--id','Anthropic.ClaudeCode','--exact','--source','winget')
    $candidate = $null
    if ($show.ExitCode -eq 0) {
        $match = [regex]::Match($show.Text,'(?im)\bVersion\s*:\s*v?(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)')
        if ($match.Success) { $candidate = Get-SemVer $match.Groups[1].Value }
        if (-not $candidate) { $candidate = Get-SemVer $show.Text }
    }
    if ($target -and -not $candidate) {
        Write-Log -Level WARN -Message 'Existing WinGet Claude installation was identified, but its catalog version could not be verified. No update was attempted.'
        return $false
    }
    if ($target -and $candidate -and -not (Test-VersionAtLeast -Installed $candidate -Target $target)) {
        Write-Log -Level WARN -Message ('WinGet catalog {0} is older than target {1}; existing Claude installation was preserved.' -f $candidate,$target)
        return $false
    }

    if ([IO.Path]::GetExtension($State.ShimPath).ToLowerInvariant() -ne '.exe') {
        Write-Log -Level WARN -Message 'The existing WinGet Claude command is not a standalone executable; a verified rollback copy could not be created, so update was skipped.'
        return $false
    }
    $backup = Backup-ClaudeNativeExecutable -PathValue $State.ShimPath
    if (-not $backup -or -not $backup.Success) {
        Write-Log -Level ERROR -Message 'WinGet Claude update was blocked because the existing executable backup failed.'
        return $false
    }

    $run = Invoke-LongCommand -FilePath $winget -Arguments @('upgrade','--id','Anthropic.ClaudeCode','--exact','--source','winget','--silent','--accept-package-agreements','--accept-source-agreements','--disable-interactivity') -Description 'Upgrade existing Claude Code WinGet installation' -ProgressStart 76 -ProgressEnd 77 -ExpectedSeconds 240 -TimeoutSeconds 360 -NonFatal
    Refresh-ProcessPath
    $after = Get-ClaudeState
    if ($after.Callable -and $after.Version -and $target -and (Test-VersionAtLeast -Installed $after.Version -Target $target) -and $after.PathPersistent -and $run.ExitCode -eq 0) {
        $script:Outcomes.ClaudeCode = 'Existing WinGet installation updated and verified'
        $script:Outcomes.ClaudeCodeVersion = $after.Version
        $script:Outcomes.ClaudeCodeLatestMatch = [bool]($after.Version -eq $target)
        Add-Action ('Updated existing Claude Code WinGet installation: ' + $after.Version)
        return $true
    }

    [void](Restore-ClaudeNativeExecutable -Backup $backup)
    $script:Outcomes.ClaudeCode = 'Existing WinGet installation retained; update not verified'
    $script:Outcomes.ClaudeCodeVersion = (Get-ClaudeState).Version
    Write-Log -Level WARN -Message 'WinGet did not produce a verified current Claude version. The previous executable was restored.'
    return $false
}

function Test-ClaudeInstallTimeBudget {
    param([Parameter(Mandatory=$true)][string]$NextStage,[int]$MaximumMinutes = 36)
    if (-not $script:ClaudeInstallWatch) { return $true }
    $elapsed = [double]$script:ClaudeInstallWatch.Elapsed.TotalMinutes
    $remaining = $MaximumMinutes - $elapsed
    if ($remaining -le 0) {
        Write-Log -Level WARN -Message ('Claude install time budget reached after {0:N1} minutes. Remaining fallback stage skipped: {1}. Existing callable installation/data are preserved.' -f $elapsed,$NextStage)
        return $false
    }
    Write-Log -Message ('Claude install budget: {0:N1} minutes elapsed, approximately {1:N1} minutes remain before the {2}-minute cap; next={3}.' -f $elapsed,$remaining,$MaximumMinutes,$NextStage)
    return $true
}

function Install-OrUpdateClaudeCode {
    $script:ClaudeInstallWatch = [Diagnostics.Stopwatch]::StartNew()
    $state = Get-ClaudeState
    $target = $null
    if ($script:Online -and $script:Online.ClaudeGitHubRelease) { $target = [string]$script:Online.ClaudeGitHubRelease }
    elseif ($script:Online -and $script:Online.ClaudeNpmLatest) { $target = [string]$script:Online.ClaudeNpmLatest }
    $script:Outcomes.ClaudeCodeTarget = $target

    if ($state.Callable -and -not $state.PathPersistent -and $state.ShimPath) {
        $claudeDir = Split-Path -Parent $state.ShimPath
        if (Add-UserPathEntry -Directory $claudeDir) { $state = Get-ClaudeState }
        if (-not $state.PathPersistent) {
            $script:Outcomes.ClaudeCode = 'Existing installation retained; persistent PATH repair failed'
            $script:Outcomes.ClaudeCodeVersion = $state.Version
            $script:Outcomes.ClaudeCodeSkipped = $true
            Write-Log -Level WARN -Message 'Claude Code is callable by full path but could not be added to persistent PATH. Existing files were retained; no competing installation was created.'
            return $false
        }
    }

    if (-not $script:ForceClaudeInstall -and $state.Callable -and $target -and (Test-VersionAtLeast -Installed $state.Version -Target $target) -and $state.PathPersistent) {
        $script:Outcomes.ClaudeCode = if ($state.Version -eq $target) { 'Already current; kept existing installation' } else { 'Installed version is ahead of the latest public release; kept existing installation' }
        $script:Outcomes.ClaudeCodeVersion = $state.Version
        $script:Outcomes.ClaudeCodeSkipped = $true
        $script:Outcomes.ClaudeCodeLatestMatch = [bool]($state.Version -eq $target)
        Add-Action ('Claude Code ' + $state.Version + ' is current; download and reinstall skipped.')
        Set-TaskProgress -Activity 'One-click setup' -Status 'Claude Code is already current; download skipped.' -Percent 94
        return $true
    }

    # Keep the existing installation channel. Switching Native / WinGet / npm channels
    # automatically can create duplicate claude.exe commands and PATH priority conflicts.
    if ($state.Callable -and $state.Kind -eq 'Native') {
        Write-Log -Level STEP -Message ('Existing Native Claude Code detected: ' + $state.Version + '. Updating this same installation channel first.')
        $backup = Backup-ClaudeNativeExecutable -PathValue $state.ShimPath
        if ($backup -and $backup.Success) {
            $update = Invoke-LongCommand -FilePath $state.ShimPath -Arguments @('update') -Description 'Update existing Native Claude Code' -ProgressStart 35 -ProgressEnd 55 -ExpectedSeconds 180 -TimeoutSeconds 540 -NonFatal
            Refresh-ProcessPath
            $after = Get-ClaudeState
            $nativeUpdateVerified = if ($target) { Test-VersionAtLeast -Installed $after.Version -Target $target } else { ($update.ExitCode -eq 0) }
            if ($after.Callable -and $after.PathPersistent -and (Test-VersionAtLeast -Installed $after.Version -Target $state.Version) -and $nativeUpdateVerified) {
                $script:Outcomes.ClaudeCode = if ($target -and -not (Test-VersionAtLeast -Installed $after.Version -Target $target)) { 'Native installation remains usable; update did not reach latest release' } else { 'Existing Native installation updated and verified' }
                $script:Outcomes.ClaudeCodeVersion = $after.Version
                $script:Outcomes.ClaudeCodeLatestMatch = [bool]($target -and $after.Version -eq $target)
                Add-Action ('Existing Native Claude Code verified after update: ' + $after.Version)
                return $true
            }
            [void](Restore-ClaudeNativeExecutable -Backup $backup)
            Write-Log -Level WARN -Message 'Native self-update failed verification. The previous binary was restored; a checksum-verified replacement will be attempted in the same Native location.'
        } else {
            Write-Log -Level WARN -Message 'Native self-update was skipped because a verified rollback copy could not be created.'
        }
        if (Try-InstallClaudeDirectBinary -DestinationMode 'Native') { return $true }
        if (Try-DownloadClaudeNativeInstaller) { return $true }
        $script:Outcomes.ClaudeCodeVersion = (Get-ClaudeState).Version
        $script:Outcomes.ClaudeCode = 'Existing Native Claude installation preserved; same-channel update failed'
        Write-Log -Level WARN -Message 'Native update fallbacks failed. No WinGet/npm duplicate installation was created; the existing Native Claude executable remains in place.'
        return $false
    }

    if ($state.Callable -and $state.Kind -eq 'npm') {
        Write-Log -Level STEP -Message ('Existing npm Claude Code detected: ' + $state.Version + '. Updating only the current npm channel to avoid duplicate installations.')
        if (Try-InstallClaudeNpm -AllowBehindRelease) { return $true }
        $script:Outcomes.ClaudeCodeVersion = (Get-ClaudeState).Version
        $script:Outcomes.ClaudeCode = 'Existing npm Claude installation preserved; npm update failed'
        Write-Log -Level WARN -Message 'The current npm installation was preserved. No parallel Native or WinGet installation was created.'
        return $false
    }

    if ($state.Callable -and $state.Kind -eq 'PATH/Other') {
        $winget = Resolve-CommandPath 'winget.exe'
        $wingetListing = if ($winget) { Invoke-Capture -FilePath $winget -Arguments @('list','--id','Anthropic.ClaudeCode','--exact','--source','winget') } else { $null }
        $isManagedByWinget = ($wingetListing -and $wingetListing.ExitCode -eq 0 -and $wingetListing.Text -match '(?i)Anthropic[.]ClaudeCode')
        if ($isManagedByWinget) {
            Write-Log -Level STEP -Message ('Existing WinGet-managed Claude Code detected: ' + $state.Version + '. WinGet retries will update this installation channel.')
            if (Try-InstallClaudeWinGet -State $state) { return $true }
            $script:Outcomes.ClaudeCodeVersion = (Get-ClaudeState).Version
            $script:Outcomes.ClaudeCode = 'Existing WinGet Claude installation preserved; update/download could not be verified'
            Write-Log -Level WARN -Message 'WinGet retries failed. The existing WinGet Claude installation was preserved; no competing Native install was added.'
            return $false
        }
        $script:Outcomes.ClaudeCodeVersion = $state.Version
        if ($script:ForceClaudeInstall) {
            $script:Outcomes.ClaudeCode = 'Reinstall blocked: existing third-party/PATH channel is unidentified; current CLI preserved'
            Write-Log -Level WARN -Message ('Explicit Claude reinstall was blocked because the current installation channel could not be identified ({0}). Removing or shadowing an unknown package manager installation could break PATH; use its own uninstall/update command first.' -f $state.ShimPath)
            return $false
        }
        $script:Outcomes.ClaudeCode = 'Existing third-party/PATH installation retained; channel not changed automatically'
        Write-Log -Level WARN -Message ('Claude Code is installed from an unidentified PATH channel at {0}. Automatic channel switching was blocked to avoid duplicate commands.' -f $state.ShimPath)
        return $true
    }

    if ($state.Callable -and -not $target) {
        $script:Outcomes.ClaudeCode = 'Existing installation retained; online release metadata unavailable'
        $script:Outcomes.ClaudeCodeVersion = $state.Version
        $script:Outcomes.ClaudeCodeSkipped = $true
        Write-Log -Level WARN -Message 'Claude Code is installed but latest release metadata could not be verified. No update was attempted.'
        return $true
    }

    # Fresh installation strategy: WinGet first (with CDN/network retries), then verified
    # official binary, validated Native bootstrap, CMD bootstrap, and npm compatibility last.
    if (Try-InstallClaudeWinGet -State $state) { return $true }
    if (Test-ClaudeInstallTimeBudget -NextStage 'checksum-verified direct official binary' -MaximumMinutes 36) {
        if (Try-InstallClaudeDirectBinary) { return $true }
    }
    if (Test-ClaudeInstallTimeBudget -NextStage 'validated official PowerShell bootstrap' -MaximumMinutes 36) {
        if (Try-DownloadClaudeNativeInstaller) { return $true }
    }
    if (Test-ClaudeInstallTimeBudget -NextStage 'official CMD bootstrap' -MaximumMinutes 36) {
        if (Try-InstallClaudeCmdBootstrap) { return $true }
    }
    if (Test-ClaudeInstallTimeBudget -NextStage 'npm compatibility fallback' -MaximumMinutes 36) {
        if (Try-InstallClaudeNpm -AllowBehindRelease) { return $true }
    }

    $finalState = Get-ClaudeState
    $script:Outcomes.ClaudeCodeVersion = $finalState.Version
    if ($finalState.Callable) {
        $script:Outcomes.ClaudeCode = ('Existing/fallback Claude installation preserved at {0}; latest target {1} could not be verified' -f $finalState.Version,$target)
        Write-Log -Level WARN -Message 'All update/install channels failed or could not be verified. Any callable existing Claude installation was preserved.'
    } else {
        $script:Outcomes.ClaudeCode = 'Not installed: WinGet retries, verified release binary, Native, CMD and npm fallbacks failed'
        Write-Log -Level ERROR -Message 'Claude Code installation failed through all available official methods. No unverified binary/script was executed and no existing user data was removed.'
    }
    return $false
}

function Backup-ClaudeNativeExecutable {
    param([Parameter(Mandatory=$true)][string]$PathValue)
    if (-not (Test-Path -LiteralPath $PathValue -PathType Leaf)) { return $null }
    $folder = Join-Path (Join-Path $script:RootDir 'Backups\ClaudeNative') $script:RunId
    $backupPath = Join-Path $folder 'claude.exe'
    try {
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        $beforeHash = (Get-FileHash -LiteralPath $PathValue -Algorithm SHA256).Hash
        Copy-Item -LiteralPath $PathValue -Destination $backupPath -Force -ErrorAction Stop
        $backupHash = (Get-FileHash -LiteralPath $backupPath -Algorithm SHA256).Hash
        if ($beforeHash -ne $backupHash) { throw 'Claude executable backup SHA256 verification failed.' }
        Add-Action ('Created verified rollback copy of native Claude Code executable: ' + $backupPath)
        return [pscustomobject]@{ OriginalPath=$PathValue; BackupPath=$backupPath; SHA256=$beforeHash; Success=$true }
    } catch {
        Write-Log -Level ERROR -Message ('Could not create a verified Claude Code rollback backup: ' + $_.Exception.Message)
        return [pscustomobject]@{ OriginalPath=$PathValue; BackupPath=$null; SHA256=$null; Success=$false }
    }
}

function Restore-ClaudeNativeExecutable {
    param($Backup)
    if (-not $Backup -or -not $Backup.Success -or -not (Test-Path -LiteralPath $Backup.BackupPath -PathType Leaf)) { return $false }
    try {
        Copy-Item -LiteralPath $Backup.BackupPath -Destination $Backup.OriginalPath -Force -ErrorAction Stop
        $restoredHash = (Get-FileHash -LiteralPath $Backup.OriginalPath -Algorithm SHA256).Hash
        if ($restoredHash -ne $Backup.SHA256) { throw 'Restored Claude executable SHA256 does not match the pre-update backup.' }
        Write-Log -Level OK -Message 'Previous Claude Code executable was restored and SHA256-verified.'
        return $true
    } catch {
        Write-Log -Level ERROR -Message ('Claude Code rollback failed: ' + $_.Exception.Message)
        return $false
    }
}

function Get-InstalledSummary {
    $omni = Get-OmniRouteState
    $claude = Get-ClaudeState
    return [pscustomobject]@{
        OmniRouteVersion=$omni.CliVersion
        OmniRoutePackageVersion=$omni.PackageVersion
        OmniRoutePath=$omni.ShimPath
        OmniRoutePersistentPath=[bool]($omni.PathUser -or $omni.PathMachine)
        OmniRouteCallable=$omni.Callable
        OmniRouteMetadataFound=$omni.MetadataFound
        OmniRouteVersionConsistent=$omni.VersionConsistent
        OmniRouteGitHead=$omni.GitHead
        ClaudeCodeVersion=$claude.Version
        ClaudeCodePath=$claude.ShimPath
        ClaudeCodeInstallKind=$claude.Kind
        ClaudeCodeCallable=$claude.Callable
        ClaudeCodePersistentPath=$claude.PathPersistent
        ComponentMonitor=@(Get-ComponentMonitorSnapshot | ForEach-Object { [pscustomobject]@{ Name=$_.Name; Version=$_.Version; Status=$_.Status; Detail=$_.Detail } })
    }
}

function Save-Report {
    param([string]$Mode,$Online,$Installed)
    $report = [ordered]@{
        Manager='OmniRoute + Claude Code One-Click Manager'
        ManagerVersion=$script:AppVersion
        Timestamp=(Get-Date).ToString('o')
        Mode=$Mode
        User=$env:USERNAME
        Computer=$env:COMPUTERNAME
        Windows=[Environment]::OSVersion.VersionString
        PowerShell=[string]$PSVersionTable.PSVersion
        Node=(Test-NodeCompatibility)
        Online=$Online
        Installed=$Installed
        Outcomes=$script:Outcomes
        Actions=@($script:Actions.ToArray())
        Warnings=@($script:Warnings.ToArray())
        Errors=@($script:Errors.ToArray())
        LogFile=$script:LogFile
    }
    $report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $script:ReportFile -Encoding UTF8
    Write-Log -Level OK -Message ('Report saved: ' + $script:ReportFile)
}

function Write-FinalSummary {
    param($Installed,$Online)
    Write-Progress -Id 1 -Activity 'One-click setup' -Completed
    Write-Host ''
    Write-Host '======================= FINAL SUMMARY =======================' -ForegroundColor Cyan
    Write-Host ('OmniRoute:       {0}' -f $script:Outcomes.OmniRoute)
    Write-Host ('OmniRoute ver:   {0}' -f $Installed.OmniRouteVersion)
    Write-Host ('OmniRoute callable: {0}' -f $Installed.OmniRouteCallable)
    Write-Host ('OmniRoute PATH persistent: {0}' -f $Installed.OmniRoutePersistentPath)
    Write-Host ('OmniRoute target:{0}' -f $script:Outcomes.OmniRouteTarget)
    Write-Host ('Claude Code:     {0}' -f $script:Outcomes.ClaudeCode)
    Write-Host ('Claude npm latest: {0}' -f $Online.ClaudeNpmLatest)
    Write-Host ('Claude npm exact match: {0}' -f [bool]($Installed.ClaudeCodeVersion -and $Online.ClaudeNpmLatest -and $Installed.ClaudeCodeVersion -eq $Online.ClaudeNpmLatest))
    Write-Host ('Claude ver:      {0}' -f $Installed.ClaudeCodeVersion)
    Write-Host ('Claude callable: {0}' -f $Installed.ClaudeCodeCallable)
    Write-Host ('Claude PATH persistent: {0}' -f $Installed.ClaudeCodePersistentPath)
    Write-Host ('Claude target:   {0}' -f $script:Outcomes.ClaudeCodeTarget)
    Write-Host ('OmniRoute npm match: {0}' -f [bool]($Installed.OmniRouteVersion -and $Online.OmniRouteNpm -and $Installed.OmniRouteVersion -eq $Online.OmniRouteNpm))
    Write-Host ('OmniRoute GitHub Release match: {0}' -f [bool]($Installed.OmniRouteVersion -and $Online.OmniRouteGitHubRelease -and $Installed.OmniRouteVersion -eq $Online.OmniRouteGitHubRelease))
    Write-Host ('OmniRoute GitHub default branch: {0} ({1})' -f $Online.OmniRouteGitHubBranch,$Online.OmniRouteGitHubBranchName)
    Write-Host ('OmniRoute latest branch commit: {0}' -f $Online.OmniRouteGitHubCommit)
    Write-Host ('OmniRoute installed package gitHead: {0}' -f $Installed.OmniRouteGitHead)
    Write-Host ('OmniRoute gitHead matches branch commit: {0}' -f [bool]($Installed.OmniRouteGitHead -and $Online.OmniRouteGitHubCommit -and $Installed.OmniRouteGitHead -eq $Online.OmniRouteGitHubCommit))
    Write-Host ('Claude GitHub Release exact match: {0}' -f [bool]($Installed.ClaudeCodeVersion -and $Online.ClaudeGitHubRelease -and $Installed.ClaudeCodeVersion -eq $Online.ClaudeGitHubRelease))
    Write-Host ('Claude version at/above public release: {0}' -f [bool]($Installed.ClaudeCodeVersion -and $Online.ClaudeGitHubRelease -and (Test-VersionAtLeast -Installed $Installed.ClaudeCodeVersion -Target $Online.ClaudeGitHubRelease)))
    Write-Host ('OmniRoute reinstall skipped: {0}' -f $script:Outcomes.OmniRouteSkipped)
    Write-Host ('Claude reinstall skipped:    {0}' -f $script:Outcomes.ClaudeCodeSkipped)
    Write-Host ('PATH updated:                 {0}' -f $script:Outcomes.UserPathUpdated)
    Write-Host ('Report: {0}' -f $script:ReportFile) -ForegroundColor Cyan
    Write-Host ('Log:    {0}' -f $script:LogFile) -ForegroundColor Cyan
    Write-Host '=============================================================' -ForegroundColor DarkCyan
}

function Invoke-OneClickSafeSetup {
    $script:ProgressLast = 0
    Write-Log -Level STEP -Message 'Starting one-click SAFE setup. Existing user data is never deleted in this mode.'
    Write-Host 'SAFE MODE: no user configuration, API keys, history, projects, or existing packages will be uninstalled.' -ForegroundColor Green
    Write-Host 'Only missing/outdated tools may be installed or updated. User PATH may be repaired automatically.' -ForegroundColor Gray
    Set-TaskProgress -Activity 'One-click setup' -Status 'Starting preflight checks...' -Percent 3

    $node = Test-NodeCompatibility
    Write-Log -Message ('Node.js: {0}; compatible: {1}' -f $node.Version,$node.Compatible)
    if (-not $node.Compatible) {
        Write-Log -Level ERROR -Message ('Node.js prerequisite failed: ' + $node.Reason + ' No Node.js installation or removal will be attempted.')
        $script:Outcomes.OmniRoute = 'Blocked: Node.js prerequisite'
    }
    $script:NpmPath = Resolve-CommandPath 'npm'
    if (-not $script:NpmPath) { Write-Log -Level ERROR -Message 'npm was not found. OmniRoute and npm-based Claude installation cannot proceed.' }
    $proxyConfigured = [bool]($env:HTTPS_PROXY -or $env:HTTP_PROXY -or $env:ALL_PROXY)
    Write-Log -Message ('Proxy environment configured: ' + $proxyConfigured + ' (proxy values are never written to logs).')
    Set-TaskProgress -Activity 'One-click setup' -Status 'Checking official release sources...' -Percent 12
    $script:Online = Get-OnlineVersions
    Set-TaskProgress -Activity 'One-click setup' -Status 'Inspecting current OmniRoute installation...' -Percent 20

    $omni = Get-OmniRouteState
    $omniTarget = $script:Online.OmniRouteNpm
    if ($WhatIf) {
        Write-Log -Level WARN -Message 'WhatIf mode: installation and PATH changes are disabled. Running read-only inventory only.'
        $installedPreview = Get-InstalledSummary
        Save-Report -Mode 'One-click preview (read-only)' -Online $script:Online -Installed $installedPreview
        Write-FinalSummary -Installed $installedPreview -Online $script:Online
        return
    }
    $omniCurrent = ($omni.Callable -and $omniTarget -and $omni.CliVersion -eq $omniTarget)
    $metadataConflict = ($omni.MetadataFound -and $omni.CliVersion -and $omni.PackageVersion -and $omni.PackageVersion -ne $omni.CliVersion)
    if ($omniCurrent -and ($omni.PathUser -or $omni.PathMachine) -and -not $metadataConflict) {
        $script:Outcomes.OmniRoute = 'Already current and callable; kept existing installation'
        $script:Outcomes.OmniRouteVersion = $omni.CliVersion
        $script:Outcomes.OmniRouteTarget = $omniTarget
        $script:Outcomes.OmniRouteSkipped = $true
        $script:Outcomes.OmniRouteLatestMatch = $true
        $script:OmniRouteInstallSource = 'Existing current installation retained'
        Add-Action ('OmniRoute ' + $omni.CliVersion + ' is already current and on persistent PATH; npm download/install skipped.')
        Set-TaskProgress -Activity 'One-click setup' -Status 'OmniRoute already current; package download skipped.' -Percent 54
    } elseif ($omni.Callable -and $omniTarget -and $omni.CliVersion -eq $omniTarget -and -not ($omni.PathUser -or $omni.PathMachine)) {
        if ($omni.Prefix -and (Add-UserPathEntry -Directory $omni.Prefix)) {
            $recheck = Get-OmniRouteState
            if ($recheck.Callable -and $recheck.CliVersion -eq $omniTarget -and ($recheck.PathUser -or $recheck.PathMachine)) {
                $script:Outcomes.OmniRoute = 'Current installation retained; User PATH repaired'
                $script:Outcomes.OmniRouteVersion = $recheck.CliVersion
                $script:Outcomes.OmniRouteSkipped = $true
                $script:Outcomes.OmniRouteLatestMatch = $true
                Add-Action 'PATH-only issue repaired without reinstalling OmniRoute.'
                Set-TaskProgress -Activity 'One-click setup' -Status 'OmniRoute PATH repaired; package download skipped.' -Percent 54
            } else {
                $script:Outcomes.OmniRoute = 'Current package retained; PATH repair could not be verified'
                $script:Outcomes.OmniRouteVersion = $omni.CliVersion
                $script:Outcomes.OmniRouteSkipped = $true
                Write-Log -Level ERROR -Message 'OmniRoute is already current. PATH repair failed; existing package was preserved and no reinstall was attempted.'
                Set-TaskProgress -Activity 'One-click setup' -Status 'Current OmniRoute retained; PATH issue flagged.' -Percent 54
            }
        } else {
            $script:Outcomes.OmniRoute = 'Current package retained; PATH repair unavailable'
            $script:Outcomes.OmniRouteVersion = $omni.CliVersion
            $script:Outcomes.OmniRouteSkipped = $true
            Write-Log -Level ERROR -Message 'OmniRoute is current but PATH could not be repaired. Existing package was preserved.'
            Set-TaskProgress -Activity 'One-click setup' -Status 'Current OmniRoute retained; PATH issue flagged.' -Percent 54
        }
    } elseif ($omniCurrent -and $metadataConflict) {
        # Keep a callable current CLI rather than risking a reinstall; report the metadata discrepancy.
        $script:Outcomes.OmniRoute = 'Current CLI retained; package metadata conflict needs review'
        $script:Outcomes.OmniRouteVersion = $omni.CliVersion
        $script:Outcomes.OmniRouteSkipped = $true
        Write-Log -Level WARN -Message 'CLI version is current but package.json disagrees. Existing installation was retained; no automatic overwrite was attempted.'
        Set-TaskProgress -Activity 'One-click setup' -Status 'Current CLI retained; package metadata conflict flagged.' -Percent 54
    } elseif (-not $node.Compatible) {
        $script:Outcomes.OmniRoute = 'Blocked: Node.js prerequisite'
        Set-TaskProgress -Activity 'One-click setup' -Status 'OmniRoute blocked by Node.js prerequisite.' -Percent 54
    } else {
        [void](Install-OrUpdateOmniRoute -State $omni)
        if ($script:Outcomes.OmniRoute -like 'Installed*') { $script:Outcomes.OmniRouteVersion = (Get-OmniRouteState).CliVersion }
    }

    Set-TaskProgress -Activity 'One-click setup' -Status 'Inspecting Claude Code installation...' -Percent 58
    $claudeOk = Install-OrUpdateClaudeCode
    if (-not $claudeOk -and $script:Outcomes.ClaudeCode -eq 'Not checked') { $script:Outcomes.ClaudeCode = 'Not installed/verified' }

    Set-TaskProgress -Activity 'One-click setup' -Status 'Refreshing PATH and verifying installed commands...' -Percent 92
    Refresh-ProcessPath
    $installed = Get-InstalledSummary
    if ($installed.OmniRouteVersion) { $script:Outcomes.OmniRouteVersion = $installed.OmniRouteVersion }
    if ($installed.ClaudeCodeVersion) { $script:Outcomes.ClaudeCodeVersion = $installed.ClaudeCodeVersion }
    if ($installed.OmniRouteVersion -and $script:Online.OmniRouteNpm -and $installed.OmniRouteVersion -ne $script:Online.OmniRouteNpm) {
        Write-Log -Level WARN -Message 'OmniRoute installed version does not match current npm latest.'
    }
    Save-Report -Mode 'One-click safe setup' -Online $script:Online -Installed $installed
    Set-TaskProgress -Activity 'One-click setup' -Status 'Saving report and completing...' -Percent 100
    Write-FinalSummary -Installed $installed -Online $script:Online
    if (-not $installed.OmniRouteCallable -or -not $installed.OmniRoutePersistentPath) { $script:ExitCode = 1 }
    if (-not $installed.ClaudeCodeCallable -or -not $installed.ClaudeCodePersistentPath) { $script:ExitCode = 1 }
    if ($script:Online.OmniRouteNpm -and $installed.OmniRouteVersion -and $installed.OmniRouteVersion -ne $script:Online.OmniRouteNpm) { $script:ExitCode = 1 }
    if ($script:Online.ClaudeGitHubRelease -and $installed.ClaudeCodeVersion -and -not (Test-VersionAtLeast -Installed $installed.ClaudeCodeVersion -Target $script:Online.ClaudeGitHubRelease)) { Write-Log -Level WARN -Message ('Claude Code is callable at {0}, but public release {1} is newer. This is a version freshness warning, not an installation failure.' -f $installed.ClaudeCodeVersion,$script:Online.ClaudeGitHubRelease) }
    if ($script:Errors.Count -gt 0) { $script:ExitCode = 1 }
}

function Invoke-Diagnostics {
    Write-Log -Level STEP -Message 'Running read-only diagnostics. No package updates, data migrations, or cleanup are performed.'
    Refresh-ProcessPath
    $node = Test-NodeCompatibility
    $script:NpmPath = Resolve-CommandPath 'npm'
    $script:Online = Get-OnlineVersions
    $installed = Get-InstalledSummary
    Write-Host ''
    Write-Host 'READ-ONLY DIAGNOSTICS' -ForegroundColor Cyan
    Write-Host ('Node.js: {0} ({1})' -f $node.Version,$node.Compatible)
    $npmVersionText = 'Not found'
    if ($script:NpmPath) { $npmVersionText = (Invoke-Capture -FilePath $script:NpmPath -Arguments @('--version')).Text }
    Write-Host ('npm: {0}' -f $npmVersionText)
    $installed | Format-List | Out-Host
    Save-Report -Mode 'Read-only diagnostics' -Online $script:Online -Installed $installed
}

function New-CleanResetDataBackup {
    param([object[]]$Targets)
    $existing = @($Targets | Where-Object { Test-Path -LiteralPath $_.Path })
    if ($existing.Count -eq 0) {
        Write-Log -Message 'No known user-data targets were present; no data backup was required.'
        return [pscustomobject]@{ Success=$true; BackupRoot=$null; Items=@() }
    }

    $totalBytes = [int64]0
    foreach ($item in $existing) {
        if (Test-Path -LiteralPath $item.Path -PathType Container) {
            $totalBytes += Get-FolderSizeBytes -PathValue $item.Path
        } else {
            try { $totalBytes += [int64](Get-Item -LiteralPath $item.Path -Force).Length } catch { }
        }
    }
    $backupRoot = Join-Path (Join-Path $script:RootDir 'Backups') ("PreCleanReset-{0}" -f $script:RunId)
    $backupDriveFree = Get-DriveFreeGB -PathValue $backupRoot
    $neededGB = [math]::Ceiling(($totalBytes / 1GB) + 1.0)
    if ($null -ne $backupDriveFree -and $backupDriveFree -lt $neededGB) {
        Write-Log -Level ERROR -Message ('Clean reset was aborted: verified backup needs about {0} GB, but only {1} GB is available.' -f $neededGB,$backupDriveFree)
        return [pscustomobject]@{ Success=$false; BackupRoot=$backupRoot; Items=@() }
    }

    try {
        New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
        $verifiedItems = New-Object 'System.Collections.Generic.List[string]'
        foreach ($item in $existing) {
            $destination = Join-Path $backupRoot $item.Name
            if (Test-Path -LiteralPath $item.Path -PathType Container) {
                $robocopy = Resolve-CommandPath 'robocopy.exe'
                if ($robocopy) {
                    $copyResult = Invoke-LongCommand -FilePath $robocopy -Arguments @($item.Path,$destination,'/E','/COPY:DAT','/DCOPY:DAT','/R:1','/W:1','/XJ') -Description ('Backup data ' + $item.Name) -ProgressStart 5 -ProgressEnd 75 -ExpectedSeconds 300 -TimeoutSeconds 7200 -SuccessExitCodes @(0,1,2,3,4,5,6,7)
                    if ($copyResult.ExitCode -gt 7) { throw ('Robocopy failed with exit code ' + $copyResult.ExitCode + ' for ' + $item.Path) }
                } else {
                    Copy-Item -LiteralPath $item.Path -Destination $destination -Recurse -Force -ErrorAction Stop
                }
                $sourceBytes = Get-FolderSizeBytes -PathValue $item.Path
                $backupBytes = Get-FolderSizeBytes -PathValue $destination
            } else {
                Copy-Item -LiteralPath $item.Path -Destination $destination -Force -ErrorAction Stop
                $sourceBytes = [int64](Get-Item -LiteralPath $item.Path -Force).Length
                $backupBytes = [int64](Get-Item -LiteralPath $destination -Force).Length
            }
            if ($sourceBytes -ne $backupBytes) {
                throw ('Backup verification failed for ' + $item.Path)
            }
            [void]$verifiedItems.Add($item.Path)
            Write-Log -Level OK -Message ('Backed up and verified: ' + $item.Path)
        }
        Add-Action ('Created verified clean-reset data backup: ' + $backupRoot)
        return [pscustomobject]@{ Success=$true; BackupRoot=$backupRoot; Items=@($verifiedItems.ToArray()) }
    } catch {
        Write-Log -Level ERROR -Message ('Clean reset backup failed; no user data will be deleted: ' + $_.Exception.Message)
        return [pscustomobject]@{ Success=$false; BackupRoot=$backupRoot; Items=@() }
    }
}

function Invoke-CleanResetAdvanced {
    if ($WhatIf) {
        Write-Log -Level WARN -Message 'WhatIf: destructive clean reset was not started.'
        return
    }
    Write-Host ''
    Write-Host 'DESTRUCTIVE OPERATION: this removes selected application data and global packages.' -ForegroundColor Red
    Write-Host 'The one-click safe mode never performs these actions.' -ForegroundColor Yellow
    $phrase = Read-Host 'Type DELETE USER DATA to continue'
    if ($phrase -cne 'DELETE USER DATA') { Write-Log -Message 'Destructive reset cancelled.'; return }
    $confirm = Read-Host 'Type YES to uninstall OmniRoute and Claude Code packages and remove their user data'
    if ($confirm -cne 'YES') { Write-Log -Message 'Destructive reset cancelled at final confirmation.'; return }

    $targets = @(
        [pscustomobject]@{ Name='OmniRoute-Home'; Path=(Join-Path $script:UserRoot '.omniroute') },
        [pscustomobject]@{ Name='OmniRoute-AppData'; Path=(Join-Path $env:APPDATA 'omniroute') },
        [pscustomobject]@{ Name='Claude-Home'; Path=(Join-Path $script:UserRoot '.claude') },
        [pscustomobject]@{ Name='Claude-GlobalConfig'; Path=(Join-Path $script:UserRoot '.claude.json') },
        [pscustomobject]@{ Name='Claude-LocalShare'; Path=(Join-Path $script:UserRoot '.local\share\claude') },
        [pscustomobject]@{ Name='Claude-NativeExecutable'; Path=(Join-Path $script:UserRoot '.local\bin\claude.exe') }
    )

    Write-Log -Level STEP -Message 'Creating and verifying a backup before destructive cleanup.'
    $backup = New-CleanResetDataBackup -Targets $targets
    if (-not $backup.Success) {
        Write-Log -Level ERROR -Message 'Clean reset stopped. No user data deletion was performed because the backup could not be verified.'
        return
    }

    $resetComplete = $true
    foreach ($item in $targets) {
        if (Test-Path -LiteralPath $item.Path) {
            try {
                Remove-Item -LiteralPath $item.Path -Recurse -Force -ErrorAction Stop
                Add-Action ('Deleted user-data target after verified backup: ' + $item.Path)
            } catch {
                $resetComplete = $false
                Write-Log -Level ERROR -Message ('Failed to remove ' + $item.Path + ': ' + $_.Exception.Message)
            }
        }
    }

    if ($script:NpmPath) {
        $npmUninstall = Invoke-LongCommand -FilePath $script:NpmPath -Arguments @('uninstall','-g','omniroute','@anthropic-ai/claude-code') -Description 'Uninstall exact global npm packages' -ProgressStart 5 -ProgressEnd 80 -ExpectedSeconds 240 -TimeoutSeconds 900 -NonFatal
        if ($npmUninstall.ExitCode -ne 0) {
            $resetComplete = $false
            Write-Log -Level WARN -Message 'One or more global npm packages may remain. User data backup is available; fresh reinstall will not continue automatically.'
        }
    } elseif ($targets.Count -gt 0) {
        $resetComplete = $false
        Write-Log -Level WARN -Message 'npm was unavailable; global npm packages could not be removed. Fresh reinstall will not continue automatically.'
    }
    $winget = Resolve-CommandPath 'winget.exe'
    if ($winget) {
        $list = Invoke-Capture -FilePath $winget -Arguments @('list','--id','Anthropic.ClaudeCode','--exact','--source','winget')
        if ($list.ExitCode -eq 0 -and $list.Text -match '(?im)Anthropic[.]ClaudeCode|Claude Code') {
            $wingetUninstall = Invoke-LongCommand -FilePath $winget -Arguments @('uninstall','--id','Anthropic.ClaudeCode','--exact','--silent','--accept-source-agreements','--disable-interactivity') -Description 'Uninstall Claude Code WinGet package' -ProgressStart 80 -ProgressEnd 95 -ExpectedSeconds 180 -TimeoutSeconds 600 -NonFatal
            if ($wingetUninstall.ExitCode -ne 0) { $resetComplete = $false }
        }
    }
    if (-not $resetComplete) {
        Write-Log -Level ERROR -Message 'Clean reset was only partially completed. The verified backup was retained; automatic fresh installation was blocked to avoid a mixed/partial state.'
        return
    }
    Write-Log -Level WARN -Message ('Advanced clean reset completed. A verified copy of selected user data is available at: ' + $backup.BackupRoot)
    Write-Host ('Verified backup: {0}' -f $backup.BackupRoot) -ForegroundColor Yellow
    Write-Host 'Reset finished. The selected user data backup is available. Starting reinstall is now safe.' -ForegroundColor Yellow
    $script:CleanResetCompleted = $true
}

function Invoke-PathRepairAdvanced {
    Write-Log -Level STEP -Message 'Repairing only missing current-user PATH entries. No downloads, installs, or deletions will be performed.'
    $changed = $false
    $omni = Get-OmniRouteState
    if ($omni.ShimPath -and $omni.Prefix -and -not ($omni.PathUser -or $omni.PathMachine)) {
        if (Add-UserPathEntry -Directory $omni.Prefix) { $changed = $true }
    }
    $claude = Get-ClaudeState
    if ($claude.Callable -and $claude.ShimPath -and -not $claude.PathPersistent) {
        $claudeDir = Split-Path -Parent $claude.ShimPath
        if (Add-UserPathEntry -Directory $claudeDir) { $changed = $true }
    }
    Refresh-ProcessPath
    $installed = Get-InstalledSummary
    if ($installed.OmniRouteCallable -and $installed.OmniRoutePersistentPath) { Write-Log -Level OK -Message 'OmniRoute command is callable and its directory is on persistent PATH.' }
    elseif ($omni.ShimPath) { Write-Log -Level WARN -Message 'OmniRoute was detected but its PATH state could not be fully repaired.' }
    if ($installed.ClaudeCodeCallable -and $installed.ClaudeCodePersistentPath) { Write-Log -Level OK -Message 'Claude Code command is callable and its directory is on persistent PATH.' }
    elseif ($claude.ShimPath) { Write-Log -Level WARN -Message 'Claude Code was detected but its PATH state could not be fully repaired.' }
    if (-not $changed) { Write-Log -Message 'No PATH changes were needed or no installed executable directories were detected.' }
    Save-Report -Mode 'PATH-only repair' -Online $script:Online -Installed $installed
}

function Invoke-OmniRouteRuntimeCheckAdvanced {
    Write-Host ''
    Write-Host 'OmniRoute runtime check may migrate legacy settings or write diagnostic state.' -ForegroundColor Yellow
    Write-Host 'It is not executed in one-click safe mode.' -ForegroundColor Gray
    $approval = Read-Host 'Type RUN RUNTIME CHECK to continue'
    if ($approval -cne 'RUN RUNTIME CHECK') {
        Write-Log -Message 'Runtime check was not approved; no runtime diagnostic command was executed.'
        return
    }
    $omni = Get-OmniRouteState
    if (-not $omni.ShimPath -or -not $omni.Callable) {
        Write-Log -Level ERROR -Message 'OmniRoute CLI is not callable. Runtime check was not started.'
        return
    }
    $r = Invoke-LongCommand -FilePath $omni.ShimPath -Arguments @('runtime','check') -Description 'User-approved OmniRoute runtime check' -ProgressStart 5 -ProgressEnd 95 -ExpectedSeconds 180
    if ($r.ExitCode -eq 0) {
        $script:Outcomes.RuntimeCheck = 'Completed by explicit user approval; review output for driver/serverReady status'
        Add-Action 'User-approved OmniRoute runtime check completed.'
    } else {
        $script:Outcomes.RuntimeCheck = ('Failed with exit code ' + $r.ExitCode)
        Write-Log -Level ERROR -Message 'OmniRoute runtime check failed. See captured task log.'
    }
    Save-Report -Mode 'User-approved OmniRoute runtime check' -Online $script:Online -Installed (Get-InstalledSummary)
}

function Invoke-SmartInstallInteractive {
    Write-Host ''
    Write-Host 'SMART INSTALL / REPAIR' -ForegroundColor Cyan
    Write-Host 'This mode preserves user data and never removes existing packages.' -ForegroundColor Gray
    $approval = Read-Host 'Proceed with safe install/update and automatic fallbacks? [Y/n]'
    if ($approval -match '^(n|no)$') { Write-Log -Message 'Smart install cancelled by user.'; return }
    Invoke-OneClickSafeSetup
}

function Invoke-FullCleanReinstall {
    $script:CleanResetCompleted = $false
    Invoke-CleanResetAdvanced
    if (-not $script:CleanResetCompleted) {
        Write-Log -Level WARN -Message 'Full clean reinstall stopped because clean reset did not complete. No new installation was started.'
        return
    }
    Write-Log -Level STEP -Message 'Clean reset completed with a verified backup. Starting fresh installation from current stable channels.'
    Invoke-OneClickSafeSetup
}

function Invoke-UpdatePreservingData {
    Write-Host ''
    Write-Host 'UPDATE / REINSTALL - USER DATA WILL BE PRESERVED' -ForegroundColor Cyan
    Write-Host 'Existing sessions, provider settings, API keys, history and projects are not targeted.' -ForegroundColor Green
    $approval = Read-Host 'Check for updates and install only when needed? [Y/n]'
    if ($approval -match '^(n|no)$') { Write-Log -Message 'Update cancelled by user.'; return }
    Invoke-OneClickSafeSetup
}

function Invoke-UninstallOnlyAdvanced {
    Write-Host ''
    Write-Host 'UNINSTALL ONLY' -ForegroundColor Cyan
    Write-Host 'Default behavior removes application packages/executables only. User data is preserved.' -ForegroundColor Green
    Write-Host '  1) OmniRoute only'
    Write-Host '  2) Claude Code only'
    Write-Host '  3) Both tools'
    Write-Host '  0) Cancel'
    $selection = Read-Host 'Select tools to uninstall'
    if ($selection -notin @('1','2','3')) { Write-Log -Message 'Uninstall cancelled.'; return }
    $confirm = Read-Host 'Type UNINSTALL to continue'
    if ($confirm -cne 'UNINSTALL') { Write-Log -Message 'Uninstall cancelled at confirmation.'; return }

    if ($selection -in @('1','3')) {
        $npm = if ($script:NpmPath) { $script:NpmPath } else { Resolve-CommandPath 'npm' }
        if ($npm) {
            $r = Invoke-LongCommand -FilePath $npm -Arguments @('uninstall','-g','omniroute') -Description 'Uninstall OmniRoute global npm package' -ProgressStart 5 -ProgressEnd 45 -ExpectedSeconds 180 -TimeoutSeconds 900
            if ($r.ExitCode -eq 0) { Add-Action 'OmniRoute npm package uninstalled.' }
        } else { Write-Log -Level WARN -Message 'npm was not found; OmniRoute package uninstall was skipped.' }
    }
    if ($selection -in @('2','3')) {
        $npm = if ($script:NpmPath) { $script:NpmPath } else { Resolve-CommandPath 'npm' }
        if ($npm) {
            $r = Invoke-LongCommand -FilePath $npm -Arguments @('uninstall','-g','@anthropic-ai/claude-code') -Description 'Uninstall Claude Code global npm package' -ProgressStart 45 -ProgressEnd 65 -ExpectedSeconds 180 -TimeoutSeconds 900
            if ($r.ExitCode -eq 0) { Add-Action 'Claude Code npm package uninstall command completed.' }
        }
        $winget = Resolve-CommandPath 'winget.exe'
        if ($winget) {
            $r = Invoke-Capture -FilePath $winget -Arguments @('list','--id','Anthropic.ClaudeCode','--exact','--source','winget')
            if ($r.ExitCode -eq 0 -and $r.Text -match '(?i)Anthropic[.]ClaudeCode') {
                [void](Invoke-LongCommand -FilePath $winget -Arguments @('uninstall','--id','Anthropic.ClaudeCode','--exact','--silent','--accept-source-agreements','--disable-interactivity') -Description 'Uninstall Claude Code WinGet package' -ProgressStart 65 -ProgressEnd 85 -ExpectedSeconds 180 -TimeoutSeconds 900)
            }
        }
        $nativePath = Join-Path $script:UserRoot '.local\bin\claude.exe'
        if (Test-Path -LiteralPath $nativePath -PathType Leaf) {
            $backup = Backup-ClaudeNativeExecutable -PathValue $nativePath
            if ($backup -and $backup.Success) {
                Remove-Item -LiteralPath $nativePath -Force -ErrorAction Stop
                Add-Action ('Removed Native Claude executable; rollback copy: ' + $backup.BackupPath)
            } else { Write-Log -Level ERROR -Message 'Native Claude executable was retained because backup verification failed.' }
        }
    }

    $removeData = Read-Host 'Also remove user settings/history/API configuration? This is destructive. [y/N]'
    if ($removeData -match '^(y|yes)$') {
        $phrase = Read-Host 'Type DELETE USER DATA to authorize data removal'
        if ($phrase -ceq 'DELETE USER DATA') {
            $targets = @()
            if ($selection -in @('1','3')) {
                $targets += [pscustomobject]@{ Name='OmniRoute-Home'; Path=(Join-Path $script:UserRoot '.omniroute') }
                $targets += [pscustomobject]@{ Name='OmniRoute-AppData'; Path=(Join-Path $env:APPDATA 'omniroute') }
            }
            if ($selection -in @('2','3')) {
                $targets += [pscustomobject]@{ Name='Claude-Home'; Path=(Join-Path $script:UserRoot '.claude') }
                $targets += [pscustomobject]@{ Name='Claude-GlobalConfig'; Path=(Join-Path $script:UserRoot '.claude.json') }
                $targets += [pscustomobject]@{ Name='Claude-LocalShare'; Path=(Join-Path $script:UserRoot '.local\share\claude') }
            }
            $backup = New-CleanResetDataBackup -Targets $targets
            if ($backup.Success) {
                foreach ($item in $targets) {
                    if (Test-Path -LiteralPath $item.Path) { Remove-Item -LiteralPath $item.Path -Recurse -Force -ErrorAction Stop; Add-Action ('Removed user data after verified backup: ' + $item.Path) }
                }
                Write-Log -Level WARN -Message ('Selected user data removed after verified backup: ' + $backup.BackupRoot)
            } else { Write-Log -Level ERROR -Message 'User data removal was cancelled because backup verification failed.' }
        } else { Write-Log -Message 'User data was retained; confirmation phrase did not match.' }
    }
    Save-Report -Mode 'Uninstall only' -Online $script:Online -Installed (Get-InstalledSummary)
}

function Get-ManagedDataTargets {
    return @(
        [pscustomobject]@{ Name='OmniRoute-Home'; Path=(Join-Path $script:UserRoot '.omniroute'); Kind='Directory'; Group='OmniRoute'; Description='OmniRoute providers, settings, profiles and local state' },
        [pscustomobject]@{ Name='OmniRoute-AppData'; Path=(Join-Path $env:APPDATA 'omniroute'); Kind='Directory'; Group='OmniRoute'; Description='OmniRoute application data under AppData' },
        [pscustomobject]@{ Name='Claude-Home'; Path=(Join-Path $script:UserRoot '.claude'); Kind='Directory'; Group='Claude Code'; Description='Claude Code settings, history, skills, plugins and local state' },
        [pscustomobject]@{ Name='Claude-GlobalConfig'; Path=(Join-Path $script:UserRoot '.claude.json'); Kind='File'; Group='Claude Code'; Description='Claude Code global configuration and account/project metadata' },
        [pscustomobject]@{ Name='Claude-LocalShare'; Path=(Join-Path $script:UserRoot '.local\share\claude'); Kind='Directory'; Group='Claude Code'; Description='Claude Code local shared application state' }
    )
}

function Get-SelectedManagedTargets {
    param([ValidateSet('All','Claude','OmniRoute')][string]$Selection = 'All')
    $targets = @(Get-ManagedDataTargets)
    if ($Selection -eq 'Claude') { return @($targets | Where-Object { $_.Group -eq 'Claude Code' }) }
    if ($Selection -eq 'OmniRoute') { return @($targets | Where-Object { $_.Group -eq 'OmniRoute' }) }
    return $targets
}

function Get-DataFileInventory {
    param([Parameter(Mandatory=$true)][string]$PathValue)
    $result = New-Object 'System.Collections.Generic.List[object]'
    if (-not (Test-Path -LiteralPath $PathValue)) { return @() }
    $item = Get-Item -LiteralPath $PathValue -Force -ErrorAction Stop
    if (-not $item.PSIsContainer) {
        $hash = (Get-FileHash -LiteralPath $PathValue -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
        [void]$result.Add([pscustomobject]@{ RelativePath=$item.Name; Length=[int64]$item.Length; SHA256=$hash })
        return @($result.ToArray())
    }
    $root = $item.FullName.TrimEnd('\') + '\'
    foreach ($file in @(Get-ChildItem -LiteralPath $PathValue -File -Recurse -Force -ErrorAction Stop)) {
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        $relative = $file.FullName.Substring($root.Length)
        $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
        [void]$result.Add([pscustomobject]@{ RelativePath=$relative; Length=[int64]$file.Length; SHA256=$hash })
    }
    return @($result.ToArray())
}

function Copy-ManagedDataTarget {
    param([Parameter(Mandatory=$true)][string]$Source,[Parameter(Mandatory=$true)][string]$Destination,[Parameter(Mandatory=$true)][ValidateSet('File','Directory')][string]$Kind)
    if ($Kind -eq 'File') {
        $parent = Split-Path -Parent $Destination
        if (-not (Test-Path -LiteralPath $parent -PathType Container)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
        return
    }
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    foreach ($child in @(Get-ChildItem -LiteralPath $Source -Force -ErrorAction Stop)) {
        if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        Copy-Item -LiteralPath $child.FullName -Destination $Destination -Recurse -Force -ErrorAction Stop
    }
}

function Test-BackupPathOverlap {
    param([Parameter(Mandatory=$true)][string]$FirstPath,[Parameter(Mandatory=$true)][string]$SecondPath)
    try {
        $first = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($FirstPath)).TrimEnd('\')
        $second = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($SecondPath)).TrimEnd('\')
        if ($first.Equals($second,[StringComparison]::OrdinalIgnoreCase)) { return $true }
        $separator = [IO.Path]::DirectorySeparatorChar
        return ($first.StartsWith(($second + $separator),[StringComparison]::OrdinalIgnoreCase) -or $second.StartsWith(($first + $separator),[StringComparison]::OrdinalIgnoreCase))
    } catch { return $true }
}

function New-UserDataBackup {
    param(
        [ValidateSet('All','Claude','OmniRoute')][string]$Selection = 'All',
        [string]$DestinationRoot = ''
    )
    $targets = @(Get-SelectedManagedTargets -Selection $Selection | Where-Object { Test-Path -LiteralPath $_.Path })
    if ($targets.Count -eq 0) {
        Write-Log -Level WARN -Message 'No selected user-data folders/files were found. There is no current data to back up.'
        return [pscustomobject]@{ Success=$true; BackupRoot=$null; TargetCount=0 }
    }
    if ([string]::IsNullOrWhiteSpace($DestinationRoot)) { $DestinationRoot = Join-Path $script:RootDir 'Backups' }
    foreach ($target in $targets) {
        if (Test-BackupPathOverlap -FirstPath $DestinationRoot -SecondPath $target.Path) {
            Write-Log -Level ERROR -Message ('Backup stopped: destination overlaps a source data path and could recursively copy itself. Choose a separate folder. Destination=' + $DestinationRoot + '; source=' + $target.Path)
            return [pscustomobject]@{ Success=$false; BackupRoot=$null; TargetCount=0; Error='Destination overlaps source data.' }
        }
    }
    $estimatedBytes = [int64]0
    foreach ($target in $targets) {
        if ($target.Kind -eq 'File') {
            try { $estimatedBytes += [int64](Get-Item -LiteralPath $target.Path -Force -ErrorAction Stop).Length } catch { }
        } else {
            $estimatedBytes += [int64](Get-FolderSizeBytes -PathValue $target.Path)
        }
    }
    $destinationFreeGB = Get-DriveFreeGB -PathValue $DestinationRoot
    if ($null -ne $destinationFreeGB -and ([double]$destinationFreeGB * 1GB) -lt ($estimatedBytes + 256MB)) {
        Write-Log -Level ERROR -Message ('Backup stopped before copying: destination has {0:N2} GB free but approximately {1:N2} GB plus a 256 MB safety margin is required.' -f $destinationFreeGB,(($estimatedBytes+256MB)/1GB))
        return [pscustomobject]@{ Success=$false; BackupRoot=$null; TargetCount=0; EstimatedBytes=$estimatedBytes }
    }
    Write-Log -Message ('Estimated backup data size: {0:N1} MB; destination free space: {1} GB' -f ($estimatedBytes/1MB),$destinationFreeGB)
    try { New-Item -ItemType Directory -Path $DestinationRoot -Force | Out-Null }
    catch { Write-Log -Level ERROR -Message ('Cannot create backup destination: ' + $_.Exception.Message); return [pscustomobject]@{ Success=$false; BackupRoot=$null; TargetCount=0 } }
    $backupRoot = Join-Path $DestinationRoot ('DataBackup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-PID' + $PID)
    $payloadRoot = Join-Path $backupRoot 'Payload'
    New-Item -ItemType Directory -Path $payloadRoot -Force | Out-Null
    $manifestTargets = New-Object 'System.Collections.Generic.List[object]'
    $index = 0
    try {
        foreach ($target in $targets) {
            $index++
            $sourceInventory = @(Get-DataFileInventory -PathValue $target.Path)
            if ($target.Kind -eq 'File') {
                $payloadFolder = Join-Path $payloadRoot $target.Name
                $payloadPath = Join-Path $payloadFolder (Split-Path -Leaf $target.Path)
                New-Item -ItemType Directory -Path $payloadFolder -Force | Out-Null
            } else {
                $payloadPath = Join-Path $payloadRoot $target.Name
            }
            Write-Log -Level STEP -Message ('Backing up {0} ({1} files)...' -f $target.Name,$sourceInventory.Count)
            Copy-ManagedDataTarget -Source $target.Path -Destination $payloadPath -Kind $target.Kind
            $backupInventory = @(Get-DataFileInventory -PathValue $payloadPath)
            $sourceMap = @{}; foreach ($f in $sourceInventory) { $sourceMap[$f.RelativePath] = $f }
            $backupMap = @{}; foreach ($f in $backupInventory) { $backupMap[$f.RelativePath] = $f }
            if ($sourceMap.Count -ne $backupMap.Count) { throw ('File count mismatch while verifying ' + $target.Name) }
            foreach ($key in $sourceMap.Keys) {
                if (-not $backupMap.ContainsKey($key) -or $sourceMap[$key].Length -ne $backupMap[$key].Length -or $sourceMap[$key].SHA256 -ne $backupMap[$key].SHA256) {
                    throw ('SHA256/size verification failed for ' + $target.Name + '\' + $key)
                }
            }
            $relativePayload = 'Payload\' + $target.Name
            if ($target.Kind -eq 'File') { $relativePayload += '\' + (Split-Path -Leaf $target.Path) }
            [void]$manifestTargets.Add([pscustomobject]@{
                Name=$target.Name; Group=$target.Group; Description=$target.Description; OriginalPath=$target.Path; Kind=$target.Kind
                PayloadPath=$relativePayload; FileCount=$backupInventory.Count
                TotalBytes=[int64](($backupInventory | Measure-Object -Property Length -Sum).Sum)
                Files=$backupInventory
            })
            Write-Log -Level OK -Message ('Backup verified with SHA256: ' + $target.Name)
            Set-TaskProgress -Activity 'User data backup' -Status ('Verified target {0}/{1}: {2}' -f $index,$targets.Count,$target.Name) -Percent ([int](5 + (85*$index/$targets.Count))) -Id 4
        }
        $manifest = [pscustomobject]@{
            SchemaVersion=1; ManagerVersion=$script:AppVersion; CreatedAt=(Get-Date).ToString('o')
            ComputerName=$env:COMPUTERNAME; UserProfile=$script:UserRoot; Selection=$Selection
            IncludesSecrets=$true; Warning='This backup may contain API keys, access tokens, sign-in state, provider credentials and private project metadata. Store it securely.'
            Targets=@($manifestTargets.ToArray())
        }
        $manifestPath = Join-Path $backupRoot 'backup-manifest.json'
        $manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
        $readback = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        if (@($readback.Targets).Count -ne $manifestTargets.Count) { throw 'Backup manifest read-back validation failed.' }
        Add-Action ('Created verified user data backup: ' + $backupRoot)
        $totalBytes = [int64]((@($manifestTargets.ToArray()) | Measure-Object -Property TotalBytes -Sum).Sum)
        Write-Log -Level OK -Message ('Backup completed: {0} target(s), {1:N1} MB total. Manifest: {2}' -f $manifestTargets.Count,($totalBytes/1MB),$manifestPath)
        Complete-TaskProgress -Activity 'User data backup' -Id 4
        return [pscustomobject]@{ Success=$true; BackupRoot=$backupRoot; TargetCount=$manifestTargets.Count; ManifestPath=$manifestPath }
    } catch {
        Write-Log -Level ERROR -Message ('Backup failed verification. The original data was not modified. Incomplete backup retained for inspection: ' + $_.Exception.Message)
        Complete-TaskProgress -Activity 'User data backup' -Id 4
        return [pscustomobject]@{ Success=$false; BackupRoot=$backupRoot; TargetCount=$manifestTargets.Count }
    }
}

function Test-UserDataBackup {
    param([Parameter(Mandatory=$true)][string]$BackupRoot)
    $manifestPath = Join-Path $BackupRoot 'backup-manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw 'Backup manifest is missing.' }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ([int]$manifest.SchemaVersion -ne 1 -or @($manifest.Targets).Count -eq 0) { throw 'Backup manifest schema or target list is invalid.' }
    $allowedTargets = @(Get-ManagedDataTargets)
    foreach ($target in @($manifest.Targets)) {
        $knownTarget = @($allowedTargets | Where-Object { $_.Name -eq [string]$target.Name -and $_.Kind -eq [string]$target.Kind } | Select-Object -First 1)
        if ($knownTarget.Count -eq 0) { throw ('Backup contains an unknown target or kind: ' + $target.Name) }
        $payloadRelative = [string]$target.PayloadPath
        if ([string]::IsNullOrWhiteSpace($payloadRelative) -or $payloadRelative -notmatch '^Payload[\\/]' -or $payloadRelative -match '(^|[\\/])\.\.([\\/]|$)' -or [IO.Path]::IsPathRooted($payloadRelative)) { throw ('Unsafe payload path in backup manifest: ' + $payloadRelative) }
        $payload = Join-Path $BackupRoot $payloadRelative
        if (-not (Test-Path -LiteralPath $payload)) { throw ('Backup payload is missing: ' + $target.Name) }
        $actual = @(Get-DataFileInventory -PathValue $payload)
        $expectedMap = @{}; foreach ($f in @($target.Files)) { $expectedMap[[string]$f.RelativePath] = $f }
        $actualMap = @{}; foreach ($f in $actual) { $actualMap[[string]$f.RelativePath] = $f }
        if ($expectedMap.Count -ne $actualMap.Count) { throw ('Backup file count mismatch: ' + $target.Name) }
        foreach ($key in $expectedMap.Keys) {
            if (-not $actualMap.ContainsKey($key) -or [int64]$expectedMap[$key].Length -ne [int64]$actualMap[$key].Length -or [string]$expectedMap[$key].SHA256 -ne [string]$actualMap[$key].SHA256) {
                throw ('Backup checksum verification failed: ' + $target.Name + '\' + $key)
            }
        }
    }
    return $manifest
}

function Invoke-BackupDataMenu {
    Write-Host ''
    Write-Host 'USER DATA BACKUP' -ForegroundColor Cyan
    Write-Host '  1) Backup all OmniRoute + Claude Code data'
    Write-Host '  2) Backup Claude Code data only'
    Write-Host '  3) Backup OmniRoute data only'
    Write-Host '  0) Cancel'
    $pick = Read-Host 'Choose backup scope'
    $scope = switch ($pick) { '1' {'All'} '2' {'Claude'} '3' {'OmniRoute'} default {$null} }
    if (-not $scope) { Write-Log -Message 'Backup cancelled.'; return }
    Write-Host 'WARNING: settings folders can include API keys, login tokens and provider secrets.' -ForegroundColor Yellow
    $destination = Read-Host 'Backup destination folder (Enter = manager Backups folder)'
    $result = New-UserDataBackup -Selection $scope -DestinationRoot $destination
    if ($result.Success -and $result.BackupRoot) { Write-Host ('Backup verified: ' + $result.BackupRoot) -ForegroundColor Green }
    elseif ($result.Success) { Write-Host 'No selected data existed; no backup was necessary.' -ForegroundColor Yellow }
}

function Invoke-RestoreDataMenu {
    $selectedPath = Read-Host 'Enter a backup folder path, or press Enter to browse the manager Backups folder'
    if ([string]::IsNullOrWhiteSpace($selectedPath)) {
        $backupHome = Join-Path $script:RootDir 'Backups'
        if (-not (Test-Path -LiteralPath $backupHome -PathType Container)) { Write-Log -Level WARN -Message 'No manager Backups folder exists yet.'; return }
        $manifests = @()
        foreach ($directory in @(Get-ChildItem -LiteralPath $backupHome -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
            if (Test-Path -LiteralPath (Join-Path $directory.FullName 'backup-manifest.json') -PathType Leaf) { $manifests += $directory }
        }
        if ($manifests.Count -eq 0) { Write-Log -Level WARN -Message 'No restorable backups were found in the default Backups folder.'; return }
        Write-Host ''
        Write-Host 'AVAILABLE BACKUPS' -ForegroundColor Cyan
        for ($i=0; $i -lt $manifests.Count; $i++) {
            try { $m = Get-Content -LiteralPath (Join-Path $manifests[$i].FullName 'backup-manifest.json') -Raw | ConvertFrom-Json; $scopeText=[string]$m.Selection; $targetCount=@($m.Targets).Count }
            catch { $scopeText='Manifest error'; $targetCount=0 }
            Write-Host ('  {0}) {1} | {2} | targets: {3}' -f ($i+1),$manifests[$i].Name,$scopeText,$targetCount)
        }
        Write-Host '  0) Cancel'
        $choice = Read-Host 'Select backup to restore'
        if ($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $manifests.Count) { return }
        $selectedPath = $manifests[[int]$choice-1].FullName
    }
    if (-not (Test-Path -LiteralPath $selectedPath -PathType Container)) { Write-Log -Level ERROR -Message 'The selected backup folder does not exist.'; return }
    try { $manifest = Test-UserDataBackup -BackupRoot $selectedPath }
    catch { Write-Log -Level ERROR -Message ('Restore was blocked because backup verification failed: ' + $_.Exception.Message); return }
    Write-Host ''
    Write-Host ('Backup created: {0} | scope: {1}' -f $manifest.CreatedAt,$manifest.Selection) -ForegroundColor Cyan
    foreach ($t in @($manifest.Targets)) { Write-Host ('  - {0} ({1} files, {2:N1} MB)' -f $t.Name,$t.FileCount,([double]$t.TotalBytes/1MB)) }
    Write-Host 'Close Claude Code and OmniRoute before restoring. Existing data will first be backed up; restore replaces each selected folder/file, not only merges it.' -ForegroundColor Yellow
    $phrase = Read-Host 'Type RESTORE DATA to continue'
    if ($phrase -cne 'RESTORE DATA') { Write-Log -Message 'Restore cancelled; no files were changed.'; return }
    $pre = New-UserDataBackup -Selection 'All'
    if (-not $pre.Success) { Write-Log -Level ERROR -Message 'Restore blocked because the pre-restore safety backup failed.'; return }
    $rollback = New-Object 'System.Collections.Generic.List[object]'
    try {
        foreach ($t in @($manifest.Targets)) {
            $known = @(Get-ManagedDataTargets | Where-Object { $_.Name -eq [string]$t.Name } | Select-Object -First 1)
            if ($known.Count -eq 0) { throw ('Unknown or unsupported backup target: ' + $t.Name) }
            $destination = [string]$known[0].Path
            if ($destination -ne [string]$t.OriginalPath) { Write-Log -Level WARN -Message ('Backup originated from a different profile path; restoring to the current known location for ' + $t.Name) }
            $payload = Join-Path $selectedPath ([string]$t.PayloadPath)
            $rollbackPath = $destination + '.manager-rollback-' + $script:RunId
            $parent = Split-Path -Parent $destination
            if (-not (Test-Path -LiteralPath $parent -PathType Container)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            $hadOld = Test-Path -LiteralPath $destination
            if ($hadOld) { Move-Item -LiteralPath $destination -Destination $rollbackPath -Force -ErrorAction Stop }
            [void]$rollback.Add([pscustomobject]@{ Destination=$destination; RollbackPath=$rollbackPath; HadOld=$hadOld; Kind=[string]$t.Kind })
            Copy-ManagedDataTarget -Source $payload -Destination $destination -Kind ([string]$t.Kind)
            $restored = @(Get-DataFileInventory -PathValue $destination)
            $restoredMap=@{}; foreach ($f in $restored) { $restoredMap[$f.RelativePath]=$f }
            if ($restoredMap.Count -ne @($t.Files).Count) { throw ('Restored file count mismatch: ' + $t.Name) }
            foreach ($f in @($t.Files)) {
                if (-not $restoredMap.ContainsKey([string]$f.RelativePath) -or $restoredMap[[string]$f.RelativePath].SHA256 -ne [string]$f.SHA256) { throw ('Restored data verification failed: ' + $t.Name + '\' + $f.RelativePath) }
            }
            Write-Log -Level OK -Message ('Restored and checksum-verified: ' + $t.Name)
        }
        foreach ($r in @($rollback.ToArray())) {
            if ($r.HadOld -and (Test-Path -LiteralPath $r.RollbackPath)) {
                try { Remove-Item -LiteralPath $r.RollbackPath -Recurse -Force -ErrorAction Stop }
                catch { Write-Log -Level WARN -Message ('Restore succeeded; a temporary rollback copy could not be removed and was retained: ' + $r.RollbackPath) }
            }
        }
        Add-Action ('Restored user data from backup: ' + $selectedPath)
        Write-Log -Level OK -Message 'Restore completed and all restored files passed SHA256 verification.'
    } catch {
        Write-Log -Level ERROR -Message ('Restore failed; starting automatic rollback: ' + $_.Exception.Message)
        $rollbackItems = $rollback.ToArray()
        for ($j=$rollbackItems.Length-1; $j -ge 0; $j--) {
            $r = $rollbackItems[$j]
            try {
                if (Test-Path -LiteralPath $r.Destination) { Remove-Item -LiteralPath $r.Destination -Recurse -Force -ErrorAction Stop }
                if ($r.HadOld -and (Test-Path -LiteralPath $r.RollbackPath)) { Move-Item -LiteralPath $r.RollbackPath -Destination $r.Destination -Force -ErrorAction Stop }
            } catch { Write-Log -Level ERROR -Message ('Automatic rollback needs attention for ' + $r.Destination + ': ' + $_.Exception.Message) }
        }
        Write-Log -Level WARN -Message ('Pre-restore safety backup retained at: ' + $pre.BackupRoot)
    }
}

function Test-EndpointConnectivity {
    param([Parameter(Mandatory=$true)][string]$Name,[Parameter(Mandatory=$true)][string]$Uri)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $status = 'Failed'; $detail = ''; $request = $null; $response = $null
    try {
        $u = [uri]$Uri
        $proxyValue = if ($env:HTTPS_PROXY) { $env:HTTPS_PROXY } elseif ($env:HTTP_PROXY) { $env:HTTP_PROXY } elseif ($env:ALL_PROXY) { $env:ALL_PROXY } else { $null }
        if (-not $proxyValue) {
            $addresses = [Net.Dns]::GetHostAddresses($u.DnsSafeHost)
            if (-not $addresses -or $addresses.Count -eq 0) { throw 'DNS returned no addresses.' }
        }
        $request = [System.Net.HttpWebRequest]::Create($Uri)
        $request.Method = 'HEAD'; $request.UserAgent = 'OmniRoute-ClaudeCode-Manager/8.0.0'
        $request.AllowAutoRedirect = $true; $request.Timeout = 12000; $request.ReadWriteTimeout = 12000
        if ($proxyValue) { try { $request.Proxy = New-Object -TypeName System.Net.WebProxy -ArgumentList $proxyValue } catch { throw 'The configured proxy URL could not be applied to this diagnostic request.' } }
        else { $request.Proxy = [System.Net.WebRequest]::DefaultWebProxy }
        try { $response = [System.Net.HttpWebResponse]$request.GetResponse(); $status = 'Reachable / HTTP ' + [int]$response.StatusCode; $detail = $response.StatusDescription }
        catch [System.Net.WebException] {
            if ($_.Exception.Response -is [System.Net.HttpWebResponse]) { $response = [System.Net.HttpWebResponse]$_.Exception.Response; $status = 'Reachable / HTTP ' + [int]$response.StatusCode; $detail = $response.StatusDescription }
            else { throw }
        }
    } catch { $detail = $_.Exception.Message; $status = 'Failed' }
    finally { if ($response) { try { $response.Dispose() } catch { } }; if ($request) { try { $request.Abort() } catch { } }; $watch.Stop() }
    return [pscustomobject]@{ Name=$Name; Uri=$Uri; Result=$status; Detail=$detail; Milliseconds=[int]$watch.Elapsed.TotalMilliseconds }
}

function Invoke-NetworkDiagnostics {
    Write-Log -Level STEP -Message 'Testing DNS and HTTPS reachability for the official package/download services.'
    $endpoints = @(
        [pscustomobject]@{ Name='Anthropic installer'; Uri='https://claude.ai/install.ps1' },
        [pscustomobject]@{ Name='Claude binary host'; Uri='https://downloads.claude.ai/' },
        [pscustomobject]@{ Name='Claude storage mirror'; Uri='https://storage.googleapis.com/' },
        [pscustomobject]@{ Name='GitHub API'; Uri='https://api.github.com/' },
        [pscustomobject]@{ Name='GitHub raw'; Uri='https://raw.githubusercontent.com/' },
        [pscustomobject]@{ Name='npm registry'; Uri='https://registry.npmjs.org/' },
        [pscustomobject]@{ Name='WinGet CDN'; Uri='https://cdn.winget.microsoft.com/' }
    )
    Write-Host ''
    Write-Host ('Proxy variables configured: HTTPS_PROXY={0}; HTTP_PROXY={1}; ALL_PROXY={2}. Proxy values are not printed.' -f [bool]$env:HTTPS_PROXY,[bool]$env:HTTP_PROXY,[bool]$env:ALL_PROXY) -ForegroundColor Gray
    $results = @()
    foreach ($ep in $endpoints) {
        $r = Test-EndpointConnectivity -Name $ep.Name -Uri $ep.Uri
        $results += $r
        $color = if ($r.Result -like 'Reachable*') { 'Green' } else { 'Red' }
        Write-Host ('{0,-24} {1,-22} {2,6} ms | {3}' -f $r.Name,$r.Result,$r.Milliseconds,$r.Detail) -ForegroundColor $color
        $level = if ($r.Result -like 'Reachable*') { 'OK' } else { 'WARN' }
        Write-Log -Level $level -Message ('Network probe {0}: {1} | {2} ms | {3}' -f $r.Name,$r.Result,$r.Milliseconds,$r.Detail)
    }
    $reportPath = Join-Path $script:ReportDir ('Network-' + $script:RunId + '.json')
    $results | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $reportPath -Encoding UTF8
    Write-Host ('Network report: ' + $reportPath) -ForegroundColor Cyan
    Write-Host 'HTTP 403/404 still proves the host was reached over DNS+TLS+HTTP; the endpoint path may simply not be public.' -ForegroundColor DarkGray
}

function Invoke-ComponentUninstall {
    param([ValidateSet('OmniRoute','ClaudeCode')][string]$Component)
    $phrase = if ($Component -eq 'OmniRoute') { 'UNINSTALL OMNIROUTE' } else { 'UNINSTALL CLAUDE CODE' }
    Write-Host ''
    Write-Host ('Uninstall ' + $Component + ' application files only. User settings, history, API keys and provider data will be preserved.') -ForegroundColor Yellow
    if ((Read-Host ('Type ' + $phrase + ' to continue')) -cne $phrase) {
        Write-Log -Message ($Component + ' uninstall cancelled.')
        return
    }

    if ($Component -eq 'OmniRoute') {
        $npm = if ($script:NpmPath) { $script:NpmPath } else { Resolve-CommandPath 'npm' }
        if (-not $npm) { Write-Log -Level ERROR -Message 'npm was not found; OmniRoute package uninstall could not run.'; return }
        $before = Get-OmniRouteState
        if (-not $before.PackageRoot -and -not $before.ShimPath) { Write-Log -Level WARN -Message 'No OmniRoute global npm installation was detected.'; return }
        $run = Invoke-LongCommand -FilePath $npm -Arguments @('uninstall','-g','omniroute') -Description 'Uninstall OmniRoute only' -ProgressStart 10 -ProgressEnd 90 -ExpectedSeconds 120 -TimeoutSeconds 600 -NonFatal
        Refresh-ProcessPath
        $after = Get-OmniRouteState
        if ($run.ExitCode -eq 0 -and -not $after.Callable -and -not $after.PackageRoot) {
            Add-Action 'OmniRoute application package uninstalled; user data preserved.'
            Write-Log -Level OK -Message 'OmniRoute package uninstall verified. Settings and user data were not touched.'
        } else {
            Write-Log -Level WARN -Message ('OmniRoute uninstall could not be fully verified. Remaining command=' + $after.ShimPath + '; packageRoot=' + $after.PackageRoot)
        }
        return
    }

    $beforeClaude = Get-ClaudeState
    $attempted = 0
    $failed = 0
    $npm = if ($script:NpmPath) { $script:NpmPath } else { Resolve-CommandPath 'npm' }
    if ($beforeClaude.NpmPackageRoot -and $npm) {
        $attempted++
        $r = Invoke-LongCommand -FilePath $npm -Arguments @('uninstall','-g','@anthropic-ai/claude-code') -Description 'Uninstall Claude Code npm channel only' -ProgressStart 8 -ProgressEnd 32 -ExpectedSeconds 120 -TimeoutSeconds 600 -NonFatal
        if ($r.ExitCode -ne 0) { $failed++ }
    }

    $winget = Resolve-CommandPath 'winget.exe'
    if ($winget) {
        $listing = Invoke-Capture -FilePath $winget -Arguments @('list','--id','Anthropic.ClaudeCode','--exact','--source','winget')
        if ($listing.ExitCode -eq 0 -and $listing.Text -match '(?i)Anthropic[.]ClaudeCode') {
            $attempted++
            $r = Invoke-LongCommand -FilePath $winget -Arguments @('uninstall','--id','Anthropic.ClaudeCode','--exact','--silent','--accept-source-agreements','--disable-interactivity') -Description 'Uninstall Claude Code WinGet channel only' -ProgressStart 34 -ProgressEnd 62 -ExpectedSeconds 180 -TimeoutSeconds 600 -NonFatal
            if ($r.ExitCode -ne 0) { $failed++ }
        }
    }

    $nativePath = Join-Path $script:UserRoot '.local\bin\claude.exe'
    if (Test-Path -LiteralPath $nativePath -PathType Leaf) {
        $attempted++
        $backup = Backup-ClaudeNativeExecutable -PathValue $nativePath
        if ($backup -and $backup.Success) {
            try {
                Remove-Item -LiteralPath $nativePath -Force -ErrorAction Stop
                Add-Action ('Removed Native Claude executable after verified rollback backup: ' + $backup.BackupPath)
            } catch {
                $failed++
                Write-Log -Level ERROR -Message ('Could not remove Native Claude executable; backup remains available: ' + $_.Exception.Message)
            }
        } else {
            $failed++
            Write-Log -Level ERROR -Message 'Native Claude executable was retained because its rollback backup could not be verified.'
        }
    }

    Refresh-ProcessPath
    $afterClaude = Get-ClaudeState
    if (-not $afterClaude.Callable -and -not $afterClaude.NativeCallable -and -not $afterClaude.NpmPackageRoot) {
        Add-Action 'Claude Code application channels removed; user data preserved.'
        Write-Log -Level OK -Message ('Claude Code uninstall verified. Removed/checked channels=' + $attempted + '; failed=' + $failed + '. Settings/history/API configuration were preserved.')
    } elseif ($failed -gt 0 -or $afterClaude.Callable) {
        Write-Log -Level WARN -Message ('Claude Code uninstall is partial. A CLI channel remains or was not verified. Resolved path=' + $afterClaude.ShimPath + '; native=' + $afterClaude.NativePath + '; npmPackage=' + $afterClaude.NpmPackageRoot)
    } else {
        Write-Log -Level WARN -Message 'Some Claude Code package metadata remains. Review the uninstall report; user data was preserved.'
    }
}

function Invoke-ComponentManagerMenu {
    while ($true) {
        Write-Host ''
        Write-Host 'INDIVIDUAL COMPONENT MANAGER' -ForegroundColor Cyan
        [void](Show-ComponentMonitor)
        Write-Host '  1) Install / update OmniRoute only'
        Write-Host '  2) Install / update Claude Code only (WinGet primary + retries)'
        Write-Host '  3) Reinstall OmniRoute only (preserve OmniRoute data/config)'
        Write-Host '  4) Reinstall Claude Code only (preserve Claude settings/history)'
        Write-Host '  5) Install / update Node.js LTS via WinGet (OmniRoute prerequisite)'
        Write-Host '  6) Install / update Git for Windows via WinGet (recommended shell for Claude)'
        Write-Host '  7) Refresh WinGet sources'
        Write-Host '  8) Uninstall OmniRoute only (preserve data)'
        Write-Host '  9) Uninstall Claude Code only (preserve data)'
        Write-Host '  0) Back'
        $pick = Read-Host 'Select component action'
        if ($pick -eq '0') { return }
        if ($pick -notin @('1','2','3','4','5','6','7','8','9')) { Write-Host 'Invalid selection.' -ForegroundColor Yellow; continue }
        if ($pick -in @('3','4')) {
            $phrase = if ($pick -eq '3') { 'REINSTALL OMNIROUTE' } else { 'REINSTALL CLAUDE' }
            Write-Host 'The app executable/package will be replaced; matching user data and settings are not deleted.' -ForegroundColor Yellow
            if ((Read-Host ('Type ' + $phrase + ' to continue')) -cne $phrase) { Write-Log -Message 'Individual reinstall cancelled.'; continue }
        }
        if ($pick -eq '8') {
            Invoke-ComponentUninstall -Component 'OmniRoute'
        } elseif ($pick -eq '9') {
            Invoke-ComponentUninstall -Component 'ClaudeCode'
        } elseif ($pick -in @('1','3')) {
            $node = Test-NodeCompatibility
            if (-not $node.Compatible) { Write-Log -Level ERROR -Message ('Node.js prerequisite is not compatible: ' + $node.Reason); continue }
            $script:NpmPath = Resolve-CommandPath 'npm'
            if (-not $script:NpmPath) { Write-Log -Level ERROR -Message 'npm was not found. Install Node.js LTS first.'; continue }
            $script:Online = Get-OnlineVersions
            $state = Get-OmniRouteState
            $script:ForceOmniRouteInstall = ($pick -eq '3')
            try { [void](Install-OrUpdateOmniRoute -State $state) } finally { $script:ForceOmniRouteInstall = $false }
            $after = Get-OmniRouteState
            if ($after.Callable -and ($after.PathUser -or $after.PathMachine)) { Write-Log -Level OK -Message ('OmniRoute is callable after individual action: ' + $after.CliVersion) }
            else { Write-Log -Level ERROR -Message 'OmniRoute individual install/update could not be verified.' }
        } elseif ($pick -in @('2','4')) {
            $script:Online = Get-OnlineVersions
            $script:NpmPath = Resolve-CommandPath 'npm'
            $script:ForceClaudeInstall = ($pick -eq '4')
            try { [void](Install-OrUpdateClaudeCode) } finally { $script:ForceClaudeInstall = $false }
            Refresh-ProcessPath
            $after = Get-ClaudeState
            if ($after.Callable -and $after.PathPersistent) { Write-Log -Level OK -Message ('Claude Code is callable after individual action: ' + $after.Version) }
            else { Write-Log -Level ERROR -Message 'Claude Code individual install/update is not fully verified. Review the report/log.' }
        } elseif ($pick -in @('5','6')) {
            $winget = Resolve-CommandPath 'winget.exe'
            if (-not $winget) { Write-Log -Level ERROR -Message 'WinGet was not found. Install/update App Installer from Microsoft Store or use a different official Windows package path.'; continue }
            $packageId = if ($pick -eq '5') { 'OpenJS.NodeJS.LTS' } else { 'Git.Git' }
            $label = if ($pick -eq '5') { 'Node.js LTS' } else { 'Git for Windows' }
            $action = 'install'
            $existing = Invoke-Capture -FilePath $winget -Arguments @('list','--id',$packageId,'--exact')
            if ($existing.ExitCode -eq 0 -and $existing.Text -match [regex]::Escape($packageId)) { $action='upgrade' }
            [void](Invoke-LongCommand -FilePath $winget -Arguments @($action,'--id',$packageId,'--exact','--silent','--accept-package-agreements','--accept-source-agreements','--disable-interactivity') -Description ($label + ' via WinGet') -ProgressStart 8 -ProgressEnd 90 -ExpectedSeconds 300 -TimeoutSeconds 900 -NonFatal)
            Refresh-ProcessPath
            if ($pick -eq '5') {
                $nodeAfter = Test-NodeCompatibility
                if ($nodeAfter.Compatible) { Write-Log -Level OK -Message ('Node.js verified after package manager operation: ' + $nodeAfter.Version) }
                else { Write-Log -Level ERROR -Message 'Node.js installation was not verified. Open a new PowerShell window and rerun diagnostics.' }
            } else {
                $git = Resolve-CommandPath 'git.exe'
                if ($git) { $gitVersion = Invoke-Capture -FilePath $git -Arguments @('--version'); Write-Log -Level OK -Message ('Git verified: ' + $gitVersion.Text) }
                else { Write-Log -Level WARN -Message 'Git installation returned; command not yet on PATH. Open a new terminal or repair PATH.' }
            }
        } elseif ($pick -eq '7') {
            $winget = Resolve-CommandPath 'winget.exe'
            if (-not $winget) { Write-Log -Level WARN -Message 'WinGet is unavailable.'; continue }
            [void](Invoke-LongCommand -FilePath $winget -Arguments @('source','update','--disable-interactivity') -Description 'Refresh WinGet source catalogs' -ProgressStart 5 -ProgressEnd 95 -ExpectedSeconds 90 -TimeoutSeconds 300 -NonFatal)
        }
        Save-Report -Mode 'Individual component manager' -Online $script:Online -Installed (Get-InstalledSummary)
    }
}

function New-MonitorItem {
    param(
        [string]$Name,
        [AllowNull()][string]$Version,
        [string]$Status,
        [string]$Color,
        [string]$Detail = ''
    )
    return [pscustomobject]@{ Name=$Name; Version=$(if ([string]::IsNullOrWhiteSpace($Version)) { '-' } else { $Version }); Status=$Status; Color=$Color; Detail=$Detail }
}

function Test-LocalTcpPort {
    param([string]$ComputerName='127.0.0.1',[int]$Port=20128,[int]$TimeoutMilliseconds=350)
    $client = $null
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $async = $client.BeginConnect($ComputerName,$Port,$null,$null)
        $connected = $async.AsyncWaitHandle.WaitOne($TimeoutMilliseconds,$false)
        if (-not $connected) { return $false }
        $client.EndConnect($async)
        return $client.Connected
    } catch { return $false }
    finally { if ($client) { try { $client.Close() } catch { } } }
}

function Get-ComponentMonitorSnapshot {
    Refresh-ProcessPath
    $items = New-Object 'System.Collections.Generic.List[object]'

    # Required application CLIs.
    try {
        $claude = Get-ClaudeState
        if ($claude.Callable) {
            $pathNote = if ($claude.PathPersistent) { $claude.Kind } else { 'PATH not persistent' }
            $items.Add((New-MonitorItem -Name 'Claude Code' -Version $claude.Version -Status 'INSTALLED' -Color $(if ($claude.PathPersistent) { 'Green' } else { 'Yellow' }) -Detail $pathNote))
        } else {
            $items.Add((New-MonitorItem -Name 'Claude Code' -Version $null -Status 'NOT INSTALLED' -Color 'Red' -Detail 'CLI not callable'))
        }
    } catch { $items.Add((New-MonitorItem -Name 'Claude Code' -Version $null -Status 'CHECK ERROR' -Color 'Red' -Detail $_.Exception.Message)) }

    try {
        $omni = Get-OmniRouteState
        if ($omni.Callable) {
            $pathNote = if ($omni.PathUser -or $omni.PathMachine) { 'npm global CLI' } else { 'PATH not persistent' }
            $items.Add((New-MonitorItem -Name 'OmniRoute' -Version $omni.CliVersion -Status 'INSTALLED' -Color $(if ($omni.PathUser -or $omni.PathMachine) { 'Green' } else { 'Yellow' }) -Detail $pathNote))
        } else {
            $items.Add((New-MonitorItem -Name 'OmniRoute' -Version $null -Status 'NOT INSTALLED' -Color 'Red' -Detail 'Global CLI not callable'))
        }
    } catch { $items.Add((New-MonitorItem -Name 'OmniRoute' -Version $null -Status 'CHECK ERROR' -Color 'Red' -Detail $_.Exception.Message)) }

    $node = Test-NodeCompatibility
    if ($node.Compatible) {
        $items.Add((New-MonitorItem -Name 'Node.js' -Version $node.Version -Status 'COMPATIBLE' -Color 'Green' -Detail 'OmniRoute prerequisite'))
    } elseif ($node.Version) {
        $items.Add((New-MonitorItem -Name 'Node.js' -Version $node.Version -Status 'INCOMPATIBLE' -Color 'Yellow' -Detail $node.Reason))
    } else {
        $items.Add((New-MonitorItem -Name 'Node.js' -Version $null -Status 'NOT INSTALLED' -Color 'Red' -Detail 'Required to install/manage OmniRoute'))
    }

    $npmPath = Resolve-CommandPath 'npm'
    if ($npmPath) {
        $npmResult = Invoke-Capture -FilePath $npmPath -Arguments @('--version')
        $npmVersion = Get-SemVer $npmResult.Text
        if (-not $npmVersion) { $npmVersion = $npmResult.Text }
        $items.Add((New-MonitorItem -Name 'npm' -Version $npmVersion -Status 'INSTALLED' -Color 'Green' -Detail 'OmniRoute package manager'))
    } else {
        $items.Add((New-MonitorItem -Name 'npm' -Version $null -Status 'NOT INSTALLED' -Color 'Red' -Detail 'Installed with Node.js'))
    }

    $wingetPath = Resolve-CommandPath 'winget.exe'
    if ($wingetPath) {
        $wingetResult = Invoke-Capture -FilePath $wingetPath -Arguments @('--version')
        $wingetVersion = Get-SemVer $wingetResult.Text
        if (-not $wingetVersion) { $wingetVersion = $wingetResult.Text }
        $items.Add((New-MonitorItem -Name 'WinGet' -Version $wingetVersion -Status 'AVAILABLE' -Color 'Green' -Detail 'Package manager'))
    } else {
        $items.Add((New-MonitorItem -Name 'WinGet' -Version $null -Status 'NOT INSTALLED' -Color 'Yellow' -Detail 'Optional fallback; install App Installer'))
    }

    $gitPath = Resolve-CommandPath 'git.exe'
    if ($gitPath) {
        $gitResult = Invoke-Capture -FilePath $gitPath -Arguments @('--version')
        $gitVersion = Get-SemVer $gitResult.Text
        if (-not $gitVersion) { $gitVersion = $gitResult.Text }
        $items.Add((New-MonitorItem -Name 'Git' -Version $gitVersion -Status 'INSTALLED' -Color 'Green' -Detail 'Recommended for Claude Bash tool'))
    } else {
        $items.Add((New-MonitorItem -Name 'Git' -Version $null -Status 'OPTIONAL' -Color 'DarkGray' -Detail 'Claude can use PowerShell without Git'))
    }

    $psVersion = [string]$PSVersionTable.PSVersion
    $psOk = ($PSVersionTable.PSVersion -ge [version]'5.1')
    $items.Add((New-MonitorItem -Name 'PowerShell' -Version $psVersion -Status $(if ($psOk) { 'SUPPORTED' } else { 'UNSUPPORTED' }) -Color $(if ($psOk) { 'Green' } else { 'Red' }) -Detail 'Manager runtime'))

    if (Test-LocalTcpPort -ComputerName '127.0.0.1' -Port 20128) {
        $items.Add((New-MonitorItem -Name 'OmniRoute API' -Version '127.0.0.1:20128' -Status 'RUNNING' -Color 'Green' -Detail 'Local gateway responds on TCP'))
    } else {
        $items.Add((New-MonitorItem -Name 'OmniRoute API' -Version '127.0.0.1:20128' -Status 'STOPPED' -Color 'DarkYellow' -Detail 'Normal when runtime is not started'))
    }

    return @($items.ToArray())
}

function Show-ComponentMonitor {
    param([switch]$Detailed)
    $items = @(Get-ComponentMonitorSnapshot)
    Write-Host ''
    Write-Host 'SYSTEM COMPONENT MONITOR' -ForegroundColor Cyan
    Write-Host 'Green = available/compatible | Yellow = warning/optional fallback | Red = missing/error | Gray = optional' -ForegroundColor DarkGray
    foreach ($item in $items) {
        $line = ('  {0,-14} {1,-17} {2}' -f $item.Name,$item.Version,$item.Status)
        Write-Host $line -ForegroundColor $item.Color
        if ($Detailed -and $item.Detail) { Write-Host ('      ' + $item.Detail) -ForegroundColor DarkGray }
    }
    Write-Host ('  Refreshed: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -ForegroundColor DarkGray
    return $items
}

function Show-MainMenuWithMonitor {
    $items = @(Get-ComponentMonitorSnapshot)
    $left = @(
        'MAIN MENU - OMNIROUTE + CLAUDE CODE MANAGER',
        '  1) FULL CLEAN REINSTALL (backup + confirmation)',
        '  2) SMART INSTALL / REPAIR (keep user data)',
        '  3) DIAGNOSTICS / VERSION AUDIT (read-only)',
        '  4) UPDATE / REINSTALL (preserve user data)',
        '  5) UNINSTALL (packages / optional data)',
        '  6) REPAIR USER PATH',
        '  7) ONE-CLICK SMART SETUP',
        '  8) OMNIROUTE RUNTIME CHECK',
        '  9) OPEN OMNIROUTE DASHBOARD',
        ' 10) RUN CLAUDE THROUGH OMNIROUTE',
        ' 11) COMPONENT INSTALL / UPDATE / REINSTALL',
        ' 12) BACKUP USER DATA (SHA-256)',
        ' 13) RESTORE USER DATA (rollback)',
        ' 14) NETWORK DIAGNOSTICS',
        ' 15) COMPONENT MONITOR DETAILS',
        '  R) REFRESH MONITOR',
        '  0) EXIT'
    )
    $right = New-Object 'System.Collections.Generic.List[object]'
    [void]$right.Add([pscustomobject]@{ Text='SYSTEM COMPONENT MONITOR'; Color='Cyan' })
    [void]$right.Add([pscustomobject]@{ Text='Name           Version            Status'; Color='DarkGray' })
    foreach ($item in $items) {
        [void]$right.Add([pscustomobject]@{ Text=(' {0,-14} {1,-17} {2}' -f $item.Name,$item.Version,$item.Status); Color=$item.Color })
    }
    [void]$right.Add([pscustomobject]@{ Text=''; Color='DarkGray' })
    [void]$right.Add([pscustomobject]@{ Text='Green: ready | Yellow: caution | Red: missing'; Color='DarkGray' })
    [void]$right.Add([pscustomobject]@{ Text=('Updated: ' + (Get-Date -Format 'HH:mm:ss')); Color='DarkGray' })

    $total = [math]::Max($left.Count,$right.Count)
    for ($i=0; $i -lt $total; $i++) {
        $leftText = if ($i -lt $left.Count) { [string]$left[$i] } else { '' }
        $rightItem = if ($i -lt $right.Count) { $right[$i] } else { $null }
        if ($i -eq 0) {
            Write-Host ('{0,-66}' -f $leftText) -NoNewline -ForegroundColor Cyan
        } else {
            Write-Host ('{0,-66}' -f $leftText) -NoNewline -ForegroundColor Gray
        }
        if ($rightItem) { Write-Host ([string]$rightItem.Text) -ForegroundColor ([string]$rightItem.Color) }
        else { Write-Host '' }
    }
    Write-Host ''
    Write-Host 'Select an option (R refreshes monitoring without leaving the menu).' -ForegroundColor Gray
}


function Invoke-AdvancedMenu {
    while ($true) {
        Write-Host ''
        Show-MainMenuWithMonitor
        $choice = Read-Host 'Select an option'
        if ($choice -ieq 'r') { continue }
        switch ($choice) {
            '1' { Invoke-FullCleanReinstall }
            '2' { Invoke-SmartInstallInteractive }
            '3' { Invoke-Diagnostics }
            '4' { Invoke-UpdatePreservingData }
            '5' { Invoke-UninstallOnlyAdvanced }
            '6' { Invoke-PathRepairAdvanced }
            '7' { Invoke-OneClickSafeSetup }
            '8' { Invoke-OmniRouteRuntimeCheckAdvanced }
            '9' { try { Start-Process 'http://127.0.0.1:20128' } catch { Write-Log -Level WARN -Message ('Could not open dashboard: ' + $_.Exception.Message) } }
            '10' {
                $omni = Get-OmniRouteState
                if ($omni.Callable) {
                    Write-Host 'Starting Claude Code through OmniRoute. The local gateway should already be configured.' -ForegroundColor Gray
                    try {
                        if ([IO.Path]::GetExtension($omni.ShimPath).ToLowerInvariant() -in @('.cmd','.bat')) {
                            & (Join-Path $env:SystemRoot 'System32\cmd.exe') /d /c ('"' + $omni.ShimPath + '" run claude')
                        } else {
                            & $omni.ShimPath run claude
                        }
                        if ($LASTEXITCODE -ne 0) { Write-Log -Level WARN -Message ('Claude via OmniRoute returned exit code ' + $LASTEXITCODE) }
                    } catch { Write-Log -Level ERROR -Message ('Could not launch Claude through OmniRoute: ' + $_.Exception.Message) }
                } else { Write-Log -Level ERROR -Message 'OmniRoute CLI is not callable; launch was blocked.' }
            }
            '11' { Invoke-ComponentManagerMenu }
            '12' { Invoke-BackupDataMenu }
            '13' { Invoke-RestoreDataMenu }
            '14' { Invoke-NetworkDiagnostics }
            '15' { [void](Show-ComponentMonitor -Detailed) }
            '0' { return }
            default { Write-Host 'Invalid selection.' -ForegroundColor Yellow }
        }
        if ($script:ExitCode -ne 0) { Write-Host 'Review the latest report/log before retrying.' -ForegroundColor Yellow }
        $script:ProgressLast = 0
        $script:Errors.Clear()
        $script:Warnings.Clear()
    }
}

function Test-ScriptSyntax {
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($PSCommandPath,[ref]$tokens,[ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        foreach ($parseError in $parseErrors) { Write-Host ('Syntax error at line {0}: {1}' -f $parseError.Extent.StartLineNumber,$parseError.Message) -ForegroundColor Red }
        throw 'PowerShell syntax validation failed. No installation action was started.'
    }
    Write-Log -Level OK -Message 'PowerShell syntax validation passed.'
}

function Finish-Session {
    Write-Host ''
    if ($script:ExitCode -eq 0) { Write-Host 'Manager finished.' -ForegroundColor Green }
    else { Write-Host 'Manager finished with one or more items requiring attention. Review the log and JSON report.' -ForegroundColor Yellow }
    if (-not $NoPause) {
        try { [void](Read-Host 'Press Enter to close') } catch { }
    }
}

try {
    Write-Banner
    Test-ScriptSyntax
    if ($OneClick) { Invoke-OneClickSafeSetup }
    else { Invoke-AdvancedMenu }
} catch {
    Write-Log -Level ERROR -Message $_.Exception.Message
    Write-Host 'The manager stopped safely. Existing application data was not deleted by One-click mode.' -ForegroundColor Yellow
    $script:ExitCode = 1
} finally {
    Complete-TaskProgress -Activity 'One-click setup'
    Finish-Session
}

exit $script:ExitCode
