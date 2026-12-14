<#
.SYNOPSIS
  Provisions a disposable Dynamics 365 F&O Unified Developer Environment (UDE) for a release/* branch.
.DESCRIPTION
  Automates disposable release UDE provisioning using Microsoft Power Platform CLI (pac 2.13.1):
  - Deterministic, lowercase-safe environment naming and Dataverse domain slug derived from the release/* branch.
  - Primary mode (CopyFromBase): when -BaseEnvironmentId is supplied, creates a Sandbox UDE with
    --enable-dev-tools, copies the base Unified Sandbox Environment (USE) into the new UDE via
    `pac admin copy --skip-audit-data`, and brings the environment out of administration mode via
    `pac admin set-runtime-state --runtime-state Enabled --background-operations Disabled`
    (or Enabled when -EnableBackgroundOps is explicitly specified).
  - Fallback mode (CreateAndDeployMain): when -BaseEnvironmentId is empty, creates a fresh Sandbox UDE
    with --enable-dev-tools and packs/imports any unpacked solutions under src/power-platform/solutions/.
    X++ compilation and deployment still require the local Windows UDE SDK or a self-hosted Windows
    runner per ADR 0004 (logged cleanly when xppc.exe is unavailable on ubuntu-latest).

  Microsoft Learn references:
  - pac admin CLI reference:
    https://learn.microsoft.com/power-platform/developer/cli/reference/admin
  - Copy scenarios & copy matrix (USE/Production -> UDE supported; UDE -> USE/Production not supported):
    https://learn.microsoft.com/power-platform/admin/unified-experience/tutorial-copy-lifecycle-services-environment-unified-environment#different-copy-or-restore-scenarios
  - Transactionless copy option (Copy-PowerAppEnvironment / REST API with
    ExecuteAdvancedCopyForFinanceAndOperations = $true, not yet exposed in pac admin copy 2.13.1):
    https://learn.microsoft.com/power-platform/admin/unified-experience/tutorial-perform-transactionless-copy
.PARAMETER ReleaseBranch
  Release branch name, e.g. 'release/R-2026-01'. Must start with 'release/'.
.PARAMETER Prefix
  Required disposable UDE name prefix (lowercase alphanumeric and hyphens). Defaults to 'ude-rel-'.
.PARAMETER Region
  Power Platform region for `pac admin create --region`. Defaults to 'switzerland'.
.PARAMETER Template
  Dynamics 365 F&O application template for `pac admin create --templates`. Defaults to 'D365_FinOps_Finance'.
.PARAMETER BaseEnvironmentId
  Optional source Unified Sandbox Environment (USE) ID for CopyFromBase mode. Omit for CreateAndDeployMain mode.
.PARAMETER CopyType
  Copy type passed to `pac admin copy --type` ('FullCopy' or 'MinimalCopy'). Defaults to 'FullCopy'.
.PARAMETER EnableBackgroundOps
  Leave background operations Enabled after environment copy. Default is off (background operations Disabled).
.PARAMETER DryRun
  Compute and output the planned environment name, domain slug, mode, and pac commands without calling Power Platform.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-DisposableUdeProvision.ps1 -ReleaseBranch release/R-2026-01 -DryRun
#>
[CmdletBinding()]
param(
    [string]$ReleaseBranch,
    [string]$Prefix = 'ude-rel-',
    [string]$Region = 'switzerland',
    [string]$Template = 'D365_FinOps_Finance',
    [string]$BaseEnvironmentId,
    [ValidateSet('FullCopy', 'MinimalCopy')]
    [string]$CopyType = 'FullCopy',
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
    $slug = $rawSuffix.ToLowerInvariant()
    $slug = [System.Text.RegularExpressions.Regex]::Replace($slug, '[^a-z0-9]+', '-')
    $slug = $slug.Trim('-')

    if ([string]::IsNullOrWhiteSpace($slug)) {
        throw "ReleaseBranch '$ReleaseBranch' produced an empty sanitized slug."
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
        DisplayName   = $displayName
        DomainSlug    = $domainSlug
    }
}

function Resolve-ProvisionPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleaseBranch,
        [string]$Prefix = 'ude-rel-',
        [string]$Region = 'switzerland',
        [string]$Template = 'D365_FinOps_Finance',
        [string]$BaseEnvironmentId,
        [ValidateSet('FullCopy', 'MinimalCopy')]
        [string]$CopyType = 'FullCopy',
        [switch]$EnableBackgroundOps
    )

    if ([string]::IsNullOrWhiteSpace($Region)) {
        throw 'Region must not be empty.'
    }
    if ([string]::IsNullOrWhiteSpace($Template)) {
        throw 'Template must not be empty.'
    }

    $naming = ConvertTo-DisposableUdeName -ReleaseBranch $ReleaseBranch -Prefix $Prefix
    $mode = if (-not [string]::IsNullOrWhiteSpace($BaseEnvironmentId)) { 'CopyFromBase' } else { 'CreateAndDeployMain' }
    $postCopyRuntimeState = 'Enabled'
    $postCopyBackgroundOps = if ($EnableBackgroundOps) { 'Enabled' } else { 'Disabled' }

    $commands = New-Object System.Collections.Generic.List[string]
    $commands.Add(
        "pac admin create --name `"$($naming.DisplayName)`" --region `"$Region`" --type Sandbox --templates `"$Template`" --domain `"$($naming.DomainSlug)`" --enable-dev-tools"
    )

    if ($mode -eq 'CopyFromBase') {
        $commands.Add(
            "pac admin copy --source-env `"$BaseEnvironmentId`" --target-env `"<target-environment-id>`" --name `"$($naming.DisplayName)`" --type $CopyType --skip-audit-data"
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
        Mode                  = $mode
        ReleaseBranch         = $ReleaseBranch
        Prefix                = $Prefix
        DisplayName           = $naming.DisplayName
        DomainSlug            = $naming.DomainSlug
        Region                = $Region
        Template              = $Template
        BaseEnvironmentId     = if ([string]::IsNullOrWhiteSpace($BaseEnvironmentId)) { $null } else { $BaseEnvironmentId.Trim() }
        CopyType              = $CopyType
        PostCopyRuntimeState  = $postCopyRuntimeState
        PostCopyBackgroundOps = $postCopyBackgroundOps
        Commands              = @($commands)
    }
}

function Write-ProvisionGitHubOutputs {
    param(
        [string]$EnvironmentName,
        [string]$EnvironmentId,
        [string]$DataverseUrl,
        [string]$Mode
    )

    if ([string]::IsNullOrWhiteSpace($env:GITHUB_OUTPUT)) {
        return
    }

    $lines = @(
        "UDE_ENVIRONMENT_NAME=$EnvironmentName",
        "UDE_ENVIRONMENT_ID=$EnvironmentId",
        "UDE_DATAVERSE_URL=$DataverseUrl",
        "UDE_PROVISION_MODE=$Mode"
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
        -Template $Template `
        -BaseEnvironmentId $BaseEnvironmentId `
        -CopyType $CopyType `
        -EnableBackgroundOps:$EnableBackgroundOps

    Write-Host "Disposable UDE Provision Plan"
    Write-Host "  Release branch       : $($plan.ReleaseBranch)"
    Write-Host "  Mode                 : $($plan.Mode)"
    Write-Host "  Environment name     : $($plan.DisplayName)"
    Write-Host "  Domain slug          : $($plan.DomainSlug)"
    Write-Host "  Region / Template    : $($plan.Region) / $($plan.Template)"
    if ($plan.Mode -eq 'CopyFromBase') {
        Write-Host "  Copy type            : $($plan.CopyType) (--skip-audit-data)"
        Write-Host "  Post-copy runtime    : $($plan.PostCopyRuntimeState) (background-operations=$($plan.PostCopyBackgroundOps))"
        Write-Host "  Note                 : For transactionless copy (ExecuteAdvancedCopyForFinanceAndOperations), see Learn Copy-PowerAppEnvironment docs."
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
            -Mode $plan.Mode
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
            -Mode $plan.Mode
        return [pscustomobject]@{
            Mode            = $plan.Mode
            DisplayName     = $existing.DisplayName
            DomainSlug      = $plan.DomainSlug
            EnvironmentId   = $existing.EnvironmentId
            DataverseUrl    = $existing.EnvironmentUrl
            AlreadyExisted  = $true
            Created         = $false
        }
    }

    Invoke-PacStep -Label 'pac admin create' -Arguments @(
        'admin', 'create',
        '--name', $plan.DisplayName,
        '--region', $plan.Region,
        '--type', 'Sandbox',
        '--templates', $plan.Template,
        '--domain', $plan.DomainSlug,
        '--enable-dev-tools'
    )

    $created = @(Get-PacEnvironments | Where-Object {
        $_.DisplayName -and ($_.DisplayName.Equals($plan.DisplayName, [System.StringComparison]::OrdinalIgnoreCase))
    }) | Select-Object -First 1

    if (-not $created -or [string]::IsNullOrWhiteSpace($created.EnvironmentId)) {
        throw "Created environment '$($plan.DisplayName)' could not be resolved via 'pac admin list --json'."
    }

    if ($plan.Mode -eq 'CopyFromBase') {
        Invoke-PacStep -Label 'pac admin copy' -Arguments @(
            'admin', 'copy',
            '--source-env', $plan.BaseEnvironmentId,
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

        $xppcAvailable = $false
        if ($env:D365_REF_METADATA) {
            $xppcPath = Join-Path (Join-Path $env:D365_REF_METADATA 'bin') 'xppc.exe'
            $xppcAvailable = Test-Path -LiteralPath $xppcPath -PathType Leaf
        }
        if (-not $xppcAvailable) {
            Write-Host 'Notice: X++ compiler (xppc.exe) is not available on this runner. Per ADR 0004, X++ compilation and deployable package deployment require the local Windows UDE SDK or a self-hosted Windows runner.'
        }
    }

    Write-ProvisionGitHubOutputs `
        -EnvironmentName $created.DisplayName `
        -EnvironmentId $created.EnvironmentId `
        -DataverseUrl $created.EnvironmentUrl `
        -Mode $plan.Mode

    Write-Host "Disposable UDE ready:"
    Write-Host "  Name          : $($created.DisplayName)"
    Write-Host "  EnvironmentId : $($created.EnvironmentId)"
    Write-Host "  DataverseUrl  : $($created.EnvironmentUrl)"

    return [pscustomobject]@{
        Mode           = $plan.Mode
        DisplayName    = $created.DisplayName
        DomainSlug     = $plan.DomainSlug
        EnvironmentId  = $created.EnvironmentId
        DataverseUrl   = $created.EnvironmentUrl
        AlreadyExisted = $false
        Created        = $true
    }
}
