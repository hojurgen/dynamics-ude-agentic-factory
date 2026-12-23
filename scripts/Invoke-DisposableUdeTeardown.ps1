<#
.SYNOPSIS
  Safely tears down a disposable Dynamics 365 F&O Unified Developer Environment (UDE) for a release/* branch.
.DESCRIPTION
  Deletes a disposable release UDE via `pac admin delete --environment <id>` only after enforcing
  hard safety guardrails (`Assert-SafeToDeleteUde`):
  1. ReleaseBranch must start with 'release/'.
  2. Environment display name must start with the configured disposable prefix (default: 'ude-rel-').
  3. Environment type must be 'Sandbox' or 'Developer' (never 'Production', 'Default', 'Trial', or other types).
  4. EnvironmentId must NEVER be in -ProtectedEnvironmentIds (e.g. BASE_ENVIRONMENT_ID).

  Microsoft Learn reference:
  - pac admin delete: https://learn.microsoft.com/power-platform/developer/cli/reference/admin#pac-admin-delete
.PARAMETER ReleaseBranch
  Release branch name, e.g. 'release/R-2026-01'. Must start with 'release/'.
.PARAMETER EnvironmentId
  Optional explicit environment ID. Still validated against live display name, type, prefix, and ProtectedEnvironmentIds.
.PARAMETER EnvironmentIds
  Optional list of explicit environment IDs to include in best-effort teardown (each still validated by Assert-SafeToDeleteUde).
.PARAMETER StateFile
  Optional path to a provisioning state JSON file used to resolve EnvironmentId when -EnvironmentId is not passed.
.PARAMETER Prefix
  Required disposable UDE name prefix (lowercase alphanumeric and hyphens). Defaults to 'ude-rel-'.
.PARAMETER ProtectedEnvironmentIds
  List of environment IDs (such as BASE_ENVIRONMENT_ID) that are unconditionally blocked from deletion.
.PARAMETER CascadeChildren
  When set on a top-level Release branch (e.g. 'release/R-2026-01'), also deletes any still-alive child
  Story UDEs matching '<Prefix><release-slug>-s-*' after validating every candidate against Assert-SafeToDeleteUde.
  Uses best-effort execution so one failed delete does not abort remaining validated targets.
.PARAMETER SweepOrphans
  Audit or delete prefixed Sandbox/Developer disposable environments whose Release branch is no longer in
  -ActiveReleaseBranches and whose CreatedTime (when present) exceeds -MinAgeHours.
.PARAMETER ActiveReleaseBranches
  List of live 'release/*' branch names used by -SweepOrphans to identify non-orphaned environments.
.PARAMETER MinAgeHours
  Minimum age in hours before an environment with CreatedTime is eligible for -SweepOrphans. Defaults to 24.
.PARAMETER Environments
  Optional pre-fetched Power Platform environment objects (used for offline testing/auditing without calling pac).
.PARAMETER DryRun
  Validate all safety guardrails and print the planned `pac admin delete` command(s) without deleting in Power Platform.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-DisposableUdeTeardown.ps1 -ReleaseBranch release/R-2026-01 -CascadeChildren -DryRun
#>
[CmdletBinding()]
param(
    [string]$ReleaseBranch,
    [string]$EnvironmentId,
    [string[]]$EnvironmentIds = @(),
    [string]$StateFile = '',
    [string]$Prefix = 'ude-rel-',
    [string[]]$ProtectedEnvironmentIds = @(),
    [switch]$CascadeChildren,
    [switch]$SweepOrphans,
    [string[]]$ActiveReleaseBranches = @(),
    [double]$MinAgeHours = 24,
    [object[]]$Environments = $null,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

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

function Get-TeardownEnvironmentIdFromStateFile {
    [CmdletBinding()]
    param(
        [string]$StateFile,
        [string]$ReleaseBranch = ''
    )

    if ([string]::IsNullOrWhiteSpace($StateFile) -or (-not (Test-Path -LiteralPath $StateFile -PathType Leaf))) {
        return $null
    }

    $raw = Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $null
    }

    $parsed = $raw | ConvertFrom-Json
    if (-not $parsed) { return $null }

    $branchProp = $parsed.PSObject.Properties['ReleaseBranch']
    if (-not [string]::IsNullOrWhiteSpace($ReleaseBranch) -and $branchProp -and -not [string]::IsNullOrWhiteSpace("$($branchProp.Value)")) {
        if (-not "$($branchProp.Value)".Trim().Equals($ReleaseBranch.Trim(), [System.StringComparison]::OrdinalIgnoreCase)) {
            return $null
        }
    }

    $envIdProp = $parsed.PSObject.Properties['EnvironmentId']
    if ($envIdProp -and -not [string]::IsNullOrWhiteSpace("$($envIdProp.Value)")) {
        return "$($envIdProp.Value)".Trim()
    }

    return $null
}

function Get-ExpectedDisposableUdeName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [string]$Prefix = 'ude-rel-'
    )

    if ([string]::IsNullOrWhiteSpace($Prefix) -or ($Prefix -cnotmatch '^[a-z0-9-]+$')) {
        throw "Safety guardrail blocked teardown: Prefix '$Prefix' must match '^[a-z0-9-]+$'."
    }

    if ([string]::IsNullOrWhiteSpace($ReleaseBranch) -or ($ReleaseBranch -cnotmatch '^release/.+')) {
        throw "Safety guardrail blocked teardown: ReleaseBranch '$ReleaseBranch' must start with 'release/'."
    }

    $rawSuffix = $ReleaseBranch.Substring('release/'.Length)
    if ($rawSuffix.Contains('/')) {
        $slashIdx = $rawSuffix.IndexOf('/')
        $parentSlug = [System.Text.RegularExpressions.Regex]::Replace($rawSuffix.Substring(0, $slashIdx).ToLowerInvariant(), '[^a-z0-9]+', '-').Trim('-')
        $storySlug = [System.Text.RegularExpressions.Regex]::Replace($rawSuffix.Substring($slashIdx + 1).ToLowerInvariant(), '[^a-z0-9]+', '-').Trim('-')
        if ([string]::IsNullOrWhiteSpace($parentSlug) -or [string]::IsNullOrWhiteSpace($storySlug)) {
            throw "Safety guardrail blocked teardown: ReleaseBranch '$ReleaseBranch' produced an empty sanitized slug."
        }
        $slug = "$parentSlug-s-$storySlug"
    } else {
        $slug = $rawSuffix.ToLowerInvariant()
        $slug = [System.Text.RegularExpressions.Regex]::Replace($slug, '[^a-z0-9]+', '-')
        $slug = $slug.Trim('-')

        if ([string]::IsNullOrWhiteSpace($slug)) {
            throw "Safety guardrail blocked teardown: ReleaseBranch '$ReleaseBranch' produced an empty sanitized slug."
        }
    }

    $displayName = "$Prefix$slug"
    if ($displayName.Length -gt 64) {
        $displayName = $displayName.Substring(0, 64).TrimEnd('-')
    }

    return $displayName
}

function Get-StoryUdeChildPrefix {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [string]$Prefix = 'ude-rel-'
    )

    if ([string]::IsNullOrWhiteSpace($ReleaseBranch) -or ($ReleaseBranch -cnotmatch '^release/.+')) {
        throw "Safety guardrail blocked cascade teardown: ReleaseBranch '$ReleaseBranch' must start with 'release/'."
    }
    $rawSuffix = $ReleaseBranch.Substring('release/'.Length)
    if ($rawSuffix.Contains('/')) {
        throw "Safety guardrail blocked cascade teardown: -CascadeChildren is only valid for a top-level release/<ReleaseId> branch, not Story sub-branch '$ReleaseBranch'."
    }
    $parentName = Get-ExpectedDisposableUdeName -ReleaseBranch $ReleaseBranch -Prefix $Prefix
    return "$parentName-s-"
}

function Resolve-CascadeTeardownTargets {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [object[]]$Environments = @(),
        [string]$Prefix = 'ude-rel-',
        [string[]]$ProtectedEnvironmentIds = @(),
        [string[]]$AdditionalEnvironmentIds = @()
    )

    $parentName = Get-ExpectedDisposableUdeName -ReleaseBranch $ReleaseBranch -Prefix $Prefix
    $childPrefix = Get-StoryUdeChildPrefix -ReleaseBranch $ReleaseBranch -Prefix $Prefix

    $explicitIdSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($id in @($AdditionalEnvironmentIds)) {
        if (-not [string]::IsNullOrWhiteSpace($id)) {
            $null = $explicitIdSet.Add($id.Trim())
        }
    }

    $seenIds = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $prefixMatchedByName = @{}
    $matched = New-Object System.Collections.Generic.List[object]

    foreach ($envItem in @($Environments)) {
        if (-not $envItem -or [string]::IsNullOrWhiteSpace($envItem.DisplayName)) { continue }
        $dn = $envItem.DisplayName.Trim()
        $envId = if (-not [string]::IsNullOrWhiteSpace($envItem.EnvironmentId)) { $envItem.EnvironmentId.Trim() } else { '' }

        $isParent = $dn.Equals($parentName, [System.StringComparison]::OrdinalIgnoreCase)
        $isChild = (-not $isParent) -and $dn.StartsWith($childPrefix, [System.StringComparison]::OrdinalIgnoreCase) -and ($dn.Length -gt $childPrefix.Length)
        $isExplicit = (-not [string]::IsNullOrWhiteSpace($envId)) -and $explicitIdSet.Contains($envId)

        if ($isParent -or $isChild -or $isExplicit) {
            if (($isParent -or $isChild) -and (-not $isExplicit)) {
                $nameKey = $dn.ToLowerInvariant()
                if (-not $prefixMatchedByName.ContainsKey($nameKey)) {
                    $prefixMatchedByName[$nameKey] = New-Object System.Collections.Generic.List[object]
                }
                $prefixMatchedByName[$nameKey].Add($envItem)
            }

            if (-not [string]::IsNullOrWhiteSpace($envId)) {
                if (-not $seenIds.Add($envId)) {
                    continue
                }
            }

            $null = Assert-SafeToDeleteUde `
                -ReleaseBranch $ReleaseBranch `
                -EnvironmentName $dn `
                -EnvironmentType $envItem.Type `
                -EnvironmentId $envId `
                -Prefix $Prefix `
                -ProtectedEnvironmentIds $ProtectedEnvironmentIds

            $role = if ($isParent) { 'ReleaseUde' } elseif ($isChild) { 'StoryUde' } else { 'ExplicitId' }
            $matched.Add([pscustomobject]@{
                DisplayName   = $dn
                EnvironmentId = $envId
                Type          = $envItem.Type
                Role          = $role
            })
        }
    }

    # Reject ambiguous duplicate DisplayNames among name-matched targets unless explicitly disambiguated by ID
    foreach ($entry in $prefixMatchedByName.GetEnumerator()) {
        if ($entry.Value.Count -gt 1) {
            $sampleName = $entry.Value[0].DisplayName
            $null = Resolve-UniquePacEnvironmentByName -Environments $entry.Value.ToArray() -DisplayName $sampleName
        }
    }

    return $matched.ToArray()
}

function Resolve-OrphanedDisposableEnvironments {
    [CmdletBinding()]
    param(
        [object[]]$Environments = @(),
        [string[]]$ActiveReleaseBranches = @(),
        [string]$Prefix = 'ude-rel-',
        [string[]]$ProtectedEnvironmentIds = @(),
        [double]$MinAgeHours = 24,
        [datetime]$NowUtc = ([datetime]::UtcNow)
    )

    if ([string]::IsNullOrWhiteSpace($Prefix) -or ($Prefix -cnotmatch '^[a-z0-9-]+$')) {
        throw "Safety guardrail blocked orphan sweep: Prefix '$Prefix' must match '^[a-z0-9-]+$'."
    }
    if ($MinAgeHours -lt 0) {
        throw "MinAgeHours must be non-negative (got $MinAgeHours)."
    }

    $protectedSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($protectedId in @($ProtectedEnvironmentIds)) {
        if (-not [string]::IsNullOrWhiteSpace($protectedId)) {
            $null = $protectedSet.Add($protectedId.Trim())
        }
    }

    $activeNames = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $activeChildPrefixes = New-Object System.Collections.Generic.List[string]
    foreach ($branch in @($ActiveReleaseBranches)) {
        if ([string]::IsNullOrWhiteSpace($branch)) { continue }
        $trimmedBranch = $branch.Trim()
        if ($trimmedBranch -cnotmatch '^release/.+') { continue }

        $expected = Get-ExpectedDisposableUdeName -ReleaseBranch $trimmedBranch -Prefix $Prefix
        $null = $activeNames.Add($expected)

        $rawSuffix = $trimmedBranch.Substring('release/'.Length)
        if (-not $rawSuffix.Contains('/')) {
            $activeChildPrefixes.Add("$expected-s-")
        }
    }

    $allowedTypes = @('Sandbox', 'Developer')
    $nowUtcOffset = [datetimeoffset]::new([datetime]::SpecifyKind($NowUtc.ToUniversalTime(), [System.DateTimeKind]::Utc))
    $orphans = New-Object System.Collections.Generic.List[object]

    foreach ($envItem in @($Environments)) {
        if (-not $envItem -or [string]::IsNullOrWhiteSpace($envItem.DisplayName)) { continue }

        $dn = $envItem.DisplayName.Trim()
        if ((-not $dn.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)) -or ($dn.Length -le $Prefix.Length)) {
            continue
        }

        $typeProp = $envItem.PSObject.Properties['Type']
        $envType = if ($typeProp -and $null -ne $typeProp.Value) { "$($typeProp.Value)".Trim() } else { '' }
        $isAllowedType = $false
        foreach ($allowed in $allowedTypes) {
            if ($envType.Equals($allowed, [System.StringComparison]::OrdinalIgnoreCase)) {
                $isAllowedType = $true
                break
            }
        }
        if (-not $isAllowedType) {
            continue
        }

        $idProp = $envItem.PSObject.Properties['EnvironmentId']
        $envId = if ($idProp -and $null -ne $idProp.Value) { "$($idProp.Value)".Trim() } else { '' }
        if (-not [string]::IsNullOrWhiteSpace($envId) -and $protectedSet.Contains($envId)) {
            continue
        }

        if ($activeNames.Contains($dn)) {
            continue
        }

        $belongsToActiveRelease = $false
        foreach ($childPref in $activeChildPrefixes) {
            if ($dn.StartsWith($childPref, [System.StringComparison]::OrdinalIgnoreCase) -and ($dn.Length -gt $childPref.Length)) {
                $belongsToActiveRelease = $true
                break
            }
        }
        if ($belongsToActiveRelease) {
            continue
        }

        $createdRaw = $null
        $ageHours = $null
        $createdProp = $envItem.PSObject.Properties['CreatedTime']
        if ($createdProp -and $null -ne $createdProp.Value -and -not [string]::IsNullOrWhiteSpace("$($createdProp.Value)")) {
            $createdRaw = $createdProp.Value
            $parsedCreated = [datetimeoffset]::MinValue
            $parsedOk = $false
            if ($createdRaw -is [datetimeoffset]) {
                $parsedCreated = $createdRaw.ToUniversalTime()
                $parsedOk = $true
            } elseif ($createdRaw -is [datetime]) {
                $dt = if ($createdRaw.Kind -eq [System.DateTimeKind]::Unspecified) {
                    [datetime]::SpecifyKind($createdRaw, [System.DateTimeKind]::Utc)
                } else {
                    $createdRaw.ToUniversalTime()
                }
                $parsedCreated = [datetimeoffset]::new($dt)
                $parsedOk = $true
            } else {
                $parsedOk = [datetimeoffset]::TryParse(
                    "$createdRaw",
                    [System.Globalization.CultureInfo]::InvariantCulture,
                    [System.Globalization.DateTimeStyles]::AssumeUniversal -bor [System.Globalization.DateTimeStyles]::AdjustToUniversal,
                    [ref]$parsedCreated
                )
            }

            if ($parsedOk) {
                $ageHours = ($nowUtcOffset - $parsedCreated).TotalHours
                if ($ageHours -lt $MinAgeHours) {
                    continue
                }
                $ageHours = [Math]::Round($ageHours, 2)
            }
        }

        $orphans.Add([pscustomobject]@{
            DisplayName   = $dn
            EnvironmentId = $envId
            Type          = $envType
            CreatedTime   = $createdRaw
            AgeHours      = $ageHours
            Role          = 'OrphanUde'
        })
    }

    return $orphans.ToArray()
}

function Invoke-BestEffortTeardownTargets {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Targets,
        [Parameter(Mandatory)][scriptblock]$DeleteAction,
        [string]$ReleaseBranch = '',
        [string]$Prefix = 'ude-rel-',
        [string[]]$ProtectedEnvironmentIds = @()
    )

    $results = New-Object System.Collections.Generic.List[object]

    foreach ($t in @($Targets)) {
        if (-not $t) { continue }
        $targetRole = if ($t.PSObject.Properties['Role'] -and $t.Role) { $t.Role } else { 'ReleaseUde' }
        $effectiveBranch = if (-not [string]::IsNullOrWhiteSpace($ReleaseBranch)) {
            $ReleaseBranch
        } elseif (-not [string]::IsNullOrWhiteSpace($t.DisplayName) -and $t.DisplayName.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase) -and $t.DisplayName.Length -gt $Prefix.Length) {
            "release/$($t.DisplayName.Substring($Prefix.Length))"
        } else {
            'release/unknown'
        }

        try {
            $null = Assert-SafeToDeleteUde `
                -ReleaseBranch $effectiveBranch `
                -EnvironmentName $t.DisplayName `
                -EnvironmentType $t.Type `
                -EnvironmentId $t.EnvironmentId `
                -Prefix $Prefix `
                -ProtectedEnvironmentIds $ProtectedEnvironmentIds

            & $DeleteAction $t

            $results.Add([pscustomobject]@{
                DisplayName   = $t.DisplayName
                EnvironmentId = $t.EnvironmentId
                Role          = $targetRole
                Status        = 'deleted'
                Error         = $null
            })
        } catch {
            $results.Add([pscustomobject]@{
                DisplayName   = $t.DisplayName
                EnvironmentId = $t.EnvironmentId
                Role          = $targetRole
                Status        = 'failed'
                Error         = $_.Exception.Message
            })
        }
    }

    $allResults = $results.ToArray()
    $deleted = @($allResults | Where-Object { $_.Status -eq 'deleted' })
    $failed = @($allResults | Where-Object { $_.Status -eq 'failed' })
    $overallStatus = if ($failed.Count -eq 0) {
        'deleted'
    } elseif ($deleted.Count -gt 0) {
        'partial-failure'
    } else {
        'failed'
    }

    return [pscustomobject]@{
        Results      = $allResults
        Deleted      = $deleted
        Failed       = $failed
        DeletedCount = $deleted.Count
        FailedCount  = $failed.Count
        Status       = $overallStatus
    }
}

function Assert-SafeToDeleteUde {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [Parameter(Mandatory)][string]$EnvironmentName,
        [Parameter(Mandatory)][string]$EnvironmentType,
        [string]$EnvironmentId,
        [string]$Prefix = 'ude-rel-',
        [string[]]$ProtectedEnvironmentIds = @()
    )

    if ([string]::IsNullOrWhiteSpace($Prefix) -or ($Prefix -cnotmatch '^[a-z0-9-]+$')) {
        throw "Safety guardrail blocked teardown: Prefix '$Prefix' must match '^[a-z0-9-]+$'."
    }

    if ([string]::IsNullOrWhiteSpace($ReleaseBranch) -or ($ReleaseBranch -cnotmatch '^release/.+')) {
        throw "Safety guardrail blocked teardown: ReleaseBranch '$ReleaseBranch' must start with 'release/'."
    }

    if (
        [string]::IsNullOrWhiteSpace($EnvironmentName) -or
        (-not $EnvironmentName.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)) -or
        ($EnvironmentName.Length -le $Prefix.Length)
    ) {
        throw "Safety guardrail blocked teardown: Environment '$EnvironmentName' does not start with required disposable prefix '$Prefix'."
    }

    if ([string]::IsNullOrWhiteSpace($EnvironmentType)) {
        throw "Safety guardrail blocked teardown: Environment '$EnvironmentName' has an unknown or empty EnvironmentType."
    }

    $normalizedType = $EnvironmentType.Trim()
    $allowedTypes = @('Sandbox', 'Developer')
    $isAllowedType = $false
    foreach ($allowed in $allowedTypes) {
        if ($normalizedType.Equals($allowed, [System.StringComparison]::OrdinalIgnoreCase)) {
            $isAllowedType = $true
            break
        }
    }
    if (-not $isAllowedType) {
        throw "Safety guardrail blocked teardown: Environment '$EnvironmentName' has protected type '$normalizedType' (only prefixed Sandbox or Developer disposable environments can be deleted; Production, Default, Trial, and other types are blocked)."
    }

    if (-not [string]::IsNullOrWhiteSpace($EnvironmentId) -and $ProtectedEnvironmentIds) {
        $candidateId = $EnvironmentId.Trim()
        foreach ($protectedId in $ProtectedEnvironmentIds) {
            if (-not [string]::IsNullOrWhiteSpace($protectedId) -and
                $candidateId.Equals($protectedId.Trim(), [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Safety guardrail blocked teardown: Environment ID '$candidateId' is listed in ProtectedEnvironmentIds."
            }
        }
    }

    return $true
}

function Resolve-TeardownPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [string]$EnvironmentId,
        [string]$EnvironmentName,
        [string]$EnvironmentType = 'Sandbox',
        [string]$Prefix = 'ude-rel-',
        [string[]]$ProtectedEnvironmentIds = @(),
        [switch]$CascadeChildren
    )

    $expectedName = Get-ExpectedDisposableUdeName -ReleaseBranch $ReleaseBranch -Prefix $Prefix
    $targetName = if ([string]::IsNullOrWhiteSpace($EnvironmentName)) { $expectedName } else { $EnvironmentName }
    $childPrefix = if ($CascadeChildren) { Get-StoryUdeChildPrefix -ReleaseBranch $ReleaseBranch -Prefix $Prefix } else { $null }

    $null = Assert-SafeToDeleteUde `
        -ReleaseBranch $ReleaseBranch `
        -EnvironmentName $targetName `
        -EnvironmentType $EnvironmentType `
        -EnvironmentId $EnvironmentId `
        -Prefix $Prefix `
        -ProtectedEnvironmentIds $ProtectedEnvironmentIds

    $targetIdPlaceholder = if ([string]::IsNullOrWhiteSpace($EnvironmentId)) { '<resolved-environment-id>' } else { $EnvironmentId.Trim() }

    return [pscustomobject]@{
        ReleaseBranch    = $ReleaseBranch
        Prefix           = $Prefix
        DisplayName      = $targetName
        EnvironmentId    = if ([string]::IsNullOrWhiteSpace($EnvironmentId)) { $null } else { $EnvironmentId.Trim() }
        EnvironmentType  = $EnvironmentType
        CascadeChildren  = [bool]$CascadeChildren
        ChildPrefix      = $childPrefix
        GuardrailsPassed = $true
        Commands         = @("pac admin delete --environment `"$targetIdPlaceholder`"")
    }
}

function Write-TeardownGitHubOutputs {
    param(
        [string]$EnvironmentName,
        [string]$EnvironmentId,
        [string]$Status,
        [int]$CascadeDeletedCount = 0,
        [string[]]$CascadeDeletedNames = @(),
        [int]$CascadeFailedCount = 0,
        [string[]]$CascadeFailedNames = @(),
        [string[]]$DeletedIds = @(),
        [string[]]$FailedIds = @(),
        [int]$OrphanCount = 0,
        [string[]]$OrphanNames = @()
    )

    if ([string]::IsNullOrWhiteSpace($env:GITHUB_OUTPUT)) {
        return
    }

    $lines = @(
        "UDE_ENVIRONMENT_NAME=$EnvironmentName",
        "UDE_ENVIRONMENT_ID=$EnvironmentId",
        "UDE_TEARDOWN_STATUS=$Status",
        "UDE_CASCADE_DELETED_COUNT=$CascadeDeletedCount",
        "UDE_CASCADE_DELETED_NAMES=$($CascadeDeletedNames -join ', ')",
        "UDE_CASCADE_FAILED_COUNT=$CascadeFailedCount",
        "UDE_CASCADE_FAILED_NAMES=$($CascadeFailedNames -join ', ')",
        "UDE_DELETED_IDS=$($DeletedIds -join ', ')",
        "UDE_FAILED_IDS=$($FailedIds -join ', ')",
        "UDE_ORPHAN_COUNT=$OrphanCount",
        "UDE_ORPHAN_NAMES=$($OrphanNames -join ', ')"
    )
    Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $lines -Encoding UTF8
}

function Get-TeardownPacEnvironments {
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

if ($MyInvocation.InvocationName -ne '.') {
    if ($SweepOrphans) {
        $liveEnvironments = if ($null -ne $Environments) {
            @($Environments)
        } else {
            if (-not (Get-Command 'pac' -ErrorAction SilentlyContinue)) {
                throw "'pac' CLI was not found on PATH. Install Power Platform CLI before running orphan UDE sweep."
            }
            Get-TeardownPacEnvironments
        }

        $orphans = @(Resolve-OrphanedDisposableEnvironments `
            -Environments $liveEnvironments `
            -ActiveReleaseBranches $ActiveReleaseBranches `
            -Prefix $Prefix `
            -ProtectedEnvironmentIds $ProtectedEnvironmentIds `
            -MinAgeHours $MinAgeHours)

        $orphanNames = @($orphans | ForEach-Object { $_.DisplayName })
        Write-Host "Orphaned Disposable UDE Sweep (DryRun=$DryRun, MinAgeHours=$MinAgeHours)"
        Write-Host "  Active release branches : $($ActiveReleaseBranches.Count)"
        Write-Host "  Orphaned UDEs found     : $($orphans.Count)"
        foreach ($o in $orphans) {
            Write-Host "    - $($o.DisplayName) (ID: $($o.EnvironmentId), Type: $($o.Type), AgeHours: $($o.AgeHours))"
        }

        if ($DryRun) {
            Write-TeardownGitHubOutputs `
                -EnvironmentName '' `
                -EnvironmentId '' `
                -Status 'dry-run' `
                -OrphanCount $orphans.Count `
                -OrphanNames $orphanNames

            return [pscustomobject]@{
                Mode        = 'SweepOrphans'
                DryRun      = $true
                Orphans     = $orphans
                OrphanCount = $orphans.Count
                OrphanNames = $orphanNames
                Status      = 'dry-run'
            }
        }

        if ($orphans.Count -eq 0) {
            Write-TeardownGitHubOutputs `
                -EnvironmentName '' `
                -EnvironmentId '' `
                -Status 'not-found' `
                -OrphanCount 0 `
                -OrphanNames @()

            return [pscustomobject]@{
                Mode        = 'SweepOrphans'
                DryRun      = $false
                Orphans     = @()
                OrphanCount = 0
                OrphanNames = @()
                Results     = @()
                Status      = 'not-found'
            }
        }

        if (-not (Get-Command 'pac' -ErrorAction SilentlyContinue)) {
            throw "'pac' CLI was not found on PATH. Install Power Platform CLI before deleting orphaned UDEs."
        }

        $sweepResult = Invoke-BestEffortTeardownTargets `
            -Targets $orphans `
            -Prefix $Prefix `
            -ProtectedEnvironmentIds $ProtectedEnvironmentIds `
            -DeleteAction {
                param($t)
                Write-Host "Deleting orphaned disposable UDE '$($t.DisplayName)' (ID: $($t.EnvironmentId), Type: $($t.Type))..."
                & pac admin delete --environment $t.EnvironmentId
                if ($LASTEXITCODE -ne 0) {
                    throw "pac admin delete failed for '$($t.DisplayName)' with exit code $LASTEXITCODE."
                }
            }

        $deletedNames = @($sweepResult.Deleted | ForEach-Object { $_.DisplayName })
        $failedNames = @($sweepResult.Failed | ForEach-Object { $_.DisplayName })
        $deletedIds = @($sweepResult.Deleted | ForEach-Object { $_.EnvironmentId })
        $failedIds = @($sweepResult.Failed | ForEach-Object { $_.EnvironmentId })

        Write-TeardownGitHubOutputs `
            -EnvironmentName ($deletedNames -join ', ') `
            -EnvironmentId ($deletedIds -join ', ') `
            -Status $sweepResult.Status `
            -CascadeDeletedCount $sweepResult.DeletedCount `
            -CascadeDeletedNames $deletedNames `
            -CascadeFailedCount $sweepResult.FailedCount `
            -CascadeFailedNames $failedNames `
            -DeletedIds $deletedIds `
            -FailedIds $failedIds `
            -OrphanCount $orphans.Count `
            -OrphanNames $orphanNames

        if ($sweepResult.FailedCount -gt 0) {
            $failSummary = ($sweepResult.Failed | ForEach-Object { "$($_.DisplayName) ($($_.EnvironmentId)): $($_.Error)" }) -join '; '
            throw "Orphan UDE sweep finished with $($sweepResult.FailedCount) failure(s) (deleted $($sweepResult.DeletedCount)): $failSummary"
        }

        return [pscustomobject]@{
            Mode        = 'SweepOrphans'
            DryRun      = $false
            Orphans     = $orphans
            OrphanCount = $orphans.Count
            OrphanNames = $orphanNames
            Results     = $sweepResult.Results
            Deleted     = $sweepResult.Deleted
            Failed      = $sweepResult.Failed
            Status      = $sweepResult.Status
        }
    }

    if ([string]::IsNullOrWhiteSpace($ReleaseBranch)) {
        throw 'Parameter -ReleaseBranch is required (expected format: release/<name>).'
    }

    $stateEnvId = Get-TeardownEnvironmentIdFromStateFile -StateFile $StateFile -ReleaseBranch $ReleaseBranch
    $effectiveEnvironmentId = if (-not [string]::IsNullOrWhiteSpace($EnvironmentId)) {
        $EnvironmentId.Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($stateEnvId)) {
        $stateEnvId
    } else {
        ''
    }

    if ($DryRun) {
        $plan = Resolve-TeardownPlan `
            -ReleaseBranch $ReleaseBranch `
            -EnvironmentId $effectiveEnvironmentId `
            -Prefix $Prefix `
            -ProtectedEnvironmentIds $ProtectedEnvironmentIds `
            -CascadeChildren:$CascadeChildren

        Write-Host 'Disposable UDE Teardown Plan (DryRun)'
        Write-Host "  Release branch       : $($plan.ReleaseBranch)"
        Write-Host "  Expected name        : $($plan.DisplayName)"
        if ($plan.CascadeChildren) {
            Write-Host "  Cascade Story UDEs   : $($plan.ChildPrefix)*"
        }
        Write-Host "  Guardrails passed    : $($plan.GuardrailsPassed)"
        Write-Host '  Planned commands:'
        foreach ($cmd in $plan.Commands) {
            Write-Host "    $cmd"
        }

        Write-TeardownGitHubOutputs `
            -EnvironmentName $plan.DisplayName `
            -EnvironmentId $(if ($plan.EnvironmentId) { $plan.EnvironmentId } else { 'dry-run' }) `
            -Status 'dry-run'

        return $plan
    }

    $expectedName = Get-ExpectedDisposableUdeName -ReleaseBranch $ReleaseBranch -Prefix $Prefix
    $liveEnvironments = if ($null -ne $Environments) {
        @($Environments)
    } else {
        if (-not (Get-Command 'pac' -ErrorAction SilentlyContinue)) {
            throw "'pac' CLI was not found on PATH. Install Power Platform CLI before running live teardown."
        }
        Get-TeardownPacEnvironments
    }

    $additionalIds = New-Object System.Collections.Generic.List[string]
    foreach ($id in @($EnvironmentIds)) {
        if (-not [string]::IsNullOrWhiteSpace($id)) { $additionalIds.Add($id.Trim()) }
    }
    if (-not [string]::IsNullOrWhiteSpace($effectiveEnvironmentId) -and ($CascadeChildren -or $additionalIds.Count -gt 0)) {
        $additionalIds.Add($effectiveEnvironmentId)
    }

    if ($CascadeChildren -or $additionalIds.Count -gt 0) {
        if ($CascadeChildren) {
            $targets = @(Resolve-CascadeTeardownTargets `
                -ReleaseBranch $ReleaseBranch `
                -Environments $liveEnvironments `
                -Prefix $Prefix `
                -ProtectedEnvironmentIds $ProtectedEnvironmentIds `
                -AdditionalEnvironmentIds $additionalIds.ToArray())
        } else {
            $targetsList = New-Object System.Collections.Generic.List[object]
            foreach ($id in ($additionalIds | Select-Object -Unique)) {
                $envObj = @($liveEnvironments | Where-Object {
                    $_.EnvironmentId -and ($_.EnvironmentId.Equals($id, [System.StringComparison]::OrdinalIgnoreCase))
                }) | Select-Object -First 1
                if ($envObj) {
                    $null = Assert-SafeToDeleteUde `
                        -ReleaseBranch $ReleaseBranch `
                        -EnvironmentName $envObj.DisplayName `
                        -EnvironmentType $envObj.Type `
                        -EnvironmentId $envObj.EnvironmentId `
                        -Prefix $Prefix `
                        -ProtectedEnvironmentIds $ProtectedEnvironmentIds
                    $targetsList.Add([pscustomobject]@{
                        DisplayName   = $envObj.DisplayName
                        EnvironmentId = $envObj.EnvironmentId
                        Type          = $envObj.Type
                        Role          = 'ExplicitId'
                    })
                } else {
                    $null = Assert-SafeToDeleteUde `
                        -ReleaseBranch $ReleaseBranch `
                        -EnvironmentName $expectedName `
                        -EnvironmentType 'Sandbox' `
                        -EnvironmentId $id `
                        -Prefix $Prefix `
                        -ProtectedEnvironmentIds $ProtectedEnvironmentIds
                }
            }
            $targets = $targetsList.ToArray()
        }

        if (-not $targets -or $targets.Count -eq 0) {
            Write-Host "No Release UDE ('$expectedName') or child Story UDEs found; nothing to delete."
            Write-TeardownGitHubOutputs -EnvironmentName $expectedName -EnvironmentId '' -Status 'not-found'
            return [pscustomobject]@{
                DisplayName         = $expectedName
                EnvironmentId       = $null
                Deleted             = $false
                CascadeDeletedNames = @()
                CascadeFailedNames  = @()
                Results             = @()
                Status              = 'not-found'
            }
        }

        if (-not (Get-Command 'pac' -ErrorAction SilentlyContinue)) {
            throw "'pac' CLI was not found on PATH. Install Power Platform CLI before running live teardown."
        }

        $sweepResult = Invoke-BestEffortTeardownTargets `
            -Targets $targets `
            -ReleaseBranch $ReleaseBranch `
            -Prefix $Prefix `
            -ProtectedEnvironmentIds $ProtectedEnvironmentIds `
            -DeleteAction {
                param($t)
                Write-Host "Deleting disposable $($t.Role) '$($t.DisplayName)' (ID: $($t.EnvironmentId), Type: $($t.Type))..."
                & pac admin delete --environment $t.EnvironmentId
                if ($LASTEXITCODE -ne 0) {
                    throw "pac admin delete failed for '$($t.DisplayName)' with exit code $LASTEXITCODE."
                }
            }

        $parentDeleted = @($sweepResult.Results | Where-Object { $_.Role -eq 'ReleaseUde' } | Select-Object -First 1)
        $parentId = if ($parentDeleted -and $parentDeleted.Count -gt 0) { $parentDeleted[0].EnvironmentId } else { $targets[0].EnvironmentId }
        $deletedChildNames = @($sweepResult.Deleted | Where-Object { $_.Role -eq 'StoryUde' } | ForEach-Object { $_.DisplayName })
        $failedNames = @($sweepResult.Failed | ForEach-Object { $_.DisplayName })
        $deletedIds = @($sweepResult.Deleted | ForEach-Object { $_.EnvironmentId })
        $failedIds = @($sweepResult.Failed | ForEach-Object { $_.EnvironmentId })

        Write-TeardownGitHubOutputs `
            -EnvironmentName $expectedName `
            -EnvironmentId $parentId `
            -Status $sweepResult.Status `
            -CascadeDeletedCount $deletedChildNames.Count `
            -CascadeDeletedNames $deletedChildNames `
            -CascadeFailedCount $sweepResult.FailedCount `
            -CascadeFailedNames $failedNames `
            -DeletedIds $deletedIds `
            -FailedIds $failedIds

        if ($sweepResult.FailedCount -gt 0) {
            $failSummary = ($sweepResult.Failed | ForEach-Object { "$($_.DisplayName) ($($_.EnvironmentId)): $($_.Error)" }) -join '; '
            throw "Cascade teardown completed with $($sweepResult.FailedCount) failure(s) (deleted $($sweepResult.DeletedCount)): $failSummary"
        }

        return [pscustomobject]@{
            DisplayName         = $expectedName
            EnvironmentId       = $parentId
            Deleted             = ($sweepResult.DeletedCount -gt 0)
            CascadeDeletedNames = $deletedChildNames
            CascadeFailedNames  = @()
            Results             = $sweepResult.Results
            Status              = $sweepResult.Status
        }
    }

    $target = $null

    if (-not [string]::IsNullOrWhiteSpace($effectiveEnvironmentId)) {
        $trimmedId = $effectiveEnvironmentId.Trim()
        $target = @($liveEnvironments | Where-Object {
            $_.EnvironmentId -and ($_.EnvironmentId.Equals($trimmedId, [System.StringComparison]::OrdinalIgnoreCase))
        }) | Select-Object -First 1

        if (-not $target) {
            # Even when absent in list, run ID guardrail so misconfigured protected IDs still fail loudly
            $null = Assert-SafeToDeleteUde `
                -ReleaseBranch $ReleaseBranch `
                -EnvironmentName $expectedName `
                -EnvironmentType 'Sandbox' `
                -EnvironmentId $trimmedId `
                -Prefix $Prefix `
                -ProtectedEnvironmentIds $ProtectedEnvironmentIds

            Write-Host "Environment ID '$trimmedId' was not found; nothing to delete."
            Write-TeardownGitHubOutputs -EnvironmentName $expectedName -EnvironmentId $trimmedId -Status 'not-found'
            return [pscustomobject]@{
                DisplayName   = $expectedName
                EnvironmentId = $trimmedId
                Deleted       = $false
                Status        = 'not-found'
            }
        }
    } else {
        $target = Resolve-UniquePacEnvironmentByName -Environments $liveEnvironments -DisplayName $expectedName

        if (-not $target) {
            Write-Host "Environment '$expectedName' was not found; nothing to delete."
            Write-TeardownGitHubOutputs -EnvironmentName $expectedName -EnvironmentId '' -Status 'not-found'
            return [pscustomobject]@{
                DisplayName   = $expectedName
                EnvironmentId = $null
                Deleted       = $false
                Status        = 'not-found'
            }
        }
    }

    $null = Assert-SafeToDeleteUde `
        -ReleaseBranch $ReleaseBranch `
        -EnvironmentName $target.DisplayName `
        -EnvironmentType $target.Type `
        -EnvironmentId $target.EnvironmentId `
        -Prefix $Prefix `
        -ProtectedEnvironmentIds $ProtectedEnvironmentIds

    if (-not $target.DisplayName.Equals($expectedName, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Safety guardrail blocked teardown: Resolved environment '$($target.DisplayName)' does not match expected release UDE name '$expectedName'."
    }

    Write-Host "Deleting disposable UDE '$($target.DisplayName)' (ID: $($target.EnvironmentId), Type: $($target.Type))..."
    & pac admin delete --environment $target.EnvironmentId
    if ($LASTEXITCODE -ne 0) {
        throw "pac admin delete failed with exit code $LASTEXITCODE."
    }

    Write-TeardownGitHubOutputs `
        -EnvironmentName $target.DisplayName `
        -EnvironmentId $target.EnvironmentId `
        -Status 'deleted' `
        -DeletedIds @($target.EnvironmentId)

    return [pscustomobject]@{
        DisplayName   = $target.DisplayName
        EnvironmentId = $target.EnvironmentId
        Deleted       = $true
        Status        = 'deleted'
    }
}
