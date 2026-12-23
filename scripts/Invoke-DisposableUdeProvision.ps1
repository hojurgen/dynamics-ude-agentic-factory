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
.PARAMETER StateFile
  Optional path to the JSON provisioning state file for idempotent resume and profile/source validation.
  Defaults to '<TEMP>\ude-provision-state-<domain-slug>.json'.
.PARAMETER ForceReconfigure
  Allow overriding a recorded EnvironmentProfile / BaseEnvironmentId mismatch and re-running post-create initialization
  on an existing environment (cannot change EnvironmentType in place).
.PARAMETER AdoptExisting
  Explicitly adopt an existing Power Platform environment that has no matching Ready provisioning state record.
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
    [string]$StateFile = '',
    [switch]$ForceReconfigure,
    [switch]$AdoptExisting,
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
        [string]$BaseSelectionTier = 'None',
        [string]$Stage = '',
        [string]$StateFile = ''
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
        "UDE_BASE_SELECTION_TIER=$BaseSelectionTier",
        "UDE_PROVISION_STAGE=$Stage",
        "UDE_STATE_FILE=$StateFile"
    )
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $lines -Encoding UTF8
}

function Resolve-UniquePacEnvironmentByName {
    [CmdletBinding()]
    param(
        [object[]]$Environments = @(),
        [Parameter(Mandatory)][string]$DisplayName
    )

    $matched = @($Environments | Where-Object {
        $_ -and $_.DisplayName -and ($_.DisplayName.Equals($DisplayName, [System.StringComparison]::OrdinalIgnoreCase))
    })

    if ($matched.Count -eq 0) {
        return $null
    }

    if ($matched.Count -gt 1) {
        $ids = @($matched | ForEach-Object {
            if (-not [string]::IsNullOrWhiteSpace($_.EnvironmentId)) { $_.EnvironmentId } else { '<unknown-id>' }
        })
        throw "Ambiguous duplicate environment DisplayName '$DisplayName': found $($matched.Count) matching Power Platform environments (EnvironmentIds: $($ids -join ', ')). Disambiguate by removing/renaming duplicates or pass -EnvironmentId explicitly."
    }

    return $matched[0]
}

function Get-DefaultProvisionStateFilePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$DomainSlug
    )

    $tempDir = if (-not [string]::IsNullOrWhiteSpace($env:TEMP)) {
        $env:TEMP
    } else {
        [System.IO.Path]::GetTempPath()
    }
    return Join-Path $tempDir "ude-provision-state-$DomainSlug.json"
}

function New-ProvisionStateRecord {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Plan,
        [ValidateSet('Pending', 'Created', 'Copied', 'SolutionsImported', 'RuntimeConfigured', 'Ready')]
        [string]$Stage = 'Pending',
        [string]$EnvironmentId = '',
        [string]$DataverseUrl = '',
        [string]$LastError = $null
    )

    return [pscustomobject]@{
        ReleaseBranch              = $Plan.ReleaseBranch
        DisplayName                = $Plan.DisplayName
        DomainSlug                 = $Plan.DomainSlug
        EnvironmentId              = if ([string]::IsNullOrWhiteSpace($EnvironmentId)) { $null } else { $EnvironmentId.Trim() }
        DataverseUrl               = if ([string]::IsNullOrWhiteSpace($DataverseUrl)) { $null } else { $DataverseUrl.Trim() }
        EnvironmentProfile         = $Plan.EnvironmentProfile
        EnvironmentType            = $Plan.EnvironmentType
        Mode                       = $Plan.Mode
        EffectiveBaseEnvironmentId = $Plan.EffectiveBaseEnvironmentId
        CopyType                   = $Plan.CopyType
        Stage                      = $Stage
        UpdatedAtUtc               = (Get-Date).ToUniversalTime().ToString('o')
        LastError                  = $LastError
    }
}

function Get-ProvisionState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StateFile
    )

    if ([string]::IsNullOrWhiteSpace($StateFile) -or (-not (Test-Path -LiteralPath $StateFile -PathType Leaf))) {
        return $null
    }

    $raw = Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $null
    }

    try {
        return ($raw | ConvertFrom-Json)
    } catch {
        throw "Failed to parse provisioning state file '$StateFile': $($_.Exception.Message)"
    }
}

function Save-ProvisionState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StateFile,
        [Parameter(Mandatory)][object]$State
    )

    if ([string]::IsNullOrWhiteSpace($StateFile)) {
        throw 'StateFile path must not be empty.'
    }

    $parentDir = Split-Path -Path $StateFile -Parent
    if (-not [string]::IsNullOrWhiteSpace($parentDir) -and (-not (Test-Path -LiteralPath $parentDir -PathType Container))) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }

    $record = [ordered]@{
        ReleaseBranch              = $State.ReleaseBranch
        DisplayName                = $State.DisplayName
        DomainSlug                 = $State.DomainSlug
        EnvironmentId              = $State.EnvironmentId
        DataverseUrl               = $State.DataverseUrl
        EnvironmentProfile         = $State.EnvironmentProfile
        EnvironmentType            = $State.EnvironmentType
        Mode                       = $State.Mode
        EffectiveBaseEnvironmentId = $State.EffectiveBaseEnvironmentId
        CopyType                   = $State.CopyType
        Stage                      = $State.Stage
        UpdatedAtUtc               = (Get-Date).ToUniversalTime().ToString('o')
        LastError                  = $State.LastError
    }

    $json = $record | ConvertTo-Json -Depth 5
    Set-Content -LiteralPath $StateFile -Value $json -Encoding UTF8
    return [pscustomobject]$record
}

function Resolve-ExistingEnvironmentReuseAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Plan,
        [object[]]$MatchingEnvironments = @(),
        [object]$State = $null,
        [switch]$ForceReconfigure,
        [switch]$AdoptExisting
    )

    $existing = Resolve-UniquePacEnvironmentByName -Environments $MatchingEnvironments -DisplayName $Plan.DisplayName
    if (-not $existing) {
        return [pscustomobject]@{
            Action      = 'CreateNew'
            NextStage   = 'Create'
            Environment = $null
            Reason      = "No existing environment named '$($Plan.DisplayName)' was found."
        }
    }

    # Validate live environment Type matches requested EnvironmentType (cannot be converted in place)
    $existingTypeProp = $existing.PSObject.Properties['Type']
    $existingType = if ($existingTypeProp -and $null -ne $existingTypeProp.Value) { "$($existingTypeProp.Value)".Trim() } else { '' }
    if (-not [string]::IsNullOrWhiteSpace($existingType) -and
        (-not $existingType.Equals($Plan.EnvironmentType, [System.StringComparison]::OrdinalIgnoreCase))) {
        throw "Environment type mismatch for '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)): existing Type is '$existingType', but EnvironmentProfile '$($Plan.EnvironmentProfile)' requires Type '$($Plan.EnvironmentType)'. Tear down the existing environment or select a compatible -EnvironmentProfile."
    }

    $existingUrlProp = $existing.PSObject.Properties['EnvironmentUrl']
    $existingUrl = if ($existingUrlProp -and $null -ne $existingUrlProp.Value) { "$($existingUrlProp.Value)".Trim() } else { '' }

    $liveProvisioningState = ''
    foreach ($statePropName in @('State', 'ProvisioningState')) {
        $prop = $existing.PSObject.Properties[$statePropName]
        if ($prop -and -not [string]::IsNullOrWhiteSpace("$($prop.Value)")) {
            $liveProvisioningState = "$($prop.Value)".Trim()
            break
        }
    }
    $unhealthyStates = @('Failed', 'Preparing', 'Deleting', 'NotReady', 'Disabled')
    $isUnhealthyLiveState = $false
    if (-not [string]::IsNullOrWhiteSpace($liveProvisioningState)) {
        foreach ($bad in $unhealthyStates) {
            if ($liveProvisioningState.Equals($bad, [System.StringComparison]::OrdinalIgnoreCase)) {
                $isUnhealthyLiveState = $true
                break
            }
        }
    }

    $reconfigureNextStage = if ($Plan.Mode -eq 'CopyFromBase') { 'Copy' } else { 'ImportSolutions' }

    if ($null -eq $State) {
        if ($ForceReconfigure) {
            return [pscustomobject]@{
                Action      = 'ResumeFromStage'
                NextStage   = $reconfigureNextStage
                Environment = $existing
                Reason      = "Reconfiguring existing environment without prior state via -ForceReconfigure (starting at '$reconfigureNextStage')."
            }
        }

        if ($AdoptExisting) {
            if ([string]::IsNullOrWhiteSpace($existingUrl) -or $isUnhealthyLiveState) {
                throw "Cannot adopt existing environment '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)) as Ready: EnvironmentUrl is '$existingUrl' and live state is '$liveProvisioningState'."
            }
            return [pscustomobject]@{
                Action      = 'AdoptExisting'
                NextStage   = $null
                Environment = $existing
                Reason      = 'Explicitly adopting existing environment via -AdoptExisting.'
            }
        }

        throw "Environment '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)) already exists in Power Platform without a matching provisioning state record (it may have been created manually or interrupted before initialization finished). Refusing to silently assume it is Ready. Recovery: pass -AdoptExisting to adopt it as Ready, pass -ForceReconfigure to re-run '$($Plan.Mode)' initialization, or tear it down first."
    }

    # Verify state belongs to this environment if EnvironmentId was recorded
    $stateEnvIdProp = $State.PSObject.Properties['EnvironmentId']
    $stateEnvId = if ($stateEnvIdProp -and $null -ne $stateEnvIdProp.Value) { "$($stateEnvIdProp.Value)".Trim() } else { '' }
    if (-not [string]::IsNullOrWhiteSpace($stateEnvId) -and
        -not [string]::IsNullOrWhiteSpace($existing.EnvironmentId) -and
        (-not $stateEnvId.Equals($existing.EnvironmentId.Trim(), [System.StringComparison]::OrdinalIgnoreCase))) {
        if ($ForceReconfigure) {
            return [pscustomobject]@{
                Action      = 'ResumeFromStage'
                NextStage   = $reconfigureNextStage
                Environment = $existing
                Reason      = "State EnvironmentId '$stateEnvId' differed from live '$($existing.EnvironmentId)'; reconfiguring via -ForceReconfigure."
            }
        }
        if ($AdoptExisting) {
            if ([string]::IsNullOrWhiteSpace($existingUrl) -or $isUnhealthyLiveState) {
                throw "Cannot adopt existing environment '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)) as Ready: EnvironmentUrl is '$existingUrl' and live state is '$liveProvisioningState'."
            }
            return [pscustomobject]@{
                Action      = 'AdoptExisting'
                NextStage   = $null
                Environment = $existing
                Reason      = 'Explicitly adopting live environment with different EnvironmentId via -AdoptExisting.'
            }
        }
        throw "Provisioning state record references EnvironmentId '$stateEnvId', but live environment '$($existing.DisplayName)' has EnvironmentId '$($existing.EnvironmentId)'. Pass -AdoptExisting, -ForceReconfigure, or remove the stale state file."
    }

    # Validate recorded EnvironmentProfile matches requested Plan.EnvironmentProfile
    $stateProfileProp = $State.PSObject.Properties['EnvironmentProfile']
    $stateProfile = if ($stateProfileProp -and $null -ne $stateProfileProp.Value) { "$($stateProfileProp.Value)".Trim() } else { '' }
    if (-not [string]::IsNullOrWhiteSpace($stateProfile) -and
        (-not $stateProfile.Equals($Plan.EnvironmentProfile, [System.StringComparison]::OrdinalIgnoreCase)) -and
        (-not $ForceReconfigure)) {
        throw "EnvironmentProfile mismatch for '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)): recorded profile is '$stateProfile', but requested profile is '$($Plan.EnvironmentProfile)'. Pass -ForceReconfigure to override or tear down the existing environment."
    }

    # Validate recorded copy source / mode matches requested Plan (especially for CopyFromBase)
    $stateBaseProp = $State.PSObject.Properties['EffectiveBaseEnvironmentId']
    $stateBaseId = if ($stateBaseProp -and $null -ne $stateBaseProp.Value) { "$($stateBaseProp.Value)".Trim() } else { '' }
    $planBaseId = if (-not [string]::IsNullOrWhiteSpace($Plan.EffectiveBaseEnvironmentId)) { $Plan.EffectiveBaseEnvironmentId.Trim() } else { '' }

    $stateModeProp = $State.PSObject.Properties['Mode']
    $stateMode = if ($stateModeProp -and $null -ne $stateModeProp.Value) { "$($stateModeProp.Value)".Trim() } else { '' }

    if ($Plan.Mode -eq 'CopyFromBase') {
        $baseMismatch = $false
        if (-not [string]::IsNullOrWhiteSpace($stateBaseId)) {
            $baseMismatch = -not $stateBaseId.Equals($planBaseId, [System.StringComparison]::OrdinalIgnoreCase)
        } elseif (-not [string]::IsNullOrWhiteSpace($stateMode) -and
                  (-not $stateMode.Equals('CopyFromBase', [System.StringComparison]::OrdinalIgnoreCase))) {
            $baseMismatch = $true
        }

        if ($baseMismatch -and (-not $ForceReconfigure)) {
            $recordedBaseDisplay = if ($stateBaseId) { $stateBaseId } else { "(none; mode=$stateMode)" }
            throw "Base environment source mismatch for '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)): recorded EffectiveBaseEnvironmentId is '$recordedBaseDisplay', but requested CopyFromBase source is '$planBaseId'. Pass -ForceReconfigure to re-copy from the new base or tear down the existing environment."
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($stateMode) -and
              (-not $stateMode.Equals($Plan.Mode, [System.StringComparison]::OrdinalIgnoreCase)) -and
              (-not $ForceReconfigure)) {
        throw "Provisioning mode mismatch for '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)): recorded mode is '$stateMode', but requested mode is '$($Plan.Mode)'. Pass -ForceReconfigure to override or tear down the existing environment."
    }

    if ($ForceReconfigure) {
        return [pscustomobject]@{
            Action      = 'ResumeFromStage'
            NextStage   = $reconfigureNextStage
            Environment = $existing
            Reason      = "Forcing post-create reconfiguration starting at '$reconfigureNextStage' via -ForceReconfigure."
        }
    }

    $stateStageProp = $State.PSObject.Properties['Stage']
    $stage = if ($stateStageProp -and $null -ne $stateStageProp.Value) { "$($stateStageProp.Value)".Trim() } else { '' }

    if ($stage -eq 'Ready') {
        if ([string]::IsNullOrWhiteSpace($existingUrl)) {
            throw "Environment '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)) has state 'Ready' but no live EnvironmentUrl. Wait for provisioning to finish or pass -ForceReconfigure."
        }
        if ($isUnhealthyLiveState) {
            throw "Environment '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)) has state 'Ready' in the state record, but Power Platform reports live state '$liveProvisioningState'. Resolve or tear down the environment before retrying."
        }
        return [pscustomobject]@{
            Action      = 'ReuseReady'
            NextStage   = $null
            Environment = $existing
            Reason      = "Environment '$($existing.DisplayName)' matches plan and is Ready."
        }
    }

    $nextStage = $null
    if ($Plan.Mode -eq 'CopyFromBase') {
        switch ($stage) {
            'Pending'           { $nextStage = 'Copy' }
            'Created'           { $nextStage = 'Copy' }
            'Copied'            { $nextStage = 'Runtime' }
            'RuntimeConfigured' { $nextStage = 'Finalize' }
            default             { throw "Unsupported or unrecognized provisioning stage '$stage' for CopyFromBase on '$($existing.DisplayName)'." }
        }
    } else {
        switch ($stage) {
            'Pending'           { $nextStage = 'ImportSolutions' }
            'Created'           { $nextStage = 'ImportSolutions' }
            'SolutionsImported' { $nextStage = 'Finalize' }
            default             { throw "Unsupported or unrecognized provisioning stage '$stage' for CreateAndDeployMain on '$($existing.DisplayName)'." }
        }
    }

    return [pscustomobject]@{
        Action      = 'ResumeFromStage'
        NextStage   = $nextStage
        Environment = $existing
        Reason      = "Resuming incomplete provisioning from stage '$stage' -> '$nextStage'."
    }
}

function Resolve-UnpackedSolutionFolders {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string]$ConfigPath = ''
    )

    $effectiveConfigPath = if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
        Join-Path $RepoRoot 'factory.config.yaml'
    } else {
        $ConfigPath
    }

    $relativeRoot = Join-Path (Join-Path 'src' 'power-platform') 'solutions'
    if (Test-Path -LiteralPath $effectiveConfigPath -PathType Leaf) {
        $cfgRaw = Get-Content -LiteralPath $effectiveConfigPath -Raw -Encoding UTF8
        if ($cfgRaw -match '(?m)^\s*solutions_root:\s*["'']?([^#"''\r\n]+?)["'']?\s*(?:#.*)?$') {
            $configured = $Matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($configured)) {
                $relativeRoot = $configured -replace '[/\\]', [System.IO.Path]::DirectorySeparatorChar
            }
        }
    }

    $solutionsRoot = if ([System.IO.Path]::IsPathRooted($relativeRoot)) {
        $relativeRoot
    } else {
        Join-Path $RepoRoot $relativeRoot
    }

    if (-not (Test-Path -LiteralPath $solutionsRoot -PathType Container)) {
        return @()
    }

    $resolved = New-Object System.Collections.Generic.List[object]
    $solutionDirs = @(Get-ChildItem -LiteralPath $solutionsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
    foreach ($dir in $solutionDirs) {
        $srcFolder = Join-Path $dir.FullName 'src'
        $srcSolutionXml = Join-Path (Join-Path $srcFolder 'Other') 'Solution.xml'
        $rootSolutionXml = Join-Path (Join-Path $dir.FullName 'Other') 'Solution.xml'

        if (Test-Path -LiteralPath $srcSolutionXml -PathType Leaf) {
            $resolved.Add([pscustomobject]@{
                Name          = $dir.Name
                SolutionDir   = $dir.FullName
                PackFolder    = $srcFolder
                SolutionsRoot = $solutionsRoot
            })
        } elseif (Test-Path -LiteralPath $rootSolutionXml -PathType Leaf) {
            $resolved.Add([pscustomobject]@{
                Name          = $dir.Name
                SolutionDir   = $dir.FullName
                PackFolder    = $dir.FullName
                SolutionsRoot = $solutionsRoot
            })
        }
    }

    return $resolved.ToArray()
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

    $resolvedStateFile = if ([string]::IsNullOrWhiteSpace($StateFile)) {
        Get-DefaultProvisionStateFilePath -DomainSlug $plan.DomainSlug
    } else {
        $StateFile
    }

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
    Write-Host "  State file           : $resolvedStateFile"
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
            -BaseSelectionTier $plan.BaseSelectionTier `
            -Stage 'dry-run' `
            -StateFile $resolvedStateFile
        return $plan
    }

    if (-not (Get-Command 'pac' -ErrorAction SilentlyContinue)) {
        throw "'pac' CLI was not found on PATH. Install Power Platform CLI before running live provisioning."
    }

    $priorState = Get-ProvisionState -StateFile $resolvedStateFile
    $liveEnvironments = Get-PacEnvironments
    $reuse = Resolve-ExistingEnvironmentReuseAction `
        -Plan $plan `
        -MatchingEnvironments $liveEnvironments `
        -State $priorState `
        -ForceReconfigure:$ForceReconfigure `
        -AdoptExisting:$AdoptExisting

    if ($reuse.Action -eq 'ReuseReady') {
        $existing = $reuse.Environment
        Write-Host "Environment '$($plan.DisplayName)' already exists and is Ready (ID: $($existing.EnvironmentId)); reusing idempotently."
        Write-ProvisionGitHubOutputs `
            -EnvironmentName $existing.DisplayName `
            -EnvironmentId $existing.EnvironmentId `
            -DataverseUrl $existing.EnvironmentUrl `
            -Mode $plan.Mode `
            -EnvironmentProfile $plan.EnvironmentProfile `
            -BaseSelectionTier $plan.BaseSelectionTier `
            -Stage 'Ready' `
            -StateFile $resolvedStateFile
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
            Stage                      = 'Ready'
            StateFile                  = $resolvedStateFile
            AlreadyExisted             = $true
            Resumed                    = $false
            Created                    = $false
        }
    }

    if ($reuse.Action -eq 'AdoptExisting') {
        $existing = $reuse.Environment
        Write-Host "Adopting existing environment '$($existing.DisplayName)' (ID: $($existing.EnvironmentId)) as Ready via -AdoptExisting."
        $adoptedState = New-ProvisionStateRecord `
            -Plan $plan `
            -Stage 'Ready' `
            -EnvironmentId $existing.EnvironmentId `
            -DataverseUrl $existing.EnvironmentUrl
        $null = Save-ProvisionState -StateFile $resolvedStateFile -State $adoptedState

        Write-ProvisionGitHubOutputs `
            -EnvironmentName $existing.DisplayName `
            -EnvironmentId $existing.EnvironmentId `
            -DataverseUrl $existing.EnvironmentUrl `
            -Mode $plan.Mode `
            -EnvironmentProfile $plan.EnvironmentProfile `
            -BaseSelectionTier $plan.BaseSelectionTier `
            -Stage 'Ready' `
            -StateFile $resolvedStateFile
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
            Stage                      = 'Ready'
            StateFile                  = $resolvedStateFile
            AlreadyExisted             = $true
            Adopted                    = $true
            Resumed                    = $false
            Created                    = $false
        }
    }

    $currentState = $null
    $targetEnv = $null
    $wasCreated = $false
    $wasResumed = $false
    $nextStage = $reuse.NextStage

    try {
        if ($reuse.Action -eq 'CreateNew') {
            $currentState = Save-ProvisionState -StateFile $resolvedStateFile -State (
                New-ProvisionStateRecord -Plan $plan -Stage 'Pending'
            )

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

            $targetEnv = Resolve-UniquePacEnvironmentByName -Environments (Get-PacEnvironments) -DisplayName $plan.DisplayName
            if (-not $targetEnv -or [string]::IsNullOrWhiteSpace($targetEnv.EnvironmentId)) {
                throw "Created environment '$($plan.DisplayName)' could not be resolved via 'pac admin list --json'."
            }

            $wasCreated = $true
            $currentState = Save-ProvisionState -StateFile $resolvedStateFile -State (
                New-ProvisionStateRecord `
                    -Plan $plan `
                    -Stage 'Created' `
                    -EnvironmentId $targetEnv.EnvironmentId `
                    -DataverseUrl $targetEnv.EnvironmentUrl
            )
            $nextStage = if ($plan.Mode -eq 'CopyFromBase') { 'Copy' } else { 'ImportSolutions' }
        } else {
            $targetEnv = $reuse.Environment
            $wasResumed = $true
            $initialStage = if ($priorState -and -not [string]::IsNullOrWhiteSpace($priorState.Stage) -and $priorState.Stage -ne 'Ready') {
                $priorState.Stage
            } else {
                'Created'
            }
            $currentState = Save-ProvisionState -StateFile $resolvedStateFile -State (
                New-ProvisionStateRecord `
                    -Plan $plan `
                    -Stage $initialStage `
                    -EnvironmentId $targetEnv.EnvironmentId `
                    -DataverseUrl $targetEnv.EnvironmentUrl
            )
            Write-Host "Resuming disposable UDE '$($targetEnv.DisplayName)' (ID: $($targetEnv.EnvironmentId)) from stage '$nextStage' ($($reuse.Reason))"
        }

        if ($plan.Mode -eq 'CopyFromBase') {
            if ($nextStage -eq 'Copy') {
                Invoke-PacStep -Label 'pac admin copy' -Arguments @(
                    'admin', 'copy',
                    '--source-env', $plan.EffectiveBaseEnvironmentId,
                    '--target-env', $targetEnv.EnvironmentId,
                    '--name', $plan.DisplayName,
                    '--type', $plan.CopyType,
                    '--skip-audit-data'
                )
                $currentState = Save-ProvisionState -StateFile $resolvedStateFile -State (
                    New-ProvisionStateRecord `
                        -Plan $plan `
                        -Stage 'Copied' `
                        -EnvironmentId $targetEnv.EnvironmentId `
                        -DataverseUrl $targetEnv.EnvironmentUrl
                )
                $nextStage = 'Runtime'
            }

            if ($nextStage -eq 'Runtime') {
                Invoke-PacStep -Label 'pac admin set-runtime-state' -Arguments @(
                    'admin', 'set-runtime-state',
                    '--environment', $targetEnv.EnvironmentId,
                    '--runtime-state', $plan.PostCopyRuntimeState,
                    '--background-operations', $plan.PostCopyBackgroundOps
                )
                $currentState = Save-ProvisionState -StateFile $resolvedStateFile -State (
                    New-ProvisionStateRecord `
                        -Plan $plan `
                        -Stage 'RuntimeConfigured' `
                        -EnvironmentId $targetEnv.EnvironmentId `
                        -DataverseUrl $targetEnv.EnvironmentUrl
                )
                $nextStage = 'Finalize'
            }
        } else {
            if ($nextStage -eq 'ImportSolutions') {
                $repoRoot = Split-Path $PSScriptRoot -Parent
                $solutionTargets = @(Resolve-UnpackedSolutionFolders -RepoRoot $repoRoot)
                if ($solutionTargets.Count -gt 0) {
                    $packWorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ude-solutions-" + [guid]::NewGuid().ToString('N'))
                    New-Item -ItemType Directory -Path $packWorkDir -Force | Out-Null
                    try {
                        foreach ($sol in $solutionTargets) {
                            $zipPath = Join-Path $packWorkDir "$($sol.Name).zip"
                            Invoke-PacStep -Label "pac solution pack ($($sol.Name))" -Arguments @(
                                'solution', 'pack',
                                '--zipfile', $zipPath,
                                '--folder', $sol.PackFolder,
                                '--packagetype', 'Unmanaged'
                            )
                            Invoke-PacStep -Label "pac solution import ($($sol.Name))" -Arguments @(
                                'solution', 'import',
                                '--environment', $targetEnv.EnvironmentId,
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
                    Write-Host 'No unpacked Power Platform solutions (with Other\Solution.xml) found; skipping solution import.'
                }

                $currentState = Save-ProvisionState -StateFile $resolvedStateFile -State (
                    New-ProvisionStateRecord `
                        -Plan $plan `
                        -Stage 'SolutionsImported' `
                        -EnvironmentId $targetEnv.EnvironmentId `
                        -DataverseUrl $targetEnv.EnvironmentUrl
                )
                $nextStage = 'Finalize'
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

        $refreshed = Resolve-UniquePacEnvironmentByName -Environments (Get-PacEnvironments) -DisplayName $plan.DisplayName
        if ($refreshed -and -not [string]::IsNullOrWhiteSpace($refreshed.EnvironmentId)) {
            $targetEnv = $refreshed
        }

        $currentState = Save-ProvisionState -StateFile $resolvedStateFile -State (
            New-ProvisionStateRecord `
                -Plan $plan `
                -Stage 'Ready' `
                -EnvironmentId $targetEnv.EnvironmentId `
                -DataverseUrl $targetEnv.EnvironmentUrl `
                -LastError $null
        )
    } catch {
        $errMsg = $_.Exception.Message
        $failedStage = if ($currentState -and $currentState.Stage) { $currentState.Stage } else { 'Pending' }
        $failedEnvId = if ($targetEnv -and $targetEnv.EnvironmentId) { $targetEnv.EnvironmentId } elseif ($currentState) { $currentState.EnvironmentId } else { '' }
        $failedUrl = if ($targetEnv -and $targetEnv.EnvironmentUrl) { $targetEnv.EnvironmentUrl } elseif ($currentState) { $currentState.DataverseUrl } else { '' }

        $null = Save-ProvisionState -StateFile $resolvedStateFile -State (
            New-ProvisionStateRecord `
                -Plan $plan `
                -Stage $failedStage `
                -EnvironmentId $failedEnvId `
                -DataverseUrl $failedUrl `
                -LastError $errMsg
        )

        Write-ProvisionGitHubOutputs `
            -EnvironmentName $plan.DisplayName `
            -EnvironmentId $failedEnvId `
            -DataverseUrl $failedUrl `
            -Mode $plan.Mode `
            -EnvironmentProfile $plan.EnvironmentProfile `
            -BaseSelectionTier $plan.BaseSelectionTier `
            -Stage $failedStage `
            -StateFile $resolvedStateFile

        throw
    }

    Write-ProvisionGitHubOutputs `
        -EnvironmentName $targetEnv.DisplayName `
        -EnvironmentId $targetEnv.EnvironmentId `
        -DataverseUrl $targetEnv.EnvironmentUrl `
        -Mode $plan.Mode `
        -EnvironmentProfile $plan.EnvironmentProfile `
        -BaseSelectionTier $plan.BaseSelectionTier `
        -Stage 'Ready' `
        -StateFile $resolvedStateFile

    Write-Host "Disposable UDE ready:"
    Write-Host "  Name          : $($targetEnv.DisplayName)"
    Write-Host "  Profile       : $($plan.EnvironmentProfile)"
    Write-Host "  EnvironmentId : $($targetEnv.EnvironmentId)"
    Write-Host "  DataverseUrl  : $($targetEnv.EnvironmentUrl)"
    Write-Host "  Stage         : Ready"

    return [pscustomobject]@{
        Mode                       = $plan.Mode
        EnvironmentProfile         = $plan.EnvironmentProfile
        BaseSelectionTier          = $plan.BaseSelectionTier
        EffectiveBaseEnvironmentId = $plan.EffectiveBaseEnvironmentId
        SourceDataProfile          = $plan.SourceDataProfile
        CopyType                   = $plan.CopyType
        DisplayName                = $targetEnv.DisplayName
        DomainSlug                 = $plan.DomainSlug
        EnvironmentId              = $targetEnv.EnvironmentId
        DataverseUrl               = $targetEnv.EnvironmentUrl
        Stage                      = 'Ready'
        StateFile                  = $resolvedStateFile
        AlreadyExisted             = (-not $wasCreated)
        Resumed                    = $wasResumed
        Created                    = $wasCreated
    }
}
