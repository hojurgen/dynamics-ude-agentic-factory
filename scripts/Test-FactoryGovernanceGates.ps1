<#
.SYNOPSIS
  Deterministic static governance gates for the Dynamics 365 F&O and Power Platform software factory.
.DESCRIPTION
  Fast, pure-PowerShell governance verification designed to run locally and in GitHub Actions without
  requiring an X++ compiler (xppc/xppbp) or Playwright browser execution (honoring ADR 0001/0002/0004):
  - Test-ForbiddenArtifactPaths          : blocks .rnrproj, .sln, src/**/*.zip, .env.local, XppMetadata/,
                                           tests/playwright/.auth/, and committed docs/tdd/ or docs/specs/.
  - Test-XppExtensionNamingAndRules      : enforces _Extension naming on [ExtensionOf(...)] CoC classes and
                                           blocks <Customization>Allow</Customization> or standard model descriptors.
  - Test-SecretAndUrlHygiene             : scans src/ source files and .mcp.json / .vscode/mcp.json for hardcoded
                                           dynamics.com / sharepoint.com URLs, secrets/tokens, or non-zero
                                           tenant/environment GUIDs.
  - Test-PowerPlatformRoleLeastPrivilege : flags Global Delete/Write privileges on custom tables in Roles\*.xml.
  - Test-ShaBoundApprovalMarker          : validates SHA-bound approval comments or PR review commit_ids against HEAD.
  - Invoke-FactoryGovernanceGates        : orchestrates all gates and returns a structured summary (exit 0/1).
.PARAMETER WorkspaceRoot
  Repository root path. Defaults to the parent of scripts\.
.PARAMETER ChangedFiles
  Optional list of changed file paths (fast PR diff mode). When omitted, scans tracked/scoped repository files.
.PARAMETER HeadSha
  Current HEAD commit SHA for SHA-bound approval validation (auto-resolved from git when omitted).
.PARAMETER ApprovalComments
  Optional PR/issue comment bodies to inspect for `<!-- factory-approval: sha=... reviewer=... scope=... -->` markers.
.PARAMETER ReviewCommitIds
  Optional GitHub PR approved-review commit_id SHAs to check against HeadSha.
.PARAMETER ApprovalScope
  Filter approval markers by scope (`any`, `tdd`, `release`). Default: `any`.
.PARAMETER RequireApproval
  When set, a `Missing` SHA-bound approval fails the gate (note: `Stale` approvals always fail).
.PARAMETER FailOnRoleWarnings
  When set, promotes custom-table Global Write warnings in Roles\*.xml to blocking errors (Global Delete is always an error).
.PARAMETER Json
  Emit machine-readable JSON instead of the formatted console summary table.
.EXAMPLE
  pwsh -NoProfile -File scripts\Test-FactoryGovernanceGates.ps1
.EXAMPLE
  pwsh -NoProfile -File scripts\Test-FactoryGovernanceGates.ps1 -ChangedFiles @('src/xpp/Metadata/MyFactory/MyFactory/AxClass/CustTable_MYF_Extension.xml')
#>
[CmdletBinding()]
param(
    [string]$WorkspaceRoot = '',
    [string[]]$ChangedFiles = @(),
    [string]$ChangedFilesPath = '',
    [string]$HeadSha = '',
    [string[]]$ApprovalComments = @(),
    [string[]]$ReviewCommitIds = @(),
    [string]$ApprovalContextPath = '',
    [ValidateSet('any', 'tdd', 'release')]
    [string]$ApprovalScope = 'any',
    [switch]$RequireApproval,
    [switch]$FailOnRoleWarnings,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'

function ConvertTo-NormalizedRelPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PathValue,
        [Parameter(Mandatory)][string]$RepoRoot
    )

    $rootNorm = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    $trimmed = $PathValue.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) { return '' }

    $candidate = $trimmed.Replace('\', '/')
    $rootForward = $rootNorm.Replace('\', '/')
    if ($candidate.StartsWith($rootForward + '/', [System.StringComparison]::OrdinalIgnoreCase)) {
        $candidate = $candidate.Substring($rootForward.Length + 1)
    } elseif ([System.IO.Path]::IsPathRooted($trimmed)) {
        $fullNorm = [System.IO.Path]::GetFullPath($trimmed).Replace('\', '/')
        if ($fullNorm.StartsWith($rootForward + '/', [System.StringComparison]::OrdinalIgnoreCase)) {
            $candidate = $fullNorm.Substring($rootForward.Length + 1)
        } else {
            $candidate = $fullNorm
        }
    }

    while ($candidate.StartsWith('./')) {
        $candidate = $candidate.Substring(2)
    }
    return $candidate.TrimStart('/')
}

function Get-FactoryGovernanceConfig {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepoRoot)

    $xppMeta = 'src/xpp/Metadata'
    $solutionsRoot = 'src/power-platform/solutions'
    $prefix = 'myf'

    $cfgPath = Join-Path $RepoRoot 'factory.config.yaml'
    if (Test-Path -LiteralPath $cfgPath -PathType Leaf) {
        $section = ''
        foreach ($line in (Get-Content -LiteralPath $cfgPath)) {
            if ($line -match '^\s*#' -or [string]::IsNullOrWhiteSpace($line)) { continue }
            if ($line -match '^([A-Za-z0-9_]+):\s*(?:#.*)?$') {
                $section = $Matches[1].Trim()
                continue
            }
            if ($line -match '^\s+([A-Za-z0-9_]+):\s*(.+?)\s*$') {
                $key = $Matches[1].Trim()
                $rawVal = $Matches[2]
                $cleanVal = ($rawVal -replace '\s+#.*$', '').Trim().Trim('"', "'")
                if ([string]::IsNullOrWhiteSpace($cleanVal)) { continue }

                if ($section -eq 'xpp' -and $key -eq 'custom_metadata_path') {
                    $xppMeta = $cleanVal.Replace('\', '/').Trim('/')
                } elseif ($section -eq 'power_platform' -and $key -eq 'solutions_root') {
                    $solutionsRoot = $cleanVal.Replace('\', '/').Trim('/')
                } elseif ($section -eq 'power_platform' -and $key -eq 'prefix') {
                    $prefix = $cleanVal
                }
            }
        }
    }

    return [pscustomobject]@{
        XppCustomMetadataPath = $xppMeta
        SolutionsRoot         = $solutionsRoot
        Prefix                = $prefix
    }
}

function Get-ScopedRepositoryFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string[]]$ChangedFiles = @()
    )

    $root = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $list = [System.Collections.Generic.List[string]]::new()

    if ($ChangedFiles -and $ChangedFiles.Count -gt 0) {
        foreach ($item in $ChangedFiles) {
            if ([string]::IsNullOrWhiteSpace($item)) { continue }
            $rel = ConvertTo-NormalizedRelPath -PathValue $item -RepoRoot $root
            if (-not [string]::IsNullOrWhiteSpace($rel) -and $seen.Add($rel)) {
                $list.Add($rel)
            }
        }
        return @($list)
    }

    $usedGit = $false
    if (Test-Path -LiteralPath (Join-Path $root '.git')) {
        $gitCmd = Get-Command git -ErrorAction SilentlyContinue
        if ($gitCmd) {
            $tracked = & git -C $root ls-files 2>$null
            if ($LASTEXITCODE -eq 0) {
                $usedGit = $true
                foreach ($line in @($tracked)) {
                    if ([string]::IsNullOrWhiteSpace($line)) { continue }
                    $rel = $line.Trim().Replace('\', '/').TrimStart('/')
                    if ($seen.Add($rel)) { $list.Add($rel) }
                }
            }
        }
    }

    if (-not $usedGit) {
        $skipDirs = @('.git', 'node_modules')
        $stack = [System.Collections.Generic.Stack[string]]::new()
        $stack.Push($root)
        while ($stack.Count -gt 0) {
            $dir = $stack.Pop()
            foreach ($sub in (Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
                if ($skipDirs -contains $sub.Name) { continue }
                $stack.Push($sub.FullName)
            }
            foreach ($f in (Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)) {
                $rel = $f.FullName.Substring($root.Length).TrimStart('\', '/').Replace('\', '/')
                if ($seen.Add($rel)) { $list.Add($rel) }
            }
        }
    }

    return @($list)
}

function New-GovernanceFinding {
    param(
        [Parameter(Mandatory)][string]$Gate,
        [Parameter(Mandatory)][ValidateSet('Error', 'Warning')][string]$Severity,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Rule,
        [Parameter(Mandatory)][string]$Message
    )

    return [pscustomobject]@{
        Gate     = $Gate
        Severity = $Severity
        Path     = $Path
        Rule     = $Rule
        Message  = $Message
    }
}

function Test-ForbiddenArtifactPaths {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string[]]$Files = @()
    )

    $root = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    $scoped = if ($Files -and $Files.Count -gt 0) {
        @(Get-ScopedRepositoryFiles -RepoRoot $root -ChangedFiles $Files)
    } else {
        @(Get-ScopedRepositoryFiles -RepoRoot $root)
    }

    $rules = @(
        @{ Name = 'LegacyProjectFile';   Pattern = '\.(rnrproj|sln)$';                     Message = 'Forbidden legacy Visual Studio project/solution file (.rnrproj/.sln; ADR 0006 / Hard rule 5).' }
        @{ Name = 'PackedZipUnderSrc';   Pattern = '^src/.*\.zip$';                        Message = 'Forbidden packed .zip archive inside src/ (keep Dataverse solutions and packages unpacked).' }
        @{ Name = 'LocalEnvSecretFile';  Pattern = '(^|/)\.env(\.[^/]+)?\.local$';         Message = 'Forbidden local environment/secret file (.env.local).' }
        @{ Name = 'GeneratedXppMeta';    Pattern = '(^|/)XppMetadata(/|$)';                Message = 'Forbidden generated XppMetadata/ build artifact committed to repository.' }
        @{ Name = 'PlaywrightAuthState'; Pattern = '^tests/playwright/\.auth(/|$)';        Message = 'Forbidden Playwright authentication state under tests/playwright/.auth/.' }
        @{ Name = 'CommittedSpecOrTdd';  Pattern = '^docs/(tdd|specs)(/|$)';               Message = 'Forbidden point-in-time spec/TDD committed under docs/ (main stays evergreen per ADR 0007).' }
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    foreach ($rel in $scoped) {
        foreach ($r in $rules) {
            if ($rel -imatch $r.Pattern) {
                $findings.Add((New-GovernanceFinding `
                    -Gate 'ForbiddenArtifactPaths' `
                    -Severity 'Error' `
                    -Path $rel `
                    -Rule $r.Name `
                    -Message "$($r.Message) Path: $rel"))
            }
        }
    }

    $errors = @($findings | Where-Object { $_.Severity -eq 'Error' })
    $warnings = @($findings | Where-Object { $_.Severity -eq 'Warning' })
    $passed = ($errors.Count -eq 0)

    return [pscustomobject]@{
        Gate     = 'ForbiddenArtifactPaths'
        Passed   = $passed
        Status   = if ($passed) { 'Pass' } else { 'Fail' }
        Errors   = $errors
        Warnings = $warnings
        Findings = @($findings)
        Checked  = $scoped.Count
    }
}

function Test-XppExtensionNamingAndRules {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string[]]$Files = @(),
        [string]$CustomMetadataPath = ''
    )

    $root = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    $cfg = Get-FactoryGovernanceConfig -RepoRoot $root
    $metaRel = if (-not [string]::IsNullOrWhiteSpace($CustomMetadataPath)) {
        $CustomMetadataPath.Replace('\', '/').Trim('/')
    } else {
        $cfg.XppCustomMetadataPath
    }

    $scoped = if ($Files -and $Files.Count -gt 0) {
        @(Get-ScopedRepositoryFiles -RepoRoot $root -ChangedFiles $Files)
    } else {
        @(Get-ScopedRepositoryFiles -RepoRoot $root)
    }

    $standardModels = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($m in @(
        'ApplicationFoundation', 'ApplicationPlatform', 'ApplicationSuite', 'ApplicationCommon',
        'ApplicationWorkspaces', 'BankTypes', 'Calendar', 'CaseManagement', 'ContactPerson',
        'CreditManagement', 'Currency', 'Dimensions', 'Directory', 'ElectronicReporting',
        'ElectronicReportingCore', 'FiscalBooks', 'Foundation', 'GeneralLedger', 'Ledger',
        'PersonnelCore', 'PersonnelManagement', 'Project', 'Retail', 'SCM',
        'SourceDocumentation', 'SourceDocumentationTypes', 'Subledger', 'SystemAdministration',
        'Tax', 'TaxEngine', 'WarehouseManagement'
    )) {
        $null = $standardModels.Add($m)
    }

    $metaPrefix = "$metaRel/"
    $candidates = @($scoped | Where-Object {
        ($_ -ilike '*.xml') -and
        ($_ -inotmatch '(^|/)(XppMetadata|bin|obj)/') -and
        ($_.StartsWith($metaPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or ($_ -imatch '(^|/)Descriptor/[^/]+\.xml$'))
    })

    $findings = [System.Collections.Generic.List[object]]::new()
    $checked = 0

    foreach ($rel in $candidates) {
        $fullPath = Join-Path $root ($rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) { continue }
        $checked++

        $raw = [System.IO.File]::ReadAllText($fullPath)

        # 1. Chain of Command [ExtensionOf(...)] naming check on AxClass/*.xml
        if ($rel -imatch '(^|/)AxClass/[^/]+\.xml$' -and $raw -imatch '\[ExtensionOf\s*\(') {
            $fileBase = [System.IO.Path]::GetFileNameWithoutExtension($fullPath)
            if ($fileBase -notmatch '_Extension$') {
                $findings.Add((New-GovernanceFinding `
                    -Gate 'XppExtensionNamingAndRules' `
                    -Severity 'Error' `
                    -Path $rel `
                    -Rule 'CoCFilenameSuffix' `
                    -Message "CoC [ExtensionOf(...)] file '$fileBase.xml' must end with '_Extension' (required by xppc)."))
            }

            if ($raw -match '<Name>\s*([^<\s]+)\s*</Name>') {
                $xmlName = $Matches[1].Trim()
                if ($xmlName -notmatch '_Extension$') {
                    $findings.Add((New-GovernanceFinding `
                        -Gate 'XppExtensionNamingAndRules' `
                        -Severity 'Error' `
                        -Path $rel `
                        -Rule 'CoCXmlNameSuffix' `
                        -Message "CoC [ExtensionOf(...)] XML <Name>$xmlName</Name> must end with '_Extension'."))
                }
            }

            $declSource = $raw
            if ($raw -match '(?s)<Declaration><!\[CDATA\[(.*?)\]\]></Declaration>') {
                $declSource = $Matches[1]
            }
            $declNoComments = ($declSource -replace '(?s)/\*.*?\*/', '') -replace '(?m)//.*$', ''
            if ($declNoComments -match '(?m)\bclass\s+([A-Za-z_][A-Za-z0-9_]*)') {
                $className = $Matches[1].Trim()
                if ($className -notmatch '_Extension$') {
                    $findings.Add((New-GovernanceFinding `
                        -Gate 'XppExtensionNamingAndRules' `
                        -Severity 'Error' `
                        -Path $rel `
                        -Rule 'CoCClassNameSuffix' `
                        -Message "CoC [ExtensionOf(...)] class '$className' must end with '_Extension' (required by xppc)."))
                }
            }
        }

        # 2. Model descriptor checks: overlayering <Customization>Allow</Customization> and standard Microsoft models
        $isDescriptor = ($rel -imatch '(^|/)Descriptor/[^/]+\.xml$') -or ($raw -match '<AxModelInfo\b')
        if ($isDescriptor) {
            if ($raw -imatch '<Customization>\s*Allow\s*</Customization>') {
                $findings.Add((New-GovernanceFinding `
                    -Gate 'XppExtensionNamingAndRules' `
                    -Severity 'Error' `
                    -Path $rel `
                    -Rule 'OverlayeringForbidden' `
                    -Message "Model descriptor enables overlayering (<Customization>Allow</Customization>); use <Customization>DoNotAllow</Customization>."))
            }

            $descName = if ($raw -match '<Name>\s*([^<]+?)\s*</Name>') { $Matches[1].Trim() } else { [System.IO.Path]::GetFileNameWithoutExtension($fullPath) }
            $descModule = if ($raw -match '<ModelModule>\s*([^<]+?)\s*</ModelModule>') { $Matches[1].Trim() } else { '' }
            $descPublisher = if ($raw -match '<Publisher>\s*([^<]+?)\s*</Publisher>') { $Matches[1].Trim() } else { '' }
            $fileBaseName = [System.IO.Path]::GetFileNameWithoutExtension($fullPath)

            $isStdModel = $standardModels.Contains($descName) -or
                          $standardModels.Contains($fileBaseName) -or
                          (-not [string]::IsNullOrWhiteSpace($descModule) -and $standardModels.Contains($descModule)) -or
                          ($descPublisher -imatch '^Microsoft(\s+Corporation)?$')

            if ($isStdModel) {
                $findings.Add((New-GovernanceFinding `
                    -Gate 'XppExtensionNamingAndRules' `
                    -Severity 'Error' `
                    -Path $rel `
                    -Rule 'StandardModelDescriptorForbidden' `
                    -Message "Standard Microsoft model descriptor '$descName' (Publisher='$descPublisher') must never be modified or committed in custom metadata."))
            }
        }
    }

    $errors = @($findings | Where-Object { $_.Severity -eq 'Error' })
    $warnings = @($findings | Where-Object { $_.Severity -eq 'Warning' })
    $passed = ($errors.Count -eq 0)

    return [pscustomobject]@{
        Gate     = 'XppExtensionNamingAndRules'
        Passed   = $passed
        Status   = if ($passed) { 'Pass' } else { 'Fail' }
        Errors   = $errors
        Warnings = $warnings
        Findings = @($findings)
        Checked  = $checked
    }
}

function Test-SecretAndUrlHygiene {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string[]]$Files = @()
    )

    $root = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    $scoped = if ($Files -and $Files.Count -gt 0) {
        @(Get-ScopedRepositoryFiles -RepoRoot $root -ChangedFiles $Files)
    } else {
        @(Get-ScopedRepositoryFiles -RepoRoot $root)
    }

    $allowedExts = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($ext in @('.xml', '.json', '.xpp', '.txt', '.yaml', '.yml', '.ts', '.tsx', '.js', '.jsx', '.cs', '.ps1', '.psm1', '.config', '.env')) {
        $null = $allowedExts.Add($ext)
    }

    $targetFiles = @($scoped | Where-Object {
        $rel = $_
        if ($rel -ieq '.mcp.json' -or $rel -ieq '.vscode/mcp.json') {
            $true
        } elseif ($rel.StartsWith('src/', [System.StringComparison]::OrdinalIgnoreCase) -and $rel -inotmatch '(^|/)(XppMetadata|bin|obj)/') {
            $ext = [System.IO.Path]::GetExtension($rel)
            $allowedExts.Contains($ext)
        } else {
            $false
        }
    })

    $zeroGuid = '00000000-0000-0000-0000-000000000000'
    $guidPattern = '\b([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\b'
    $urlPattern = 'https?://[a-zA-Z0-9][a-zA-Z0-9.-]*\.(?:dynamics|sharepoint)\.com(?::\d+)?(?:/[^\s"''<>]*)?'

    # Labeled tenant / environment / subscription / app / connection GUIDs
    $labeledGuidPattern = '(?i)(?:tenant|environment|env|subscription|organization|org|directory|client|application|app|connection|entra|aad)[_\-\s]?(?:id|guid|key)?["'']?\s*(?:[:=]|>)\s*["''{]?([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})'

    $secretPatterns = @(
        @{ Name = 'GitHubToken';        Pattern = '\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b|\bgithub_pat_[A-Za-z0-9_]{20,}\b'; Description = 'GitHub personal access or OAuth token' }
        @{ Name = 'PrivateKeyMaterial'; Pattern = '-----BEGIN (?:RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----';                   Description = 'Private key material' }
        @{ Name = 'BearerToken';        Pattern = '(?i)\bBearer\s+[A-Za-z0-9\-_\.=]{20,}';                                     Description = 'Hardcoded Bearer token' }
        @{ Name = 'AzureKey';           Pattern = '(?i)\b(?:SharedAccessKey|AccountKey)\s*=\s*[A-Za-z0-9+/=]{16,}';            Description = 'Azure SharedAccessKey or AccountKey' }
        @{ Name = 'ClientSecret';       Pattern = '(?i)\b(?:client_secret|clientSecret|app_secret|appSecret|api_key|apiKey|access_token|accessToken|refresh_token|refreshToken)\b["'']?\s*(?:[:=]|>)\s*["'']?([A-Za-z0-9_\-\.~+/=]{8,})'; Description = 'Hardcoded client secret, API key, or token' }
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    $checked = 0

    foreach ($rel in $targetFiles) {
        $fullPath = Join-Path $root ($rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) { continue }
        $checked++

        $raw = [System.IO.File]::ReadAllText($fullPath)

        # Strip standard XML schema namespace URIs before scanning
        $sanitized = $raw -replace 'https?://(?:www\.w3\.org|schemas\.microsoft\.com|schemas\.xmlsoap\.org|learn\.microsoft\.com)/[^\s"''<>]*', ''

        # 1. Hardcoded Dynamics / SharePoint environment URLs
        foreach ($m in [regex]::Matches($sanitized, $urlPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
            $findings.Add((New-GovernanceFinding `
                -Gate 'SecretAndUrlHygiene' `
                -Severity 'Error' `
                -Path $rel `
                -Rule 'HardcodedEnvironmentUrl' `
                -Message "Hardcoded environment/tenant URL detected ('$($m.Value)'). Use Environment Variables or local .env.local instead."))
        }

        # 2. Client secrets / tokens / private keys
        foreach ($sp in $secretPatterns) {
            foreach ($m in [regex]::Matches($sanitized, $sp.Pattern)) {
                $capturedSecret = if ($m.Groups.Count -gt 1 -and $m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Value }
                if ($capturedSecret -match '^\$\{|^<|^\$env:|^YOUR_|^REPLACE_|^PLACEHOLDER|^EXAMPLE|^DUMMY$') { continue }
                $findings.Add((New-GovernanceFinding `
                    -Gate 'SecretAndUrlHygiene' `
                    -Severity 'Error' `
                    -Path $rel `
                    -Rule $sp.Name `
                    -Message "$($sp.Description) detected in '$rel'."))
                break
            }
        }

        # 3. Non-zero tenant / environment GUIDs
        $strictGuidFile = ($rel -ieq '.mcp.json') -or
                          ($rel -ieq '.vscode/mcp.json') -or
                          ($rel -imatch '(^|/)AxClass/[^/]+\.xml$') -or
                          ($rel -imatch '\.xpp$') -or
                          ($rel -imatch '(^|/)(environmentvariablevalues|environmentvariabledefinitions|connectionreferences)/')

        $reportedGuids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

        if ($strictGuidFile) {
            foreach ($m in [regex]::Matches($sanitized, $guidPattern)) {
                $g = $m.Groups[1].Value
                if ($g -ieq $zeroGuid) { continue }
                if ($reportedGuids.Add($g)) {
                    $findings.Add((New-GovernanceFinding `
                        -Gate 'SecretAndUrlHygiene' `
                        -Severity 'Error' `
                        -Path $rel `
                        -Rule 'NonZeroGuidLeak' `
                        -Message "Hardcoded non-zero GUID '$g' detected in '$rel' (use 00000000-0000-0000-0000-000000000000 or environment variables)."))
                }
            }
        } else {
            foreach ($m in [regex]::Matches($sanitized, $labeledGuidPattern)) {
                $g = $m.Groups[1].Value
                if ($g -ieq $zeroGuid) { continue }
                if ($reportedGuids.Add($g)) {
                    $findings.Add((New-GovernanceFinding `
                        -Gate 'SecretAndUrlHygiene' `
                        -Severity 'Error' `
                        -Path $rel `
                        -Rule 'NonZeroTenantOrEnvGuid' `
                        -Message "Hardcoded non-zero tenant/environment/connection GUID '$g' detected in '$rel'."))
                }
            }
        }
    }

    $errors = @($findings | Where-Object { $_.Severity -eq 'Error' })
    $warnings = @($findings | Where-Object { $_.Severity -eq 'Warning' })
    $passed = ($errors.Count -eq 0)

    return [pscustomobject]@{
        Gate     = 'SecretAndUrlHygiene'
        Passed   = $passed
        Status   = if ($passed) { 'Pass' } else { 'Fail' }
        Errors   = $errors
        Warnings = $warnings
        Findings = @($findings)
        Checked  = $checked
    }
}

function Test-PowerPlatformRoleLeastPrivilege {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string[]]$Files = @(),
        [string]$SolutionsRoot = '',
        [string]$Prefix = '',
        [switch]$FailOnRoleWarnings
    )

    $root = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    $cfg = Get-FactoryGovernanceConfig -RepoRoot $root
    $solRootRel = if (-not [string]::IsNullOrWhiteSpace($SolutionsRoot)) {
        $SolutionsRoot.Replace('\', '/').Trim('/')
    } else {
        $cfg.SolutionsRoot
    }
    $effPrefix = if (-not [string]::IsNullOrWhiteSpace($Prefix)) { $Prefix.Trim().TrimEnd('_') } else { $cfg.Prefix.Trim().TrimEnd('_') }

    $scoped = if ($Files -and $Files.Count -gt 0) {
        @(Get-ScopedRepositoryFiles -RepoRoot $root -ChangedFiles $Files)
    } else {
        @(Get-ScopedRepositoryFiles -RepoRoot $root)
    }

    $solPrefix = "$solRootRel/"
    $roleFiles = @($scoped | Where-Object {
        $_.StartsWith($solPrefix, [System.StringComparison]::OrdinalIgnoreCase) -and
        ($_ -imatch '(^|/)Roles/[^/]+\.xml$')
    })

    $privPattern = "^prv(Write|Delete)$([regex]::Escape($effPrefix))_"
    $findings = [System.Collections.Generic.List[object]]::new()
    $checked = 0

    foreach ($rel in $roleFiles) {
        $fullPath = Join-Path $root ($rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) { continue }
        $checked++

        $raw = [System.IO.File]::ReadAllText($fullPath)
        $roleName = [System.IO.Path]::GetFileNameWithoutExtension($fullPath)
        $privileges = [System.Collections.Generic.List[object]]::new()

        try {
            [xml]$xmlDoc = $raw
            if ($xmlDoc.Role -and $xmlDoc.Role.name) {
                $roleName = [string]$xmlDoc.Role.name
            }
            $nodes = $xmlDoc.SelectNodes('//RolePrivilege')
            if ($nodes) {
                foreach ($n in $nodes) {
                    $privileges.Add([pscustomobject]@{
                        Name  = [string]$n.GetAttribute('name')
                        Level = [string]$n.GetAttribute('level')
                    })
                }
            }
        } catch {
            foreach ($m in [regex]::Matches($raw, '<RolePrivilege\b[^>]*name="([^"]+)"[^>]*level="([^"]+)"', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                $privileges.Add([pscustomobject]@{
                    Name  = $m.Groups[1].Value
                    Level = $m.Groups[2].Value
                })
            }
        }

        foreach ($p in $privileges) {
            if ($p.Level -ine 'Global') { continue }
            if ($p.Name -imatch $privPattern) {
                $action = $Matches[1]
                $isDelete = ($action -ieq 'Delete')
                $severity = if ($isDelete -or $FailOnRoleWarnings) { 'Error' } else { 'Warning' }
                $ruleName = if ($isDelete) { 'GlobalDeleteOnCustomTable' } else { 'GlobalWriteOnCustomTable' }

                $findings.Add([pscustomobject]@{
                    Gate            = 'PowerPlatformRoleLeastPrivilege'
                    Severity        = $severity
                    Path            = $rel
                    RoleName        = $roleName
                    PrivilegeName   = $p.Name
                    PrivilegeAction = $action
                    Level           = $p.Level
                    Rule            = $ruleName
                    Message         = "Security role '$roleName' grants Global $action privilege '$($p.Name)' on custom table (prefix '${effPrefix}_'). Prefer Basic (User) or Local (Business Unit) least-privilege scope."
                })
            }
        }
    }

    $errors = @($findings | Where-Object { $_.Severity -eq 'Error' })
    $warnings = @($findings | Where-Object { $_.Severity -eq 'Warning' })
    $passed = ($errors.Count -eq 0)

    return [pscustomobject]@{
        Gate     = 'PowerPlatformRoleLeastPrivilege'
        Passed   = $passed
        Status   = if ($passed) { if ($warnings.Count -gt 0) { 'Warn' } else { 'Pass' } } else { 'Fail' }
        Errors   = $errors
        Warnings = $warnings
        Findings = @($findings)
        Checked  = $checked
    }
}

function Test-CommitShaMatch {
    param(
        [string]$Left,
        [string]$Right
    )

    if ([string]::IsNullOrWhiteSpace($Left) -or [string]::IsNullOrWhiteSpace($Right)) { return $false }
    $a = $Left.Trim().ToLowerInvariant()
    $b = $Right.Trim().ToLowerInvariant()
    if ($a -notmatch '^[0-9a-f]{7,40}$' -or $b -notmatch '^[0-9a-f]{7,40}$') { return $false }
    if ($a -eq $b) { return $true }
    $minLen = [Math]::Min($a.Length, $b.Length)
    return ($minLen -ge 7) -and ($a.Substring(0, $minLen) -eq $b.Substring(0, $minLen))
}

function Test-ShaBoundApprovalMarker {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$HeadSha,
        [string[]]$Comments = @(),
        [string[]]$ReviewCommitIds = @(),
        [ValidateSet('any', 'tdd', 'release')]
        [string]$Scope = 'any',
        [switch]$Required
    )

    $cleanHead = $HeadSha.Trim()
    if ($cleanHead -notmatch '^[0-9a-fA-F]{7,40}$') {
        throw "Invalid HeadSha '$HeadSha'. Expected a 7-40 character hexadecimal commit SHA."
    }

    $markers = [System.Collections.Generic.List[object]]::new()
    $markerRegex = '<!--\s*factory-approval:\s*(?<attrs>.*?)\s*-->'

    foreach ($body in @($Comments)) {
        if ([string]::IsNullOrWhiteSpace($body)) { continue }
        foreach ($m in [regex]::Matches($body, $markerRegex, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline)) {
            $attrs = $m.Groups['attrs'].Value
            $shaVal = if ($attrs -match '(?i)\bsha=([0-9a-f]{7,40})\b') { $Matches[1] } else { '' }
            $revVal = if ($attrs -match '(?i)\breviewer=([A-Za-z0-9._-]+)') { $Matches[1] } else { '' }
            $scopeVal = if ($attrs -match '(?i)\bscope=(tdd|release)\b') { $Matches[1].ToLowerInvariant() } else { '' }

            if ([string]::IsNullOrWhiteSpace($shaVal) -or [string]::IsNullOrWhiteSpace($scopeVal)) { continue }
            if ($Scope -ne 'any' -and $scopeVal -ne $Scope) { continue }

            $markers.Add([pscustomobject]@{
                Source   = 'CommentMarker'
                Sha      = $shaVal
                Reviewer = $revVal
                Scope    = $scopeVal
            })
        }
    }

    foreach ($rc in @($ReviewCommitIds)) {
        if ([string]::IsNullOrWhiteSpace($rc)) { continue }
        $trimmed = $rc.Trim()
        if ($trimmed -match '^[0-9a-fA-F]{7,40}$') {
            $markers.Add([pscustomobject]@{
                Source   = 'PullRequestReview'
                Sha      = $trimmed
                Reviewer = ''
                Scope    = if ($Scope -eq 'any') { 'release' } else { $Scope }
            })
        }
    }

    $findings = [System.Collections.Generic.List[object]]::new()
    $approvalStatus = 'Missing'
    $approvedSha = ''
    $reviewer = ''
    $matchedScope = $Scope

    if ($markers.Count -eq 0) {
        $approvalStatus = 'Missing'
        if ($Required) {
            $findings.Add((New-GovernanceFinding `
                -Gate 'ShaBoundApprovalMarker' `
                -Severity 'Error' `
                -Path 'HEAD' `
                -Rule 'ApprovalMarkerMissing' `
                -Message "No SHA-bound approval marker or approved review found for HEAD '$cleanHead' (scope=$Scope)."))
        }
    } else {
        $matching = @($markers | Where-Object { Test-CommitShaMatch -Left $_.Sha -Right $cleanHead })
        if ($matching.Count -gt 0) {
            $latestMatch = $matching[$matching.Count - 1]
            $approvalStatus = 'Valid'
            $approvedSha = $latestMatch.Sha
            $reviewer = $latestMatch.Reviewer
            $matchedScope = $latestMatch.Scope
        } else {
            $latest = $markers[$markers.Count - 1]
            $approvalStatus = 'Stale'
            $approvedSha = $latest.Sha
            $reviewer = $latest.Reviewer
            $matchedScope = $latest.Scope
            $findings.Add((New-GovernanceFinding `
                -Gate 'ShaBoundApprovalMarker' `
                -Severity 'Error' `
                -Path 'HEAD' `
                -Rule 'ApprovalMarkerStale' `
                -Message "Approval is stale: approved SHA '$approvedSha' does not match current HEAD '$cleanHead'. Re-approval required after new commits."))
        }
    }

    $errors = @($findings | Where-Object { $_.Severity -eq 'Error' })
    $warnings = @($findings | Where-Object { $_.Severity -eq 'Warning' })
    $passed = ($errors.Count -eq 0)

    return [pscustomobject]@{
        Gate           = 'ShaBoundApprovalMarker'
        ApprovalStatus = $approvalStatus
        Status         = $approvalStatus
        Passed         = $passed
        HeadSha        = $cleanHead
        ApprovedSha    = $approvedSha
        Reviewer       = $reviewer
        Scope          = $matchedScope
        Markers        = @($markers)
        Errors         = $errors
        Warnings       = $warnings
        Findings       = @($findings)
        Checked        = $markers.Count
    }
}

function Invoke-FactoryGovernanceGates {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string[]]$ChangedFiles = @(),
        [string]$HeadSha = '',
        [string[]]$ApprovalComments = @(),
        [string[]]$ReviewCommitIds = @(),
        [ValidateSet('any', 'tdd', 'release')]
        [string]$ApprovalScope = 'any',
        [switch]$RequireApproval,
        [switch]$FailOnRoleWarnings
    )

    $root = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "RepoRoot does not exist: '$root'."
    }

    $scopedFiles = @(Get-ScopedRepositoryFiles -RepoRoot $root -ChangedFiles $ChangedFiles)
    $mode = if ($ChangedFiles -and $ChangedFiles.Count -gt 0) { 'ChangedFiles' } else { 'FullRepo' }

    $resolvedHeadSha = $HeadSha.Trim()
    if ([string]::IsNullOrWhiteSpace($resolvedHeadSha) -and (Test-Path -LiteralPath (Join-Path $root '.git'))) {
        $gitCmd = Get-Command git -ErrorAction SilentlyContinue
        if ($gitCmd) {
            $shaOut = & git -C $root rev-parse HEAD 2>$null
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($shaOut)) {
                $resolvedHeadSha = $shaOut.Trim()
            }
        }
    }

    $gateResults = [System.Collections.Generic.List[object]]::new()
    $gateResults.Add((Test-ForbiddenArtifactPaths -RepoRoot $root -Files $scopedFiles))
    $gateResults.Add((Test-XppExtensionNamingAndRules -RepoRoot $root -Files $scopedFiles))
    $gateResults.Add((Test-SecretAndUrlHygiene -RepoRoot $root -Files $scopedFiles))
    $gateResults.Add((Test-PowerPlatformRoleLeastPrivilege -RepoRoot $root -Files $scopedFiles -FailOnRoleWarnings:$FailOnRoleWarnings))

    if (-not [string]::IsNullOrWhiteSpace($resolvedHeadSha)) {
        $gateResults.Add((Test-ShaBoundApprovalMarker `
            -HeadSha $resolvedHeadSha `
            -Comments $ApprovalComments `
            -ReviewCommitIds $ReviewCommitIds `
            -Scope $ApprovalScope `
            -Required:$RequireApproval))
    } elseif ($RequireApproval -or $ApprovalComments.Count -gt 0 -or $ReviewCommitIds.Count -gt 0) {
        throw 'HeadSha is required to evaluate SHA-bound approval markers when git HEAD is unavailable.'
    }

    $allFindings = [System.Collections.Generic.List[object]]::new()
    $allErrors = [System.Collections.Generic.List[object]]::new()
    $allWarnings = [System.Collections.Generic.List[object]]::new()
    foreach ($g in $gateResults) {
        foreach ($f in @($g.Findings)) { $allFindings.Add($f) }
        foreach ($e in @($g.Errors))   { $allErrors.Add($e) }
        foreach ($w in @($g.Warnings)) { $allWarnings.Add($w) }
    }

    $overallPassed = ($allErrors.Count -eq 0) -and (@($gateResults | Where-Object { -not $_.Passed }).Count -eq 0)

    return [pscustomobject]@{
        RepoRoot     = $root
        Mode         = $mode
        ScopedFiles  = $scopedFiles.Count
        HeadSha      = $resolvedHeadSha
        Passed       = $overallPassed
        ExitCode     = if ($overallPassed) { 0 } else { 1 }
        ErrorCount   = $allErrors.Count
        WarningCount = $allWarnings.Count
        Gates        = @($gateResults)
        Findings     = @($allFindings)
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $resolvedRoot = if (-not [string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
        $WorkspaceRoot
    } else {
        Split-Path -Path $PSScriptRoot -Parent
    }

    $effectiveChanged = [System.Collections.Generic.List[string]]::new()
    foreach ($cf in @($ChangedFiles)) {
        if (-not [string]::IsNullOrWhiteSpace($cf)) { $effectiveChanged.Add($cf) }
    }
    if (-not [string]::IsNullOrWhiteSpace($ChangedFilesPath) -and (Test-Path -LiteralPath $ChangedFilesPath -PathType Leaf)) {
        foreach ($line in (Get-Content -LiteralPath $ChangedFilesPath)) {
            if (-not [string]::IsNullOrWhiteSpace($line)) { $effectiveChanged.Add($line.Trim()) }
        }
    }

    $effectiveComments = [System.Collections.Generic.List[string]]::new()
    foreach ($c in @($ApprovalComments)) {
        if (-not [string]::IsNullOrWhiteSpace($c)) { $effectiveComments.Add($c) }
    }
    $effectiveReviews = [System.Collections.Generic.List[string]]::new()
    foreach ($r in @($ReviewCommitIds)) {
        if (-not [string]::IsNullOrWhiteSpace($r)) { $effectiveReviews.Add($r) }
    }
    if (-not [string]::IsNullOrWhiteSpace($ApprovalContextPath) -and (Test-Path -LiteralPath $ApprovalContextPath -PathType Leaf)) {
        $ctx = Get-Content -LiteralPath $ApprovalContextPath -Raw | ConvertFrom-Json
        if ($ctx.comments) {
            foreach ($c in @($ctx.comments)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$c)) { $effectiveComments.Add([string]$c) }
            }
        }
        if ($ctx.reviewCommitIds) {
            foreach ($r in @($ctx.reviewCommitIds)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$r)) { $effectiveReviews.Add([string]$r) }
            }
        }
    }

    $summary = Invoke-FactoryGovernanceGates `
        -RepoRoot $resolvedRoot `
        -ChangedFiles @($effectiveChanged) `
        -HeadSha $HeadSha `
        -ApprovalComments @($effectiveComments) `
        -ReviewCommitIds @($effectiveReviews) `
        -ApprovalScope $ApprovalScope `
        -RequireApproval:$RequireApproval `
        -FailOnRoleWarnings:$FailOnRoleWarnings

    if ($Json) {
        $summary | ConvertTo-Json -Depth 8
    } else {
        Write-Host "Factory Governance Gates ($($summary.Mode) - $($summary.ScopedFiles) file(s) scoped)"
        $tableRows = @($summary.Gates | ForEach-Object {
            [pscustomobject]@{
                Gate     = $_.Gate
                Status   = $_.Status
                Checked  = $_.Checked
                Errors   = @($_.Errors).Count
                Warnings = @($_.Warnings).Count
            }
        })
        ($tableRows | Format-Table -AutoSize | Out-String).TrimEnd() | Write-Host

        if ($summary.Findings.Count -gt 0) {
            Write-Host ''
            Write-Host 'Findings:'
            foreach ($f in $summary.Findings) {
                Write-Host "  [$($f.Severity)] [$($f.Gate)/$($f.Rule)] $($f.Path): $($f.Message)"
            }
        }

        Write-Host ''
        $overallText = if ($summary.Passed) { 'PASS' } else { 'FAIL' }
        Write-Host "Overall: $overallText (Errors=$($summary.ErrorCount), Warnings=$($summary.WarningCount))"
    }

    exit $summary.ExitCode
}
