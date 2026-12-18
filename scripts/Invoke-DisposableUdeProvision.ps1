<#
.SYNOPSIS
  Provisions a disposable Dynamics 365 F&O / Power Platform environment for a release/* branch.
.DESCRIPTION
  Automates disposable release environment provisioning using Microsoft Power Platform CLI (pac 2.13.1):
  - Deterministic, lowercase-safe environment naming and Dataverse domain slug derived from the release/* branch.
  - Supports three Environment Profiles:
    * FnoUde (default): Sandbox UDE with --templates and --enable-dev-tools (for F&O or Both releases).
    * DataverseSandbox: Standard Dataverse Sandbox without --templates or --enable-dev-tools (for
      Power Platform-only releases or tenants without F&O).
    * PowerPlatformDeveloper: Explicit solo / zero-capacity opt-in using --type Developer (single-user,
      2 GB storage cap; never allows CopyFromBase, always forces CreateAndDeployMain).
  - 3-Tier Base Environment Selection (Resolve-BaseEnvironmentSelection):
    * Tier 1 (ExplicitOverride): Explicit -BaseEnvironmentId override (if supplied and non-empty).
    * Tier 2 (WorkloadDefault): Workload-matched Golden Base (-BaseFnoEnvironmentId for FnoUde,
      -BasePpEnvironmentId for DataverseSandbox).
    * Tier 3 (None): Empty -> CreateAndDeployMain fallback.
  - Source data profile auto-resolution when -CopyType is omitted:
    * SyntheticGolden -> FullCopy
    * ProdLike -> MinimalCopy (truncates business/PII tables during copy)
  - Primary mode (CopyFromBase): creates the target Sandbox, copies the selected Base environment via
    `pac admin copy --skip-audit-data`, and brings the environment out of administration mode via
    `pac admin set-runtime-state --runtime-state Enabled --background-operations Disabled`
    (or Enabled when -EnableBackgroundOps is explicitly specified).
  - Fallback mode (CreateAndDeployMain): creates a fresh environment and packs/imports any unpacked
    solutions under src/power-platform/solutions/. For FnoUde, X++ compilation and deployment still
    require the local Windows UDE SDK or a self-hosted Windows runner per ADR 0004 (logged cleanly
    when xppc.exe is unavailable on ubuntu-latest).

  Microsoft Learn references:
  - pac admin CLI reference:
    https://learn.microsoft.com/power-platform/developer/cli/reference/admin
  - Copy scenarios & copy matrix (USE/Production -> UDE supported; UDE -> USE/Production not supported):
    https://learn.microsoft.com/power-platform/admin/unified-experience/tutorial-copy-lifecycle-services-environment-unified-environment#different-copy-or-restore-scenarios
  - Transactionless copy option (Copy-PowerAppEnvironment / REST API with
    ExecuteAdvancedCopyForFinanceAndOperations = $true, not yet exposed in pac admin copy 2.13.1):
    https://learn.microsoft.com/power-platform/admin/unified-experience/tutorial-perform-transactionless-copy
  - Power Apps Developer Plan FAQ (single-user / 2 GB storage cap, not for team testing):
    https://learn.microsoft.com/power-platform/developer/plan#faq
.PARAMETER ReleaseBranch
  Release branch name, e.g. 'release/R-2026-01'. Must start with 'release/'.
.PARAMETER Prefix
  Required disposable UDE name prefix (lowercase alphanumeric and hyphens). Defaults to 'ude-rel-'.
.PARAMETER Region
  Power Platform region for `pac admin create --region`. Defaults to 'switzerland'. Ignored when -MacroRegion is specified.
.PARAMETER MacroRegion
  Optional Power Platform macro-region for `pac admin create --macro-region` (e.g. 'eu-efta', 'emea', 'north-america'). Required on pac 2.13+ for tenants without M365 Advanced Data Residency (ADR) SKU when creating F&O UDEs.
.PARAMETER Template
  Dynamics 365 F&O application template for `pac admin create --templates` (used only when EnvironmentProfile is 'FnoUde'). Defaults to 'D365_FinOps_Finance'.
.PARAMETER EnvironmentProfile
  Target environment profile: 'FnoUde' (default), 'DataverseSandbox', or 'PowerPlatformDeveloper'.
.PARAMETER SourceDataProfile
  Source data profile used to auto-select CopyType when -CopyType is omitted: 'SyntheticGolden' (-> FullCopy) or 'ProdLike' (-> MinimalCopy). Defaults to 'SyntheticGolden'.
.PARAMETER BaseEnvironmentId
  Optional Tier 1 explicit override (or legacy fallback) Base environment ID for CopyFromBase mode.
.PARAMETER BaseFnoEnvironmentId
  Optional Tier 2 Golden Base Unified Sandbox Environment (USE) ID used when EnvironmentProfile is 'FnoUde'.
.PARAMETER BasePpEnvironmentId
  Optional Tier 2 Golden Base Dataverse Sandbox environment ID used when EnvironmentProfile is 'DataverseSandbox'.
.PARAMETER CopyType
  Optional copy type passed to `pac admin copy --type` ('FullCopy' or 'MinimalCopy'). When omitted/empty, auto-resolved from -SourceDataProfile.
.PARAMETER EnableBackgroundOps
  Leave background operations Enabled after environment copy. Default is off (background operations Disabled).
.PARAMETER DryRun
  Compute and output the planned environment name, domain slug, profile, tier, mode, and pac commands without calling Power Platform.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-DisposableUdeProvision.ps1 -ReleaseBranch release/R-2026-01 -DryRun
#>
[CmdletBinding()]
param(
    [string]$ReleaseBranch,
    [string]$Prefix = 'ude-rel-',
    [string]$Region = 'switzerland',
    [string]$MacroRegion = '',
    [string]$Template = 'D365_FinOps_Finance',
    [ValidateSet('FnoUde', 'DataverseSandbox', 'PowerPlatformDeveloper')]
    [string]$EnvironmentProfile = 'FnoUde',
    [ValidateSet('SyntheticGolden', 'ProdLike')]
    [string]$SourceDataProfile = 'SyntheticGolden',
    [string]$BaseEnvironmentId = '',
    [string]$BaseFnoEnvironmentId = '',
    [string]$BasePpEnvironmentId = '',
    [ValidateSet('', 'FullCopy', 'MinimalCopy')]
    [string]$CopyType = '',
    [switch]$EnableBackgroundOps,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function Get-ShortSha256Hex {
    param(
        [Parameter(Mandatory)][string]$InputText,
        [int]$Length = 4
    )

    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($InputText)
        $hash = $sha.ComputeHash($bytes)
        $hex = ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
        return $hex.Substring(0, [Math]::Min($Length, $hex.Length))
    } finally {
        $sha.Dispose()
    }
}

function ConvertTo-DisposableUdeName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [string]$Prefix = 'ude-rel-'
    )

    if ([string]::IsNullOrWhiteSpace($Prefix) -or ($Prefix -cnotmatch '^[a-z0-9-]+$')) {
        throw "Invalid Prefix '$Prefix'. Prefix must match '^[a-z0-9-]+$'."
    }

    if ([string]::IsNullOrWhiteSpace($ReleaseBranch) -or ($ReleaseBranch -cnotmatch '^release/.+')) {
        throw "Invalid ReleaseBranch '$ReleaseBranch'. Branch must start with 'release/'."
    }

    $rawSuffix = $ReleaseBranch.Substring('release/'.Length)
    $isStoryBranch = $false
    $parentSlug = ''
    $storySlug = ''

    if ($rawSuffix.Contains('/')) {
        $slashIdx = $rawSuffix.IndexOf('/')
        $rawParent = $rawSuffix.Substring(0, $slashIdx)
        $rawStory = $rawSuffix.Substring($slashIdx + 1)

        $parentSlug = [System.Text.RegularExpressions.Regex]::Replace($rawParent.ToLowerInvariant(), '[^a-z0-9]+', '-').Trim('-')
        $storySlug = [System.Text.RegularExpressions.Regex]::Replace($rawStory.ToLowerInvariant(), '[^a-z0-9]+', '-').Trim('-')
        if ([string]::IsNullOrWhiteSpace($parentSlug) -or [string]::IsNullOrWhiteSpace($storySlug)) {
            throw "ReleaseBranch '$ReleaseBranch' produced an empty sanitized slug."
        }
        $isStoryBranch = $true
        $slug = "$parentSlug-s-$storySlug"
    } else {
        $slug = $rawSuffix.ToLowerInvariant()
        $slug = [System.Text.RegularExpressions.Regex]::Replace($slug, '[^a-z0-9]+', '-')
        $slug = $slug.Trim('-')

        if ([string]::IsNullOrWhiteSpace($slug)) {
            throw "ReleaseBranch '$ReleaseBranch' produced an empty sanitized slug."
        }
        $parentSlug = $slug
    }

    $displayName = "$Prefix$slug"
    if ($displayName.Length -gt 64) {
        $displayName = $displayName.Substring(0, 64).TrimEnd('-')
    }

    $maxDomainLength = 28
    $domainSlug = "$Prefix$slug"
    if ($domainSlug.Length -gt $maxDomainLength) {
        $hashSuffix = Get-ShortSha256Hex -InputText $ReleaseBranch -Length 4
        $keepLength = $maxDomainLength - $hashSuffix.Length - 1
        if ($keepLength -lt $Prefix.Length) {
            throw "Prefix '$Prefix' is too long to fit within the $maxDomainLength-character Dataverse domain limit."
        }
        $truncated = $domainSlug.Substring(0, $keepLength).TrimEnd('-')
        $domainSlug = "$truncated-$hashSuffix"
    }
    $domainSlug = $domainSlug.TrimEnd('-')

    return [pscustomobject]@{
        ReleaseBranch = $ReleaseBranch
        Prefix        = $Prefix
        Slug          = $slug
        IsStoryBranch = $isStoryBranch
        ParentSlug    = $parentSlug
        StorySlug     = $storySlug
        ChildPrefix   = "$Prefix$parentSlug-s-"
        DisplayName   = $displayName
        DomainSlug    = $domainSlug
    }
}

function Resolve-BaseEnvironmentSelection {
    [CmdletBinding()]
    param(
        [ValidateSet('FnoUde', 'DataverseSandbox', 'PowerPlatformDeveloper')]
        [string]$EnvironmentProfile = 'FnoUde',
        [string]$BaseEnvironmentId = '',
        [string]$BaseFnoEnvironmentId = '',
        [string]$BasePpEnvironmentId = '',
        [ValidateSet('SyntheticGolden', 'ProdLike')]
        [string]$SourceDataProfile = 'SyntheticGolden',
        [ValidateSet('', 'FullCopy', 'MinimalCopy')]
        [string]$CopyType = ''
    )

    $effectiveCopyType = if (-not [string]::IsNullOrWhiteSpace($CopyType)) {
        $CopyType.Trim()
    } elseif ($SourceDataProfile -eq 'ProdLike') {
        'MinimalCopy'
    } else {
        'FullCopy'
    }

    if ($EnvironmentProfile -eq 'PowerPlatformDeveloper') {
        if (-not [string]::IsNullOrWhiteSpace($BaseEnvironmentId)) {
            throw "PowerPlatformDeveloper environments are single-user (2 GB storage cap) and do not support CopyFromBase ('pac admin copy') for team Release testing. Omit -BaseEnvironmentId to use CreateAndDeployMain, or choose DataverseSandbox / FnoUde instead. Reference: https://learn.microsoft.com/power-platform/developer/plan#faq"
        }

        return [pscustomobject]@{
            EnvironmentProfile         = $EnvironmentProfile
            Mode                       = 'CreateAndDeployMain'
            BaseSelectionTier          = 'None'
            EffectiveBaseEnvironmentId = $null
            SourceDataProfile          = $SourceDataProfile
            CopyType                   = $effectiveCopyType
            Warning                    = 'PowerPlatformDeveloper environments are single-user with a 2 GB storage cap and do not support CopyFromBase (pac admin copy) for team Release testing; forcing CreateAndDeployMain. See https://learn.microsoft.com/power-platform/developer/plan#faq'
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($BaseEnvironmentId)) {
        return [pscustomobject]@{
            EnvironmentProfile         = $EnvironmentProfile
            Mode                       = 'CopyFromBase'
            BaseSelectionTier          = 'ExplicitOverride'
            EffectiveBaseEnvironmentId = $BaseEnvironmentId.Trim()
            SourceDataProfile          = $SourceDataProfile
            CopyType                   = $effectiveCopyType
            Warning                    = $null
        }
    }

    $workloadBaseId = if ($EnvironmentProfile -eq 'FnoUde') {
        $BaseFnoEnvironmentId
    } elseif ($EnvironmentProfile -eq 'DataverseSandbox') {
        $BasePpEnvironmentId
    } else {
        ''
    }

    if (-not [string]::IsNullOrWhiteSpace($workloadBaseId)) {
        return [pscustomobject]@{
            EnvironmentProfile         = $EnvironmentProfile
            Mode                       = 'CopyFromBase'
            BaseSelectionTier          = 'WorkloadDefault'
            EffectiveBaseEnvironmentId = $workloadBaseId.Trim()
            SourceDataProfile          = $SourceDataProfile
            CopyType                   = $effectiveCopyType
            Warning                    = $null
        }
    }

    return [pscustomobject]@{
        EnvironmentProfile         = $EnvironmentProfile
        Mode                       = 'CreateAndDeployMain'
        BaseSelectionTier          = 'None'
        EffectiveBaseEnvironmentId = $null
        SourceDataProfile          = $SourceDataProfile
        CopyType                   = $effectiveCopyType
        Warning                    = $null
    }
}

function Resolve-ProvisionPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [string]$Prefix = 'ude-rel-',
        [string]$Region = 'switzerland',
        [string]$MacroRegion = '',
        [string]$Template = 'D365_FinOps_Finance',
        [ValidateSet('FnoUde', 'DataverseSandbox', 'PowerPlatformDeveloper')]
        [string]$EnvironmentProfile = 'FnoUde',
        [ValidateSet('SyntheticGolden', 'ProdLike')]
        [string]$SourceDataProfile = 'SyntheticGolden',
        [string]$BaseEnvironmentId = '',
        [string]$BaseFnoEnvironmentId = '',
        [string]$BasePpEnvironmentId = '',
        [ValidateSet('', 'FullCopy', 'MinimalCopy')]
        [string]$CopyType = '',
        [switch]$EnableBackgroundOps
    )

    if ([string]::IsNullOrWhiteSpace($Region) -and [string]::IsNullOrWhiteSpace($MacroRegion)) {
        throw 'Region or MacroRegion must not be empty.'
    }
    $regionArgFlag = if (-not [string]::IsNullOrWhiteSpace($MacroRegion)) { '--macro-region' } else { '--region' }
    $regionArgValue = if (-not [string]::IsNullOrWhiteSpace($MacroRegion)) { $MacroRegion.Trim() } else { $Region.Trim() }
    if ($EnvironmentProfile -eq 'FnoUde' -and [string]::IsNullOrWhiteSpace($Template)) {
        throw 'Template must not be empty when EnvironmentProfile is FnoUde.'
    }

    $naming = ConvertTo-DisposableUdeName -ReleaseBranch $ReleaseBranch -Prefix $Prefix
    $selection = Resolve-BaseEnvironmentSelection `
        -EnvironmentProfile $EnvironmentProfile `
        -BaseEnvironmentId $BaseEnvironmentId `
        -BaseFnoEnvironmentId $BaseFnoEnvironmentId `
        -BasePpEnvironmentId $BasePpEnvironmentId `
        -SourceDataProfile $SourceDataProfile `
        -CopyType $CopyType

    $mode = $selection.Mode
    $effectiveBaseId = $selection.EffectiveBaseEnvironmentId
    $effectiveCopyType = $selection.CopyType
    $postCopyRuntimeState = 'Enabled'
    $postCopyBackgroundOps = if ($EnableBackgroundOps) { 'Enabled' } else { 'Disabled' }

    $environmentType = if ($EnvironmentProfile -eq 'PowerPlatformDeveloper') { 'Developer' } else { 'Sandbox' }
    $effectiveTemplate = if ($EnvironmentProfile -eq 'FnoUde') { $Template } else { $null }

    $commands = New-Object System.Collections.Generic.List[string]
    if ($EnvironmentProfile -eq 'FnoUde') {
        $commands.Add(
            "pac admin create --name `"$($naming.DisplayName)`" $regionArgFlag `"$regionArgValue`" --type Sandbox --templates `"$Template`" --domain `"$($naming.DomainSlug)`" --enable-dev-tools"
        )
    } elseif ($EnvironmentProfile -eq 'DataverseSandbox') {
        $commands.Add(
            "pac admin create --name `"$($naming.DisplayName)`" $regionArgFlag `"$regionArgValue`" --type Sandbox --domain `"$($naming.DomainSlug)`""
        )
    } else {
        $commands.Add(
            "pac admin create --name `"$($naming.DisplayName)`" $regionArgFlag `"$regionArgValue`" --type Developer --domain `"$($naming.DomainSlug)`""
        )
    }

    if ($mode -eq 'CopyFromBase') {
        $commands.Add(
            "pac admin copy --source-env `"$effectiveBaseId`" --target-env `"<target-environment-id>`" --name `"$($naming.DisplayName)`" --type $effectiveCopyType --skip-audit-data"
        )
        $commands.Add(
            "pac admin set-runtime-state --environment `"<target-environment-id>`" --runtime-state $postCopyRuntimeState --background-operations $postCopyBackgroundOps"
        )
    } else {
        $commands.Add(
            'pac solution pack --zipfile "<temp-zip>" --folder "<src/power-platform/solutions/<solution>>" --packagetype Unmanaged'
        )
        $commands.Add(
            'pac solution import --environment "<target-environment-id>" --path "<temp-zip>" --publish-changes'
        )
    }

    return [pscustomobject]@{
        Mode                       = $mode
        EnvironmentProfile         = $EnvironmentProfile
        EnvironmentType            = $environmentType
        ReleaseBranch              = $ReleaseBranch
        Prefix                     = $Prefix
        DisplayName                = $naming.DisplayName
        DomainSlug                 = $naming.DomainSlug
        Region                     = $Region
        MacroRegion                = $MacroRegion
        RegionArgFlag              = $regionArgFlag
        RegionArgValue             = $regionArgValue
        Template                   = $effectiveTemplate
        BaseSelectionTier          = $selection.BaseSelectionTier
        EffectiveBaseEnvironmentId = $effectiveBaseId
        BaseEnvironmentId          = $effectiveBaseId
        SourceDataProfile          = $selection.SourceDataProfile
        CopyType                   = $effectiveCopyType
        PostCopyRuntimeState       = $postCopyRuntimeState
        PostCopyBackgroundOps      = $postCopyBackgroundOps
        Warning                    = $selection.Warning
        Commands                   = @($commands)
    }
}

function Write-ProvisionGitHubOutputs {
    param(
        [string]$EnvironmentName,
        [string]$EnvironmentId,
        [string]$DataverseUrl,
        [string]$Mode,
        [string]$EnvironmentProfile = 'FnoUde',
        [string]$BaseSelectionTier = 'None'
    )

    if ([string]::IsNullOrWhiteSpace($env:GITHUB_OUTPUT)) {
        return
    }

    $lines = @(
        "UDE_ENVIRONMENT_NAME=$EnvironmentName",
        "UDE_ENVIRONMENT_ID=$EnvironmentId",
        "UDE_DATAVERSE_URL=$DataverseUrl",
        "UDE_PROVISION_MODE=$Mode",
        "UDE_ENVIRONMENT_PROFILE=$EnvironmentProfile",
        "UDE_BASE_SELECTION_TIER=$BaseSelectionTier"
    )
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $lines -Encoding UTF8
}

function Get-PacEnvironments {
    $raw = @(& pac admin list --json 2>&1)
    if ($LASTEXITCODE -ne 0) {
        $detail = ($raw | ForEach-Object { "$_" }) -join [Environment]::NewLine
        throw "pac admin list --json failed with exit code ${LASTEXITCODE}: $detail"
    }

    $jsonText = ($raw | ForEach-Object { "$_" }) -join [Environment]::NewLine
    if ([string]::IsNullOrWhiteSpace($jsonText)) {
        return @()
    }

    $parsed = $jsonText | ConvertFrom-Json
    return @($parsed)
}

function Invoke-PacStep {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][string[]]$Arguments
    )

    Write-Host "Running: pac $($Arguments -join ' ')"
    & pac @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Label failed with exit code $LASTEXITCODE."
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ([string]::IsNullOrWhiteSpace($ReleaseBranch)) {
        throw 'Parameter -ReleaseBranch is required (expected format: release/<name>).'
    }

    $plan = Resolve-ProvisionPlan `
        -ReleaseBranch $ReleaseBranch `
        -Prefix $Prefix `
        -Region $Region `
        -MacroRegion $MacroRegion `
        -Template $Template `
        -EnvironmentProfile $EnvironmentProfile `
        -SourceDataProfile $SourceDataProfile `
        -BaseEnvironmentId $BaseEnvironmentId `
        -BaseFnoEnvironmentId $BaseFnoEnvironmentId `
        -BasePpEnvironmentId $BasePpEnvironmentId `
        -CopyType $CopyType `
        -EnableBackgroundOps:$EnableBackgroundOps

    $templateDisplay = if ($plan.Template) { $plan.Template } else { '(none)' }
    $effectiveBaseDisplay = if ($plan.EffectiveBaseEnvironmentId) { $plan.EffectiveBaseEnvironmentId } else { '(none)' }

    Write-Host "Disposable UDE Provision Plan"
    Write-Host "  Release branch       : $($plan.ReleaseBranch)"
    Write-Host "  Environment profile  : $($plan.EnvironmentProfile) (type=$($plan.EnvironmentType))"
    Write-Host "  Mode                 : $($plan.Mode)"
    Write-Host "  Base selection tier  : $($plan.BaseSelectionTier)"
    Write-Host "  Effective base ID    : $effectiveBaseDisplay"
    Write-Host "  Source data profile  : $($plan.SourceDataProfile)"
    Write-Host "  Copy type            : $($plan.CopyType)"
    Write-Host "  Environment name     : $($plan.DisplayName)"
    Write-Host "  Domain slug          : $($plan.DomainSlug)"
    Write-Host "  Region / Template    : $($plan.Region) / $templateDisplay"
    if ($plan.Warning) {
        Write-Warning $plan.Warning
    }
    if ($plan.Mode -eq 'CopyFromBase') {
        Write-Host "  Copy options         : $($plan.CopyType) (--skip-audit-data)"
        Write-Host "  Post-copy runtime    : $($plan.PostCopyRuntimeState) (background-operations=$($plan.PostCopyBackgroundOps))"
        if ($plan.EnvironmentProfile -eq 'FnoUde') {
            Write-Host "  Note                 : For transactionless copy (ExecuteAdvancedCopyForFinanceAndOperations), see Learn Copy-PowerAppEnvironment docs."
        }
    }

    if ($DryRun) {
        Write-Host '  DryRun               : True (no Power Platform calls made)'
        Write-Host '  Planned commands:'
        foreach ($cmd in $plan.Commands) {
            Write-Host "    $cmd"
        }
        Write-ProvisionGitHubOutputs `
            -EnvironmentName $plan.DisplayName `
            -EnvironmentId 'dry-run' `
            -DataverseUrl '' `
            -Mode $plan.Mode `
            -EnvironmentProfile $plan.EnvironmentProfile `
            -BaseSelectionTier $plan.BaseSelectionTier
        return $plan
    }

    if (-not (Get-Command 'pac' -ErrorAction SilentlyContinue)) {
        throw "'pac' CLI was not found on PATH. Install Power Platform CLI before running live provisioning."
    }

    $existing = @(Get-PacEnvironments | Where-Object {
        $_.DisplayName -and ($_.DisplayName.Equals($plan.DisplayName, [System.StringComparison]::OrdinalIgnoreCase))
    }) | Select-Object -First 1

    if ($existing) {
        Write-Host "Environment '$($plan.DisplayName)' already exists (ID: $($existing.EnvironmentId)); reusing idempotently."
        Write-ProvisionGitHubOutputs `
            -EnvironmentName $existing.DisplayName `
            -EnvironmentId $existing.EnvironmentId `
            -DataverseUrl $existing.EnvironmentUrl `
            -Mode $plan.Mode `
            -EnvironmentProfile $plan.EnvironmentProfile `
            -BaseSelectionTier $plan.BaseSelectionTier
        return [pscustomobject]@{
            Mode                       = $plan.Mode
            EnvironmentProfile         = $plan.EnvironmentProfile
            BaseSelectionTier          = $plan.BaseSelectionTier
            EffectiveBaseEnvironmentId = $plan.EffectiveBaseEnvironmentId
            SourceDataProfile          = $plan.SourceDataProfile
            CopyType                   = $plan.CopyType
            DisplayName                = $existing.DisplayName
            DomainSlug                 = $plan.DomainSlug
            EnvironmentId              = $existing.EnvironmentId
            DataverseUrl               = $existing.EnvironmentUrl
            AlreadyExisted             = $true
            Created                    = $false
        }
    }

    $createArgs = @(
        'admin', 'create',
        '--name', $plan.DisplayName,
        $plan.RegionArgFlag, $plan.RegionArgValue,
        '--type', $plan.EnvironmentType
    )
    if ($plan.EnvironmentProfile -eq 'FnoUde') {
        $createArgs += @('--templates', $plan.Template)
    }
    $createArgs += @('--domain', $plan.DomainSlug)
    if ($plan.EnvironmentProfile -eq 'FnoUde') {
        $createArgs += '--enable-dev-tools'
    }

    Invoke-PacStep -Label 'pac admin create' -Arguments $createArgs

    $created = @(Get-PacEnvironments | Where-Object {
        $_.DisplayName -and ($_.DisplayName.Equals($plan.DisplayName, [System.StringComparison]::OrdinalIgnoreCase))
    }) | Select-Object -First 1

    if (-not $created -or [string]::IsNullOrWhiteSpace($created.EnvironmentId)) {
        throw "Created environment '$($plan.DisplayName)' could not be resolved via 'pac admin list --json'."
    }

    if ($plan.Mode -eq 'CopyFromBase') {
        Invoke-PacStep -Label 'pac admin copy' -Arguments @(
            'admin', 'copy',
            '--source-env', $plan.EffectiveBaseEnvironmentId,
            '--target-env', $created.EnvironmentId,
            '--name', $plan.DisplayName,
            '--type', $plan.CopyType,
            '--skip-audit-data'
        )

        Invoke-PacStep -Label 'pac admin set-runtime-state' -Arguments @(
            'admin', 'set-runtime-state',
            '--environment', $created.EnvironmentId,
            '--runtime-state', $plan.PostCopyRuntimeState,
            '--background-operations', $plan.PostCopyBackgroundOps
        )
    } else {
        $repoRoot = Split-Path $PSScriptRoot -Parent
        $solutionsRoot = Join-Path $repoRoot 'src\power-platform\solutions'
        if (Test-Path -LiteralPath $solutionsRoot -PathType Container) {
            $solutionDirs = @(Get-ChildItem -LiteralPath $solutionsRoot -Directory -ErrorAction SilentlyContinue)
            if ($solutionDirs.Count -gt 0) {
                $packWorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ude-solutions-" + [guid]::NewGuid().ToString('N'))
                New-Item -ItemType Directory -Path $packWorkDir -Force | Out-Null
                try {
                    foreach ($dir in $solutionDirs) {
                        $zipPath = Join-Path $packWorkDir "$($dir.Name).zip"
                        Invoke-PacStep -Label "pac solution pack ($($dir.Name))" -Arguments @(
                            'solution', 'pack',
                            '--zipfile', $zipPath,
                            '--folder', $dir.FullName,
                            '--packagetype', 'Unmanaged'
                        )
                        Invoke-PacStep -Label "pac solution import ($($dir.Name))" -Arguments @(
                            'solution', 'import',
                            '--environment', $created.EnvironmentId,
                            '--path', $zipPath,
                            '--publish-changes'
                        )
                    }
                } finally {
                    if (Test-Path -LiteralPath $packWorkDir) {
                        Remove-Item -LiteralPath $packWorkDir -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
            } else {
                Write-Host "No unpacked solution folders found under '$solutionsRoot'; skipping solution import."
            }
        } else {
            Write-Host "No 'src/power-platform/solutions/' directory present; skipping Power Platform solution import."
        }

        if ($plan.EnvironmentProfile -eq 'FnoUde') {
            $xppcAvailable = $false
            if ($env:D365_REF_METADATA) {
                $xppcPath = Join-Path (Join-Path $env:D365_REF_METADATA 'bin') 'xppc.exe'
                $xppcAvailable = Test-Path -LiteralPath $xppcPath -PathType Leaf
            }
            if (-not $xppcAvailable) {
                Write-Host 'Notice: X++ compiler (xppc.exe) is not available on this runner. Per ADR 0004, X++ compilation and deployable package deployment require the local Windows UDE SDK or a self-hosted Windows runner.'
            }
        }
    }

    Write-ProvisionGitHubOutputs `
        -EnvironmentName $created.DisplayName `
        -EnvironmentId $created.EnvironmentId `
        -DataverseUrl $created.EnvironmentUrl `
        -Mode $plan.Mode `
        -EnvironmentProfile $plan.EnvironmentProfile `
        -BaseSelectionTier $plan.BaseSelectionTier

    Write-Host "Disposable UDE ready:"
    Write-Host "  Name          : $($created.DisplayName)"
    Write-Host "  Profile       : $($plan.EnvironmentProfile)"
    Write-Host "  EnvironmentId : $($created.EnvironmentId)"
    Write-Host "  DataverseUrl  : $($created.EnvironmentUrl)"

    return [pscustomobject]@{
        Mode                       = $plan.Mode
        EnvironmentProfile         = $plan.EnvironmentProfile
        BaseSelectionTier          = $plan.BaseSelectionTier
        EffectiveBaseEnvironmentId = $plan.EffectiveBaseEnvironmentId
        SourceDataProfile          = $plan.SourceDataProfile
        CopyType                   = $plan.CopyType
        DisplayName                = $created.DisplayName
        DomainSlug                 = $plan.DomainSlug
        EnvironmentId              = $created.EnvironmentId
        DataverseUrl               = $created.EnvironmentUrl
        AlreadyExisted             = $false
        Created                    = $true
    }
}
