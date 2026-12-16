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
.PARAMETER Prefix
  Required disposable UDE name prefix (lowercase alphanumeric and hyphens). Defaults to 'ude-rel-'.
.PARAMETER ProtectedEnvironmentIds
  List of environment IDs (such as BASE_ENVIRONMENT_ID) that are unconditionally blocked from deletion.
.PARAMETER DryRun
  Validate all safety guardrails and print the planned `pac admin delete` command without calling Power Platform.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-DisposableUdeTeardown.ps1 -ReleaseBranch release/R-2026-01 -DryRun
#>
[CmdletBinding()]
param(
    [string]$ReleaseBranch,
    [string]$EnvironmentId,
    [string]$Prefix = 'ude-rel-',
    [string[]]$ProtectedEnvironmentIds = @(),
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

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
    $slug = $rawSuffix.ToLowerInvariant()
    $slug = [System.Text.RegularExpressions.Regex]::Replace($slug, '[^a-z0-9]+', '-')
    $slug = $slug.Trim('-')

    if ([string]::IsNullOrWhiteSpace($slug)) {
        throw "Safety guardrail blocked teardown: ReleaseBranch '$ReleaseBranch' produced an empty sanitized slug."
    }

    $displayName = "$Prefix$slug"
    if ($displayName.Length -gt 64) {
        $displayName = $displayName.Substring(0, 64).TrimEnd('-')
    }

    return $displayName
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
        [string[]]$ProtectedEnvironmentIds = @()
    )

    $expectedName = Get-ExpectedDisposableUdeName -ReleaseBranch $ReleaseBranch -Prefix $Prefix
    $targetName = if ([string]::IsNullOrWhiteSpace($EnvironmentName)) { $expectedName } else { $EnvironmentName }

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
        GuardrailsPassed = $true
        Commands         = @("pac admin delete --environment `"$targetIdPlaceholder`"")
    }
}

function Write-TeardownGitHubOutputs {
    param(
        [string]$EnvironmentName,
        [string]$EnvironmentId,
        [string]$Status
    )

    if ([string]::IsNullOrWhiteSpace($env:GITHUB_OUTPUT)) {
        return
    }

    $lines = @(
        "UDE_ENVIRONMENT_NAME=$EnvironmentName",
        "UDE_ENVIRONMENT_ID=$EnvironmentId",
        "UDE_TEARDOWN_STATUS=$Status"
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
    if ([string]::IsNullOrWhiteSpace($ReleaseBranch)) {
        throw 'Parameter -ReleaseBranch is required (expected format: release/<name>).'
    }

    if ($DryRun) {
        $plan = Resolve-TeardownPlan `
            -ReleaseBranch $ReleaseBranch `
            -EnvironmentId $EnvironmentId `
            -Prefix $Prefix `
            -ProtectedEnvironmentIds $ProtectedEnvironmentIds

        Write-Host 'Disposable UDE Teardown Plan (DryRun)'
        Write-Host "  Release branch       : $($plan.ReleaseBranch)"
        Write-Host "  Expected name        : $($plan.DisplayName)"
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
    if (-not (Get-Command 'pac' -ErrorAction SilentlyContinue)) {
        throw "'pac' CLI was not found on PATH. Install Power Platform CLI before running live teardown."
    }

    $environments = Get-TeardownPacEnvironments
    $target = $null

    if (-not [string]::IsNullOrWhiteSpace($EnvironmentId)) {
        $trimmedId = $EnvironmentId.Trim()
        $target = @($environments | Where-Object {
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
        $target = @($environments | Where-Object {
            $_.DisplayName -and ($_.DisplayName.Equals($expectedName, [System.StringComparison]::OrdinalIgnoreCase))
        }) | Select-Object -First 1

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
        -Status 'deleted'

    return [pscustomobject]@{
        DisplayName   = $target.DisplayName
        EnvironmentId = $target.EnvironmentId
        Deleted       = $true
        Status        = 'deleted'
    }
}
