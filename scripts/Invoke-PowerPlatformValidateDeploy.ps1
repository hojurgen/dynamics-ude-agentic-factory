<#
.SYNOPSIS
  Validates, packs, and optionally deploys an unpacked Power Platform / Dataverse solution.
.DESCRIPTION
  Automates local Power Platform ALM validation and deployment for unpacked solutions under
  src\power-platform\solutions\<SolutionName>\src using the Microsoft Power Platform CLI (pac):
  1. Loads missing settings (such as DATAVERSE_URL) from .env.local without overwriting already-set
     environment variables.
  2. Verifies the unpacked solution folder and Other\Solution.xml exist.
  3. Scans all unpacked solution files under src\ to fail fast if hard-coded environment URLs
     (https://*.dynamics.com, https://*.sharepoint.com), secrets/credentials, or connection/environment
     GUID leaks are detected (excluding standard XML schema URIs and zero/empty GUIDs).
  4. Packs the solution with `pac solution pack` into $env:TEMP\pp-pack-<SolutionName>.zip
     (never writes .zip archives into the repository).
  5. Optionally runs `pac solution check` when -RunSolutionChecker is specified.
  6. Optionally imports the packed solution into Dataverse with `pac solution import --activate-plugins`
     when -Deploy is specified and a valid HTTPS Dataverse URL is configured.
  7. Prints a summary table and removes all temporary files in a finally block.
.PARAMETER SolutionName
  Name of the solution folder under SolutionsRoot. Defaults to 'MyFactoryCore'.
.PARAMETER SolutionsRoot
  Root directory containing unpacked solutions. Defaults to <repo>\src\power-platform\solutions.
.PARAMETER PackageType
  Solution package type passed to `pac solution pack`: 'Unmanaged' or 'Managed'. Defaults to 'Unmanaged'.
.PARAMETER EnvFile
  Path to the local environment file. Defaults to .env.local at the repository root.
.PARAMETER DataverseUrl
  Target Dataverse environment HTTPS URL (overrides DATAVERSE_URL from environment or EnvFile).
  Required only when -Deploy is specified.
.PARAMETER Deploy
  Import the packed solution into the target Dataverse environment. Off by default (validate/pack only).
.PARAMETER RunSolutionChecker
  Run `pac solution check` against the packed solution archive.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-PowerPlatformValidateDeploy.ps1
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-PowerPlatformValidateDeploy.ps1 -RunSolutionChecker
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-PowerPlatformValidateDeploy.ps1 -Deploy -DataverseUrl https://example-ude.crm.dynamics.com
#>
[CmdletBinding()]
param(
    [string]$SolutionName = 'MyFactoryCore',
    [string[]]$Solutions = @(),
    [switch]$AllSolutions,
    [string]$SolutionsRoot = '',
    [ValidateSet('Unmanaged', 'Managed')]
    [string]$PackageType = 'Unmanaged',
    [switch]$UseDotnetBuild,
    [string]$EnvFile = '',
    [string]$DataverseUrl,
    [switch]$Deploy,
    [switch]$RunSolutionChecker
)

$ErrorActionPreference = 'Stop'

$_scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $PSScriptRoot
} elseif (-not [string]::IsNullOrWhiteSpace($MyInvocation.MyCommand.Path)) {
    [System.IO.Path]::GetDirectoryName($MyInvocation.MyCommand.Path)
} else {
    (Get-Location).Path
}
$_repoRoot = [System.IO.Path]::GetDirectoryName($_scriptDir.TrimEnd('\', '/'))
function Get-FactoryConfigPathValue {
    param(
        [string]$RepoRoot,
        [string]$KeyName,
        [string]$DefaultRelative
    )
    $cfgPath = Join-Path $RepoRoot 'factory.config.yaml'
    if (Test-Path -LiteralPath $cfgPath -PathType Leaf) {
        $raw = Get-Content -LiteralPath $cfgPath -Raw
        if ($raw -match "(?m)^\s*${KeyName}:\s*['""]?([^'""#\r\n]+?)['""]?\s*(?:#.*)?$") {
            $rel = $Matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($rel)) {
                return $(if ([System.IO.Path]::IsPathRooted($rel)) { $rel } else { Join-Path $RepoRoot ($rel -replace '/', '\') })
            }
        }
    }
    return Join-Path $RepoRoot $DefaultRelative
}

if ([string]::IsNullOrWhiteSpace($SolutionsRoot)) {
    $SolutionsRoot = Get-FactoryConfigPathValue -RepoRoot $_repoRoot -KeyName 'solutions_root' -DefaultRelative 'src\power-platform\solutions'
}
if ([string]::IsNullOrWhiteSpace($EnvFile)) {
    $EnvFile = Join-Path $_repoRoot '.env.local'
}

function Read-DotEnvFile {
    param([string]$Path)

    $values = @{}
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $values
    }

    foreach ($rawLine in (Get-Content -LiteralPath $Path -ErrorAction Stop)) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) {
            continue
        }
        if ($line -match '^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            $key = $Matches[1]
            $val = $Matches[2].Trim()
            if ($val.Length -ge 2) {
                $first = $val[0]
                $last = $val[$val.Length - 1]
                if (($first -eq '"' -and $last -eq '"') -or ($first -eq "'" -and $last -eq "'")) {
                    $val = $val.Substring(1, $val.Length - 2)
                }
            }
            $values[$key] = $val
        }
    }
    return $values
}

function Get-MergedConfigValue {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][hashtable]$DotEnv,
        [hashtable]$ProcessEnv
    )

    $existing = $null
    if ($null -ne $ProcessEnv) {
        if ($ProcessEnv.ContainsKey($Name)) {
            $existing = [string]$ProcessEnv[$Name]
        }
    } else {
        $existing = [System.Environment]::GetEnvironmentVariable($Name)
    }

    if (-not [string]::IsNullOrWhiteSpace($existing)) {
        return $existing.Trim()
    }
    if ($DotEnv.ContainsKey($Name) -and -not [string]::IsNullOrWhiteSpace([string]$DotEnv[$Name])) {
        return ([string]$DotEnv[$Name]).Trim()
    }
    return ''
}

function Resolve-PowerPlatformConfig {
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$SolutionsRoot,
        [Parameter(Mandatory)][string]$PackageType,
        [string]$EnvFilePath,
        [string]$ExplicitDataverseUrl,
        [switch]$DeployMode,
        [hashtable]$ProcessEnv,
        [string]$PacExecutable
    )

    if ([string]::IsNullOrWhiteSpace($SolutionName)) {
        throw 'SolutionName must not be empty.'
    }
    if ([string]::IsNullOrWhiteSpace($SolutionsRoot) -or -not (Test-Path -LiteralPath $SolutionsRoot -PathType Container)) {
        throw "Solutions root folder does not exist: '$SolutionsRoot'."
    }

    $solutionRoot = Join-Path ([System.IO.Path]::GetFullPath($SolutionsRoot).TrimEnd('\', '/')) $SolutionName.Trim()
    $solutionSrc = Join-Path $solutionRoot 'src'
    if (-not (Test-Path -LiteralPath $solutionSrc -PathType Container)) {
        throw "Unpacked solution source folder not found: '$solutionSrc'."
    }

    $solutionXml = Join-Path $solutionSrc 'Other\Solution.xml'
    if (-not (Test-Path -LiteralPath $solutionXml -PathType Leaf)) {
        throw "Solution manifest not found: '$solutionXml'."
    }

    $dotEnv = Read-DotEnvFile -Path $EnvFilePath
    $resolvedUrl = if (-not [string]::IsNullOrWhiteSpace($ExplicitDataverseUrl)) {
        $ExplicitDataverseUrl.Trim()
    } else {
        Get-MergedConfigValue -Name 'DATAVERSE_URL' -DotEnv $dotEnv -ProcessEnv $ProcessEnv
    }

    if ($DeployMode) {
        if ([string]::IsNullOrWhiteSpace($resolvedUrl)) {
            throw "Deployment requires a Dataverse environment URL. Pass -DataverseUrl or set DATAVERSE_URL in the environment or '$EnvFilePath'."
        }
        $parsedUri = $null
        $isValidHttps = [System.Uri]::TryCreate($resolvedUrl, [System.UriKind]::Absolute, [ref]$parsedUri) -and
            $parsedUri.Scheme -eq [System.Uri]::UriSchemeHttps -and
            -not [string]::IsNullOrWhiteSpace($parsedUri.Host)
        if (-not $isValidHttps) {
            throw "Invalid Dataverse URL '$resolvedUrl'. Expected an absolute https:// URL."
        }
    }

    $pacPath = $PacExecutable
    if ([string]::IsNullOrWhiteSpace($pacPath)) {
        $pacCmd = Get-Command -Name 'pac' -ErrorAction SilentlyContinue
        if ($null -eq $pacCmd) {
            throw "Microsoft Power Platform CLI ('pac') was not found on PATH. Install Power Platform CLI before running this script."
        }
        $pacPath = $pacCmd.Source
    }

    return [pscustomobject]@{
        SolutionName  = $SolutionName.Trim()
        SolutionsRoot = [System.IO.Path]::GetFullPath($SolutionsRoot).TrimEnd('\', '/')
        SolutionSrc   = $solutionSrc
        SolutionXml   = $solutionXml
        PackageType   = $PackageType
        DataverseUrl  = $resolvedUrl
        PacExe        = $pacPath
    }
}

function Test-SolutionSourceHygiene {
    param(
        [Parameter(Mandatory)][string]$SolutionSrc
    )

    if (-not (Test-Path -LiteralPath $SolutionSrc -PathType Container)) {
        throw "Solution source folder does not exist: '$SolutionSrc'."
    }

    $findings = [System.Collections.Generic.List[object]]::new()
    $zeroGuid = '00000000-0000-0000-0000-000000000000'
    $guidPattern = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'

    $allowedSchemaHostPattern = '(?i)^https?://(www\.w3\.org|schemas\.microsoft\.com|schemas\.openxmlformats\.org|schemas\.xmlsoap\.org)(/|$)'

    $rules = @(
        @{
            Name    = 'HardcodedEnvironmentUrl'
            Pattern = '(?i)https?://[A-Za-z0-9.-]+\.(dynamics\.com|sharepoint\.com)(?::\d+)?(?:/[^\s"''<>]*)?'
        },
        @{
            Name    = 'SecretOrCredentialLeak'
            Pattern = '(?i)(?:(?:client_secret|clientsecret|sharedaccesskey|accountkey|access_token|refresh_token|api_key|apikey|password)["'']?\s*[:=]\s*["'']?(?![\s"'']*$|["'']?(?:<|\$\{|\{\{|placeholder|redacted|changeme))[A-Za-z0-9\-._~+/=]{6,}["'']?|Bearer\s+[A-Za-z0-9\-._~+/]{16,}=*|-----BEGIN\s+(?:RSA\s+|EC\s+)?PRIVATE\s+KEY-----)'
        },
        @{
            Name    = 'EnvironmentOrConnectionGuidLeak'
            Pattern = "(?i)(?:(?:tenantId|environmentId|subscriptionId|connectionId|organizationId|orgId)[""']?\s*[:=]\s*[""']?($guidPattern)[""']?|/(?:environments|connections)/($guidPattern)(?=[/""'\s<>]|$))"
        }
    )

    $textExtensions = @(
        '.xml', '.json', '.yaml', '.yml', '.txt', '.xaml', '.resx', '.js', '.ts', '.css', '.html', '.htm', '.config', '.svg', '.csv', '.md'
    )

    $files = Get-ChildItem -LiteralPath $SolutionSrc -Recurse -File -ErrorAction Stop |
        Where-Object { $textExtensions -contains $_.Extension.ToLowerInvariant() }

    $rootFull = [System.IO.Path]::GetFullPath($SolutionSrc).TrimEnd('\', '/')

    foreach ($file in $files) {
        $relPath = $file.FullName.Substring($rootFull.Length).TrimStart('\', '/')
        $lines = Get-Content -LiteralPath $file.FullName -ErrorAction Stop
        $lineNum = 0
        foreach ($line in $lines) {
            $lineNum++
            foreach ($rule in $rules) {
                $matches = [regex]::Matches($line, $rule.Pattern)
                foreach ($m in $matches) {
                    $matchedText = $m.Value
                    if ($rule.Name -eq 'HardcodedEnvironmentUrl' -and $matchedText -match $allowedSchemaHostPattern) {
                        continue
                    }
                    if ($rule.Name -eq 'EnvironmentOrConnectionGuidLeak') {
                        $guidVal = if ($m.Groups[1].Success) { $m.Groups[1].Value } elseif ($m.Groups[2].Success) { $m.Groups[2].Value } else { '' }
                        if ([string]::Equals($guidVal, $zeroGuid, [System.StringComparison]::OrdinalIgnoreCase)) {
                            continue
                        }
                    }
                    $findings.Add([pscustomobject]@{
                        File  = $relPath
                        Line  = $lineNum
                        Rule  = $rule.Name
                        Match = $matchedText
                    })
                }
            }
        }
    }

    return $findings.ToArray()
}

function Get-OrderedSolutions {
    param(
        [Parameter(Mandatory)][string]$SolutionsRoot,
        [string[]]$ExplicitSolutions = @(),
        [string]$DefaultSolution = 'MyFactoryCore',
        [switch]$All
    )

    if ($ExplicitSolutions -and $ExplicitSolutions.Count -gt 0) {
        return @($ExplicitSolutions | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
    if (-not $All) {
        return @($DefaultSolution)
    }
    if (-not (Test-Path -LiteralPath $SolutionsRoot -PathType Container)) {
        throw "SolutionsRoot folder does not exist: '$SolutionsRoot'."
    }
    $found = @(Get-ChildItem -LiteralPath $SolutionsRoot -Directory | Where-Object {
        Test-Path -LiteralPath (Join-Path $_.FullName 'src\Other\Solution.xml') -PathType Leaf
    } | Sort-Object Name | ForEach-Object { $_.Name })
    if ($found.Count -eq 0) {
        throw "No unpacked solutions containing src\Other\Solution.xml found under '$SolutionsRoot'."
    }
    return $found
}

function Resolve-SolutionBuildMode {
    param(
        [Parameter(Mandatory)][string]$SolutionDir,
        [switch]$ForceDotnetBuild
    )

    $cdsproj = Get-ChildItem -LiteralPath $SolutionDir -Filter '*.cdsproj' -File -ErrorAction SilentlyContinue | Select-Object -First 1
    $projectRefs = @()
    if ($null -ne $cdsproj) {
        $raw = Get-Content -LiteralPath $cdsproj.FullName -Raw -ErrorAction SilentlyContinue
        $projectRefs = @([regex]::Matches($raw, '<ProjectReference\s+Include="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    }
    $useDotnet = ($null -ne $cdsproj) -and ($ForceDotnetBuild -or $projectRefs.Count -gt 0)
    return [pscustomobject]@{
        Mode              = if ($useDotnet) { 'DotnetCdsProj' } else { 'PacSolutionPack' }
        CdsProjPath       = if ($null -ne $cdsproj) { $cdsproj.FullName } else { '' }
        ProjectReferences = $projectRefs
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $targetSolutions = @(Get-OrderedSolutions -SolutionsRoot $SolutionsRoot -ExplicitSolutions $Solutions -DefaultSolution $SolutionName -All:$AllSolutions)
    $allResults = [System.Collections.Generic.List[object]]::new()

    foreach ($curSolution in $targetSolutions) {
    $config = Resolve-PowerPlatformConfig `
        -SolutionName $curSolution `
        -SolutionsRoot $SolutionsRoot `
        -PackageType $PackageType `
        -EnvFilePath $EnvFile `
        -ExplicitDataverseUrl $DataverseUrl `
        -DeployMode:$Deploy

    $solFolder = Split-Path -Parent $config.SolutionSrc
    $buildMode = Resolve-SolutionBuildMode -SolutionDir $solFolder -ForceDotnetBuild:$UseDotnetBuild
    $results = [System.Collections.Generic.List[object]]::new()
    $zipPath = Join-Path $env:TEMP ("pp-pack-{0}.zip" -f $config.SolutionName)
    $checkerDir = Join-Path $env:TEMP ("pp-check-{0}-{1}" -f $config.SolutionName, [guid]::NewGuid().ToString('N'))

    try {
        # 1. Fail-fast hygiene scan for hard-coded URLs, secrets, and environment/connection GUID leaks
        Write-Host "Scanning unpacked solution '$($config.SolutionName)' for URL, secret, and GUID leaks..."
        $findings = @(Test-SolutionSourceHygiene -SolutionSrc $config.SolutionSrc)
        if ($findings.Count -gt 0) {
            $results.Add([pscustomobject]@{
                Step     = 'HygieneScan'
                Solution = $config.SolutionName
                ExitCode = 1
                Status   = 'Fail'
                Details  = "$($findings.Count) finding(s) detected"
            })
            foreach ($finding in $findings) {
                Write-Host ("  [HygieneScan] {0}:{1} ({2}) -> {3}" -f $finding.File, $finding.Line, $finding.Rule, $finding.Match)
            }
        } else {
            $results.Add([pscustomobject]@{
                Step     = 'HygieneScan'
                Solution = $config.SolutionName
                ExitCode = 0
                Status   = 'Pass'
                Details  = 'No URL, secret, or connection GUID leaks found'
            })

            # 2. Pack solution into $env:TEMP (never inside the repository)
            if (Test-Path -LiteralPath $zipPath) {
                Remove-Item -LiteralPath $zipPath -Force -ErrorAction Stop
            }

            if ($buildMode.Mode -eq 'DotnetCdsProj') {
                Write-Host "Building .cdsproj '$($buildMode.CdsProjPath)' ($($config.PackageType)) with dotnet build..."
                $dotnetOut = @(& dotnet build $buildMode.CdsProjPath -c Release "-p:SolutionPackageType=$($config.PackageType)" 2>&1 | ForEach-Object { "$_" })
                $packExit = $LASTEXITCODE
                $builtZip = Get-ChildItem -Path (Join-Path $solFolder 'bin\Release') -Filter '*.zip' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if ($packExit -eq 0 -and $null -ne $builtZip) {
                    Copy-Item -LiteralPath $builtZip.FullName -Destination $zipPath -Force
                }
                $packOut = $dotnetOut
            } else {
                $packArgs = @(
                    'solution', 'pack',
                    '--zipfile', $zipPath,
                    '--folder', $config.SolutionSrc,
                    '--packagetype', $config.PackageType
                )
                Write-Host "Packing '$($config.SolutionName)' ($($config.PackageType)) with pac solution pack..."
                $packOut = @(& $config.PacExe @packArgs 2>&1 | ForEach-Object { "$_" })
                $packExit = $LASTEXITCODE
            }
            $zipReady = (Test-Path -LiteralPath $zipPath -PathType Leaf) -and ((Get-Item -LiteralPath $zipPath).Length -gt 0)
            $packStatus = if ($packExit -eq 0 -and $zipReady) { 'Pass' } else { 'Fail' }
            $packDetails = if ($packStatus -eq 'Pass') {
                "Packed $((Get-Item -LiteralPath $zipPath).Length) bytes"
            } else {
                'pac solution pack failed or produced empty archive'
            }
            $results.Add([pscustomobject]@{
                Step     = 'Pack'
                Solution = $config.SolutionName
                ExitCode = $packExit
                Status   = $packStatus
                Details  = $packDetails
            })
            if ($packStatus -eq 'Fail') {
                foreach ($line in ($packOut | Select-Object -Last 25)) { Write-Host "  [Pack] $line" }
            }

            # 3. Optional Solution Checker
            if ($packStatus -eq 'Pass' -and $RunSolutionChecker) {
                New-Item -ItemType Directory -Path $checkerDir -Force | Out-Null
                $checkArgs = [System.Collections.Generic.List[string]]::new()
                $checkArgs.Add('solution')
                $checkArgs.Add('check')
                $checkArgs.Add('--path')
                $checkArgs.Add($zipPath)
                $checkArgs.Add('--outputDirectory')
                $checkArgs.Add($checkerDir)
                if (-not [string]::IsNullOrWhiteSpace($config.DataverseUrl)) {
                    $checkArgs.Add('--environment')
                    $checkArgs.Add($config.DataverseUrl)
                }

                Write-Host "Running pac solution check for '$($config.SolutionName)'..."
                $checkOut = @(& $config.PacExe @checkArgs 2>&1 | ForEach-Object { "$_" })
                $checkExit = $LASTEXITCODE
                $checkStatus = if ($checkExit -eq 0) { 'Pass' } else { 'Fail' }
                $results.Add([pscustomobject]@{
                    Step     = 'SolutionChecker'
                    Solution = $config.SolutionName
                    ExitCode = $checkExit
                    Status   = $checkStatus
                    Details  = if ($checkStatus -eq 'Pass') { 'Solution Checker completed cleanly' } else { 'Solution Checker failed' }
                })
                if ($checkStatus -eq 'Fail') {
                    foreach ($line in ($checkOut | Select-Object -Last 25)) { Write-Host "  [SolutionChecker] $line" }
                }
            }

            # 4. Optional Deploy (pac solution import)
            $hasPriorFailure = @($results | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0
            if (-not $hasPriorFailure -and $Deploy) {
                $importArgs = @(
                    'solution', 'import',
                    '--path', $zipPath,
                    '--environment', $config.DataverseUrl,
                    '--activate-plugins'
                )
                Write-Host "Importing '$($config.SolutionName)' into Dataverse..."
                $importOut = @(& $config.PacExe @importArgs 2>&1 | ForEach-Object { "$_" })
                $importExit = $LASTEXITCODE
                $importStatus = if ($importExit -eq 0) { 'Pass' } else { 'Fail' }
                $results.Add([pscustomobject]@{
                    Step     = 'Deploy'
                    Solution = $config.SolutionName
                    ExitCode = $importExit
                    Status   = $importStatus
                    Details  = if ($importStatus -eq 'Pass') { 'Imported with --activate-plugins' } else { 'pac solution import failed' }
                })
                if ($importStatus -eq 'Fail') {
                    foreach ($line in ($importOut | Select-Object -Last 25)) { Write-Host "  [Deploy] $line" }
                }
            }
        }
    } finally {
        if (Test-Path -LiteralPath $zipPath) {
            Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $checkerDir) {
            Remove-Item -LiteralPath $checkerDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

        foreach ($r in $results) { $allResults.Add($r) }
        if (@($results | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0) {
            break
        }
    }

    Write-Host ''
    ($allResults | Format-Table -Property Step, Solution, ExitCode, Status, Details -AutoSize | Out-String).TrimEnd() | Write-Host

    $hasFailures = @($allResults | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0
    if ($hasFailures) {
        exit 1
    }
    exit 0
}
