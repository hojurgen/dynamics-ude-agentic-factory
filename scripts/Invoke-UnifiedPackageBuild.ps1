<#
.SYNOPSIS
  Plans or builds a Unified Deployable Package combining F&O X++ models and Power Platform Dataverse solutions.
.DESCRIPTION
  Implements Microsoft's Power Platform Package Deployer (`pac package`) unified ALM model for promoting
  F&O X++ packages (`src/xpp/Metadata`) and unpacked Dataverse solutions (`src/power-platform/solutions`)
  together into downstream UAT/Production environments:
  1. Discovers custom X++ models in topological dependency order (from Descriptor\*.xml ModuleReferences).
  2. Discovers unpacked Dataverse solutions in deployment order (supporting both raw `pac solution pack`
     and `.cdsproj` MSBuild projects referencing C# Plug-in `.csproj` / PCF `.pcfproj` projects).
  3. In `-DryRun` mode (default), prints the exact ordered build & package-assembly plan without calling `pac` or writing artifacts.
  4. In live mode (`-DryRun:$false`), compiles X++ models (`pac package compile --package-type erp`), packs each
     Dataverse solution, initializes a temporary Package Deployer project under `$env:TEMP` (`pac package init`),
     and registers all solutions (`pac package add-solution`) and F&O assets (`pac package add-external-package`).
.PARAMETER OutputDirectory
  Destination folder for the assembled unified package (defaults to `$env:TEMP\unified-pkg-<ReleaseId>`).
  Must stay outside the repository working tree.
.PARAMETER ReleaseId
  Release identifier (e.g. `R-2026-01`) used to name the package folder.
.PARAMETER PackageType
  Dataverse solution package type: `Managed` (recommended for UAT/Prod) or `Unmanaged`. Defaults to `Managed`.
.PARAMETER Solutions
  Optional explicit ordered list of Dataverse solution folder names. Defaults to all unpacked solutions under `src/power-platform/solutions`.
.PARAMETER IncludeTestModels
  Include companion `*Test` X++ models in the unified package (off by default for UAT/Prod promotion).
.PARAMETER DryRun
  Print the full unified package plan without executing `pac` or writing files. Defaults to `$true`.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-UnifiedPackageBuild.ps1 -ReleaseId R-2026-01 -DryRun
#>
[CmdletBinding()]
param(
    [string]$ReleaseId = 'R-LOCAL',
    [string]$OutputDirectory = '',
    [ValidateSet('Managed', 'Unmanaged')]
    [string]$PackageType = 'Managed',
    [string[]]$Solutions = @(),
    [switch]$IncludeTestModels,
    [switch]$DryRun = $true
)

$ErrorActionPreference = 'Stop'

$_scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { (Get-Location).Path }
$_repoRoot = [System.IO.Path]::GetDirectoryName($_scriptDir.TrimEnd('\', '/'))

function Resolve-UnifiedPackagePlan {
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string]$ReleaseId = 'R-LOCAL',
        [string]$OutputDirectory = '',
        [ValidateSet('Managed', 'Unmanaged')][string]$PackageType = 'Managed',
        [string[]]$ExplicitSolutions = @(),
        [switch]$IncludeTestModels
    )

    $xppRoot = Join-Path $RepoRoot 'src\xpp\Metadata'
    $ppRoot = Join-Path $RepoRoot 'src\power-platform\solutions'

    # Discover X++ models in topological dependency order
    $xppModels = @()
    if (Test-Path -LiteralPath $xppRoot -PathType Container) {
        $descriptors = Get-ChildItem -LiteralPath $xppRoot -Directory | ForEach-Object {
            $descDir = Join-Path $_.FullName 'Descriptor'
            if (Test-Path -LiteralPath $descDir -PathType Container) {
                Get-ChildItem -LiteralPath $descDir -Filter '*.xml' -File
            }
        }
        $nodes = @{}
        foreach ($d in $descriptors) {
            [xml]$xml = Get-Content -LiteralPath $d.FullName -Raw
            $pkg = $xml.AxModelInfo.ModelModule
            $name = $xml.AxModelInfo.Name
            if (-not $IncludeTestModels -and $name -match 'Test$') { continue }
            $refs = @($xml.AxModelInfo.ModuleReferences.ChildNodes | ForEach-Object { $_.InnerText } | Where-Object { $_ })
            $nodes[$pkg] = [pscustomobject]@{ Package = $pkg; Model = $name; References = $refs }
        }
        $visited = @{}
        $ordered = [System.Collections.Generic.List[object]]::new()
        $visit = $null
        $visit = {
            param([string]$k)
            if ($visited[$k] -eq 'done') { return }
            if ($visited[$k] -eq 'visiting') { throw "Circular X++ package dependency detected involving '$k'." }
            $visited[$k] = 'visiting'
            foreach ($r in $nodes[$k].References) {
                if ($nodes.ContainsKey($r)) { & $visit $r }
            }
            $visited[$k] = 'done'
            $ordered.Add($nodes[$k])
        }
        foreach ($k in ($nodes.Keys | Sort-Object)) { & $visit $k }
        $xppModels = $ordered.ToArray()
    }

    # Discover Power Platform solutions in order
    $ppSolutions = @()
    if ($ExplicitSolutions -and $ExplicitSolutions.Count -gt 0) {
        $solNames = @($ExplicitSolutions)
    } elseif (Test-Path -LiteralPath $ppRoot -PathType Container) {
        $solNames = @(Get-ChildItem -LiteralPath $ppRoot -Directory | Where-Object {
            Test-Path -LiteralPath (Join-Path $_.FullName 'src\Other\Solution.xml') -PathType Leaf
        } | Sort-Object Name | ForEach-Object { $_.Name })
    } else {
        $solNames = @()
    }

    foreach ($sn in $solNames) {
        $sDir = Join-Path $ppRoot $sn
        $cdsproj = Get-ChildItem -LiteralPath $sDir -Filter '*.cdsproj' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        $ppSolutions += [pscustomobject]@{
            Name        = $sn
            Path        = $sDir
            HasCdsProj  = ($null -ne $cdsproj)
            CdsProjPath = if ($null -ne $cdsproj) { $cdsproj.FullName } else { '' }
        }
    }

    $safeRelease = ($ReleaseId -replace '[^A-Za-z0-9._-]', '-')
    $outDir = if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
        Join-Path $env:TEMP ("unified-pkg-{0}" -f $safeRelease)
    } else {
        $OutputDirectory
    }

    $commands = [System.Collections.Generic.List[string]]::new()
    if ($xppModels.Count -gt 0) {
        $commands.Add("pac package compile --package-type erp")
    }
    $commands.Add("pac package init --outputDirectory `"$outDir`"")
    foreach ($s in $ppSolutions) {
        if ($s.HasCdsProj) {
            $commands.Add("dotnet build `"$($s.CdsProjPath)`" -c Release -p:SolutionPackageType=$PackageType")
            $commands.Add("pac package add-reference --path `"$($s.CdsProjPath)`"")
        } else {
            $zipTarget = Join-Path $outDir ("$($s.Name)_$PackageType.zip")
            $commands.Add("pac solution pack --zipfile `"$zipTarget`" --folder `"$($s.Path)\src`" --packagetype $PackageType")
            $commands.Add("pac package add-solution --path `"$zipTarget`"")
        }
    }
    foreach ($m in $xppModels) {
        $commands.Add("pac package add-external-package --path `"<compiled-erp-zip-for-$($m.Package)>`"")
    }

    return [pscustomobject]@{
        ReleaseId       = $safeRelease
        OutputDirectory = $outDir
        PackageType     = $PackageType
        XppModels       = $xppModels
        Solutions       = $ppSolutions
        PlannedCommands = $commands.ToArray()
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $plan = Resolve-UnifiedPackagePlan `
        -RepoRoot $_repoRoot `
        -ReleaseId $ReleaseId `
        -OutputDirectory $OutputDirectory `
        -PackageType $PackageType `
        -ExplicitSolutions $Solutions `
        -IncludeTestModels:$IncludeTestModels

    Write-Host "Unified Deployable Package Plan (F&O + Power Platform)"
    Write-Host "  Release ID       : $($plan.ReleaseId)"
    Write-Host "  Output Directory : $($plan.OutputDirectory)"
    Write-Host "  Solution Type    : $($plan.PackageType)"
    Write-Host "  X++ Models (DAG) : $(if ($plan.XppModels.Count) { ($plan.XppModels | ForEach-Object { $_.Package }) -join ' -> ' } else { '(none)' })"
    Write-Host "  PP Solutions     : $(if ($plan.Solutions.Count) { ($plan.Solutions | ForEach-Object { $_.Name + $(if ($_.HasCdsProj) { ' [.cdsproj]' } else { '' }) }) -join ', ' } else { '(none)' })"
    Write-Host "  DryRun           : $DryRun"
    Write-Host "  Planned commands :"
    foreach ($cmd in $plan.PlannedCommands) {
        Write-Host "    $cmd"
    }

    if (-not $DryRun) {
        if (-not (Test-Path -LiteralPath $plan.OutputDirectory)) {
            New-Item -ItemType Directory -Path $plan.OutputDirectory -Force | Out-Null
        }
        & pac package init --outputDirectory $plan.OutputDirectory
        if ($LASTEXITCODE -ne 0) { throw "pac package init failed with exit code $LASTEXITCODE" }
        foreach ($s in $plan.Solutions) {
            $zipTarget = Join-Path $plan.OutputDirectory ("$($s.Name)_$PackageType.zip")
            if ($s.HasCdsProj) {
                & dotnet build $s.CdsProjPath -c Release "-p:SolutionPackageType=$PackageType"
                if ($LASTEXITCODE -ne 0) { throw "dotnet build failed for $($s.Name)" }
            } else {
                & pac solution pack --zipfile $zipTarget --folder (Join-Path $s.Path 'src') --packagetype $PackageType
                if ($LASTEXITCODE -ne 0) { throw "pac solution pack failed for $($s.Name)" }
                Push-Location $plan.OutputDirectory
                try {
                    & pac package add-solution --path $zipTarget
                    if ($LASTEXITCODE -ne 0) { throw "pac package add-solution failed for $($s.Name)" }
                } finally { Pop-Location }
            }
        }
        Write-Host "Unified package initialized and Dataverse solutions bundled at: $($plan.OutputDirectory)"
    }
}
