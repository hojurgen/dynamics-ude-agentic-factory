<#
.SYNOPSIS
  Plans, builds, and verifies a Unified Deployable Package combining F&O X++ models and Power Platform Dataverse solutions.
.DESCRIPTION
  Implements Microsoft's Power Platform Package Deployer (`pac package`, verified against `pac 2.13.1`) unified ALM model
  for promoting F&O X++ packages and unpacked Dataverse solutions together into downstream UAT/Production environments:
  1. Honors brownfield path overrides in `factory.config.yaml` (`xpp.custom_metadata_path`, `power_platform.solutions_root`)
     and supports both `<Solution>\src\Other\Solution.xml` and direct `<Solution>\Other\Solution.xml` unpacked layouts.
  2. Discovers custom X++ packages in topological dependency order from `Descriptor\*.xml`, aggregating all models belonging
     to the same `<ModelModule>` package and unioning their `ModuleReferences` without self-cycle false positives.
  3. Discovers Dataverse solutions in deployment order (supporting both raw `pac solution pack` and `.cdsproj` MSBuild
     projects referencing C# Plug-in `.csproj` / PCF `.pcfproj` projects).
  4. Builds a single executable plan (`Steps` + backwards-compatible `PlannedCommands`) shared by `-DryRun` and live mode:
     - `pac package compile --package-type erp --solution-root <RepoRoot> --output <erpOutDir> --model <Model1,Model2>`
       (skipped when `-SkipXppCompile` is set or no X++ models are discovered; outputs outside the repo).
     - `pac package init --outputDirectory <outDir>`
     - `.cdsproj` solutions: `dotnet build <CdsProjPath> -c Release -p:SolutionPackageType=<PackageType>` and
       `pac package add-reference --path <CdsProjPath>` (executed inside `<outDir>`).
     - Unpacked solutions: `pac solution pack --zipfile <zipTarget> --folder <solSrcDir> --packagetype <PackageType>` and
       `pac package add-solution --path <zipTarget>` (executed inside `<outDir>`).
     - F&O external packages (unless `-SkipXppCompile`): `pac package add-external-package --path <erpZipPath> --package-type xpp`
       (executed inside `<outDir>`).
  5. In `-DryRun` mode (default), prints the ordered plan without executing tools or writing files.
  6. In live mode (`-DryRun:$false`), executes the exact `Steps` array via `Invoke-UnifiedPackagePlanSteps` and runs
     `Test-UnifiedPackageCompleteness` to verify the `.csproj`, `ImportConfig.xml`, solution archives/references, and
     F&O external package archives/references before succeeding.
.PARAMETER OutputDirectory
  Destination folder for the assembled unified package (defaults to `$env:TEMP\unified-pkg-<ReleaseId>`).
  Must stay outside the repository working tree.
.PARAMETER ReleaseId
  Release identifier (e.g. `R-2026-01`) used to name the package folder.
.PARAMETER PackageType
  Dataverse solution package type: `Managed` (recommended for UAT/Prod) or `Unmanaged`. Defaults to `Managed`.
.PARAMETER Solutions
  Optional explicit ordered list of Dataverse solution folder names. Defaults to all unpacked solutions under the configured solutions root.
.PARAMETER IncludeTestModels
  Include companion `*Test` X++ models in the unified package (off by default for UAT/Prod promotion).
.PARAMETER SkipXppCompile
  Skip X++ ERP compilation and F&O external package registration (convenience switch for Power Platform-only machines).
.PARAMETER DryRun
  Print the full unified package plan without executing `pac`/`dotnet` or writing files. Defaults to `$true`.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-UnifiedPackageBuild.ps1 -ReleaseId R-2026-01 -DryRun
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-UnifiedPackageBuild.ps1 -ReleaseId R-2026-01 -DryRun:$false -SkipXppCompile
#>
[CmdletBinding()]
param(
    [string]$ReleaseId = 'R-LOCAL',
    [string]$OutputDirectory = '',
    [ValidateSet('Managed', 'Unmanaged')]
    [string]$PackageType = 'Managed',
    [string[]]$Solutions = @(),
    [switch]$IncludeTestModels,
    [switch]$SkipXppCompile,
    [switch]$DryRun = $true
)

$ErrorActionPreference = 'Stop'

$_scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { (Get-Location).Path }
$_repoRoot = [System.IO.Path]::GetDirectoryName($_scriptDir.TrimEnd('\', '/'))

function Get-UnifiedFactoryConfigPath {
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$KeyName,
        [Parameter(Mandatory)][string]$DefaultRelative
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

function Format-UnifiedStepCommand {
    param(
        [Parameter(Mandatory)][string]$Executable,
        [string[]]$Arguments = @()
    )

    $formattedArgs = foreach ($arg in @($Arguments)) {
        if ([string]::IsNullOrEmpty($arg) -or $arg -match '[\s"]') {
            '"' + ($arg -replace '"', '\"') + '"'
        } else {
            $arg
        }
    }
    return (@($Executable) + @($formattedArgs)) -join ' '
}

function New-UnifiedPlanStep {
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$Executable,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [string]$ExpectedOutput = ''
    )

    return [pscustomobject]@{
        Id               = $Id
        Kind             = $Kind
        Executable       = $Executable
        Arguments        = @($Arguments)
        WorkingDirectory = $WorkingDirectory
        DisplayCommand   = Format-UnifiedStepCommand -Executable $Executable -Arguments $Arguments
        ExpectedOutput   = $ExpectedOutput
    }
}

function Resolve-UnifiedPackagePlan {
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [string]$ReleaseId = 'R-LOCAL',
        [string]$OutputDirectory = '',
        [ValidateSet('Managed', 'Unmanaged')][string]$PackageType = 'Managed',
        [string[]]$ExplicitSolutions = @(),
        [switch]$IncludeTestModels,
        [switch]$SkipXppCompile
    )

    $repoFull = [System.IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
    $xppRoot = Get-UnifiedFactoryConfigPath -RepoRoot $repoFull -KeyName 'custom_metadata_path' -DefaultRelative 'src\xpp\Metadata'
    $ppRoot = Get-UnifiedFactoryConfigPath -RepoRoot $repoFull -KeyName 'solutions_root' -DefaultRelative 'src\power-platform\solutions'

    $safeRelease = ($ReleaseId -replace '[^A-Za-z0-9._-]', '-')
    $outDir = if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
        Join-Path $env:TEMP ("unified-pkg-{0}" -f $safeRelease)
    } else {
        $OutputDirectory
    }
    $outFull = [System.IO.Path]::GetFullPath($outDir).TrimEnd('\', '/')
    $outParent = [System.IO.Path]::GetDirectoryName($outFull)
    $outLeaf = [System.IO.Path]::GetFileName($outFull)
    $erpCandidate = if (-not [string]::IsNullOrWhiteSpace($outParent)) {
        Join-Path $outParent ("{0}-erp" -f $outLeaf)
    } else {
        Join-Path $env:TEMP ("unified-erp-{0}" -f $safeRelease)
    }
    $erpFull = [System.IO.Path]::GetFullPath($erpCandidate).TrimEnd('\', '/')
    $repoPrefix = $repoFull + [System.IO.Path]::DirectorySeparatorChar
    $erpOutDir = if (
        [string]::Equals($erpFull, $repoFull, [System.StringComparison]::OrdinalIgnoreCase) -or
        $erpFull.StartsWith($repoPrefix, [System.StringComparison]::OrdinalIgnoreCase)
    ) {
        Join-Path $env:TEMP ("unified-erp-{0}" -f $safeRelease)
    } else {
        $erpCandidate
    }

    # Discover X++ packages in topological dependency order (aggregating multiple models per package)
    $xppModels = @()
    if (Test-Path -LiteralPath $xppRoot -PathType Container) {
        $descriptors = Get-ChildItem -LiteralPath $xppRoot -Directory | Sort-Object Name | ForEach-Object {
            $descDir = Join-Path $_.FullName 'Descriptor'
            if (Test-Path -LiteralPath $descDir -PathType Container) {
                Get-ChildItem -LiteralPath $descDir -Filter '*.xml' -File | Sort-Object Name
            }
        }
        $nodes = @{}
        foreach ($d in $descriptors) {
            [xml]$xml = Get-Content -LiteralPath $d.FullName -Raw
            $pkg = ([string]$xml.AxModelInfo.ModelModule).Trim()
            $name = ([string]$xml.AxModelInfo.Name).Trim()
            if ([string]::IsNullOrWhiteSpace($pkg) -or [string]::IsNullOrWhiteSpace($name)) { continue }
            if (-not $IncludeTestModels -and $name -match 'Test$') { continue }
            $refs = @(
                $xml.AxModelInfo.ModuleReferences.ChildNodes |
                    ForEach-Object { ([string]$_.InnerText).Trim() } |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace($_) -and
                        -not [string]::Equals($_, $pkg, [System.StringComparison]::OrdinalIgnoreCase)
                    }
            )

            if (-not $nodes.ContainsKey($pkg)) {
                $modelsList = [System.Collections.Generic.List[string]]::new()
                $modelsList.Add($name)
                $refList = [System.Collections.Generic.List[string]]::new()
                foreach ($r in $refs) {
                    if (-not ($refList | Where-Object { [string]::Equals($_, $r, [System.StringComparison]::OrdinalIgnoreCase) })) {
                        $refList.Add($r)
                    }
                }
                $nodes[$pkg] = [pscustomobject]@{
                    Package         = $pkg
                    Model           = $name
                    Models          = $modelsList
                    References      = $refList
                    ExpectedZipPath = Join-Path $erpOutDir ("{0}.zip" -f $pkg)
                }
            } else {
                $existing = $nodes[$pkg]
                if (-not ($existing.Models | Where-Object { [string]::Equals($_, $name, [System.StringComparison]::OrdinalIgnoreCase) })) {
                    $existing.Models.Add($name)
                }
                foreach ($r in $refs) {
                    if (-not ($existing.References | Where-Object { [string]::Equals($_, $r, [System.StringComparison]::OrdinalIgnoreCase) })) {
                        $existing.References.Add($r)
                    }
                }
            }
        }
        foreach ($k in @($nodes.Keys)) {
            $nodes[$k].References = @($nodes[$k].References)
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

    # Discover Power Platform solutions in order (supporting both <Sol>\src\Other\Solution.xml and <Sol>\Other\Solution.xml)
    $ppSolutions = @()
    if ($ExplicitSolutions -and $ExplicitSolutions.Count -gt 0) {
        $solNames = @($ExplicitSolutions)
    } elseif (Test-Path -LiteralPath $ppRoot -PathType Container) {
        $solNames = @(Get-ChildItem -LiteralPath $ppRoot -Directory | Where-Object {
            (Test-Path -LiteralPath (Join-Path $_.FullName 'src\Other\Solution.xml') -PathType Leaf) -or
            (Test-Path -LiteralPath (Join-Path $_.FullName 'Other\Solution.xml') -PathType Leaf)
        } | Sort-Object Name | ForEach-Object { $_.Name })
    } else {
        $solNames = @()
    }

    foreach ($sn in $solNames) {
        $sDir = Join-Path $ppRoot $sn
        $srcOtherXml = Join-Path $sDir 'src\Other\Solution.xml'
        $directOtherXml = Join-Path $sDir 'Other\Solution.xml'
        $solSrcDir = if (Test-Path -LiteralPath $srcOtherXml -PathType Leaf) {
            Join-Path $sDir 'src'
        } elseif (Test-Path -LiteralPath $directOtherXml -PathType Leaf) {
            $sDir
        } else {
            Join-Path $sDir 'src'
        }
        $cdsproj = Get-ChildItem -LiteralPath $sDir -Filter '*.cdsproj' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        $hasCdsProj = ($null -ne $cdsproj)
        $zipTarget = if ($hasCdsProj) { '' } else { Join-Path $outDir ("$sn`_$PackageType.zip") }
        $ppSolutions += [pscustomobject]@{
            Name            = $sn
            Path            = $sDir
            SourcePath      = $solSrcDir
            HasCdsProj      = $hasCdsProj
            CdsProjPath     = if ($hasCdsProj) { $cdsproj.FullName } else { '' }
            ExpectedZipPath = $zipTarget
        }
    }

    # Build the single executable step list shared by DryRun and Live execution
    $steps = [System.Collections.Generic.List[object]]::new()

    if ($xppModels.Count -gt 0 -and -not $SkipXppCompile) {
        $allModels = [System.Collections.Generic.List[string]]::new()
        foreach ($m in $xppModels) {
            foreach ($mn in @($m.Models)) {
                if (-not [string]::IsNullOrWhiteSpace($mn) -and -not ($allModels | Where-Object { [string]::Equals($_, $mn, [System.StringComparison]::OrdinalIgnoreCase) })) {
                    $allModels.Add($mn)
                }
            }
        }
        $steps.Add((New-UnifiedPlanStep `
            -Id 'xpp-compile' `
            -Kind 'XppCompile' `
            -Executable 'pac' `
            -Arguments @('package', 'compile', '--package-type', 'erp', '--solution-root', $repoFull, '--output', $erpOutDir, '--model', ($allModels -join ',')) `
            -WorkingDirectory $repoFull `
            -ExpectedOutput $erpOutDir))
    }

    $steps.Add((New-UnifiedPlanStep `
        -Id 'package-init' `
        -Kind 'PackageInit' `
        -Executable 'pac' `
        -Arguments @('package', 'init', '--outputDirectory', $outDir) `
        -WorkingDirectory $repoFull `
        -ExpectedOutput $outDir))

    foreach ($s in $ppSolutions) {
        if ($s.HasCdsProj) {
            $steps.Add((New-UnifiedPlanStep `
                -Id ("cdsproj-build-{0}" -f $s.Name) `
                -Kind 'CdsProjBuild' `
                -Executable 'dotnet' `
                -Arguments @('build', $s.CdsProjPath, '-c', 'Release', "-p:SolutionPackageType=$PackageType") `
                -WorkingDirectory $s.Path `
                -ExpectedOutput $s.CdsProjPath))
            $steps.Add((New-UnifiedPlanStep `
                -Id ("cdsproj-add-reference-{0}" -f $s.Name) `
                -Kind 'PackageAddReference' `
                -Executable 'pac' `
                -Arguments @('package', 'add-reference', '--path', $s.CdsProjPath) `
                -WorkingDirectory $outDir `
                -ExpectedOutput $outDir))
        } else {
            $zipTarget = $s.ExpectedZipPath
            $steps.Add((New-UnifiedPlanStep `
                -Id ("solution-pack-{0}" -f $s.Name) `
                -Kind 'SolutionPack' `
                -Executable 'pac' `
                -Arguments @('solution', 'pack', '--zipfile', $zipTarget, '--folder', $s.SourcePath, '--packagetype', $PackageType) `
                -WorkingDirectory $repoFull `
                -ExpectedOutput $zipTarget))
            $steps.Add((New-UnifiedPlanStep `
                -Id ("solution-add-{0}" -f $s.Name) `
                -Kind 'PackageAddSolution' `
                -Executable 'pac' `
                -Arguments @('package', 'add-solution', '--path', $zipTarget) `
                -WorkingDirectory $outDir `
                -ExpectedOutput $zipTarget))
        }
    }

    if (-not $SkipXppCompile) {
        foreach ($m in $xppModels) {
            $erpZipPath = $m.ExpectedZipPath
            $steps.Add((New-UnifiedPlanStep `
                -Id ("xpp-add-external-{0}" -f $m.Package) `
                -Kind 'PackageAddExternalXpp' `
                -Executable 'pac' `
                -Arguments @('package', 'add-external-package', '--path', $erpZipPath, '--package-type', 'xpp') `
                -WorkingDirectory $outDir `
                -ExpectedOutput $erpZipPath))
        }
    }

    $stepsArray = $steps.ToArray()
    $plannedCommands = @($stepsArray | ForEach-Object { $_.DisplayCommand })

    return [pscustomobject]@{
        ReleaseId          = $safeRelease
        OutputDirectory    = $outDir
        ErpOutputDirectory = $erpOutDir
        PackageType        = $PackageType
        SkipXppCompile     = [bool]$SkipXppCompile
        XppMetadataRoot    = $xppRoot
        SolutionsRoot      = $ppRoot
        XppModels          = $xppModels
        Solutions          = $ppSolutions
        Steps              = $stepsArray
        PlannedCommands    = $plannedCommands
    }
}

function Invoke-UnifiedPackagePlanSteps {
    param(
        [Parameter(Mandatory)][pscustomobject]$Plan,
        [scriptblock]$StepRunner
    )

    if (-not (Test-Path -LiteralPath $Plan.OutputDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $Plan.OutputDirectory -Force | Out-Null
    }
    if (@($Plan.Steps | Where-Object { $_.Kind -eq 'XppCompile' }).Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($Plan.ErpOutputDirectory)) {
        if (-not (Test-Path -LiteralPath $Plan.ErpOutputDirectory -PathType Container)) {
            New-Item -ItemType Directory -Path $Plan.ErpOutputDirectory -Force | Out-Null
        }
    }

    $executed = [System.Collections.Generic.List[object]]::new()
    foreach ($step in @($Plan.Steps)) {
        $execArgs = @($step.Arguments)
        if ($step.Kind -eq 'PackageAddExternalXpp' -and -not [string]::IsNullOrWhiteSpace($step.ExpectedOutput)) {
            if (-not (Test-Path -LiteralPath $step.ExpectedOutput -PathType Leaf) -and (Test-Path -LiteralPath $Plan.ErpOutputDirectory -PathType Container)) {
                $pkgBase = [System.IO.Path]::GetFileNameWithoutExtension($step.ExpectedOutput)
                $pattern = '^{0}([_.-].*)?\.zip$' -f [regex]::Escape($pkgBase)
                $matched = @(Get-ChildItem -LiteralPath $Plan.ErpOutputDirectory -Filter '*.zip' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $pattern })
                if ($matched.Count -eq 1) {
                    $pathIdx = [array]::IndexOf($execArgs, '--path')
                    if ($pathIdx -ge 0 -and ($pathIdx + 1) -lt $execArgs.Count) {
                        $execArgs[$pathIdx + 1] = $matched[0].FullName
                    }
                }
            }
        }

        $workDir = if (-not [string]::IsNullOrWhiteSpace($step.WorkingDirectory)) { $step.WorkingDirectory } else { $Plan.OutputDirectory }
        if (-not (Test-Path -LiteralPath $workDir -PathType Container)) {
            New-Item -ItemType Directory -Path $workDir -Force | Out-Null
        }

        Push-Location -LiteralPath $workDir
        try {
            if ($null -ne $StepRunner) {
                $exitCode = & $StepRunner $step.Executable $execArgs $workDir $step
                if ($null -eq $exitCode) { $exitCode = 0 }
            } else {
                & $step.Executable @execArgs
                $exitCode = $LASTEXITCODE
            }
            if ($exitCode -ne 0) {
                throw "Step '$($step.Id)' failed with exit code $exitCode : $($step.DisplayCommand)"
            }
            $executed.Add([pscustomobject]@{
                Id               = $step.Id
                Kind             = $step.Kind
                Executable       = $step.Executable
                Arguments        = $execArgs
                WorkingDirectory = $workDir
                ExitCode         = $exitCode
            })
        } finally {
            Pop-Location
        }
    }

    return $executed.ToArray()
}

function Test-UnifiedPackageCompleteness {
    param(
        [Parameter(Mandatory)][pscustomobject]$Plan
    )

    $outDir = $Plan.OutputDirectory
    $missing = [System.Collections.Generic.List[string]]::new()

    if ([string]::IsNullOrWhiteSpace($outDir) -or -not (Test-Path -LiteralPath $outDir -PathType Container)) {
        throw "Unified package completeness check failed: output directory does not exist ('$outDir')."
    }

    # 1. Package Deployer .csproj project
    $csprojFiles = @(Get-ChildItem -LiteralPath $outDir -Filter '*.csproj' -File -ErrorAction SilentlyContinue)
    $csprojRaw = ''
    if ($csprojFiles.Count -eq 0) {
        $missing.Add("Missing Package Deployer project (*.csproj) in '$outDir'.")
    } else {
        $csprojRaw = ($csprojFiles | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
    }

    # 2. ImportConfig.xml (PkgAssets\ImportConfig.xml or ImportConfig.xml)
    $pkgAssetsDir = Join-Path $outDir 'PkgAssets'
    $pkgAssetsImportConfig = Join-Path $pkgAssetsDir 'ImportConfig.xml'
    $rootImportConfig = Join-Path $outDir 'ImportConfig.xml'
    $importConfigPath = if (Test-Path -LiteralPath $pkgAssetsImportConfig -PathType Leaf) {
        $pkgAssetsImportConfig
    } elseif (Test-Path -LiteralPath $rootImportConfig -PathType Leaf) {
        $rootImportConfig
    } else {
        ''
    }
    $importConfigRaw = ''
    if ([string]::IsNullOrWhiteSpace($importConfigPath)) {
        $missing.Add("Missing ImportConfig.xml (expected 'PkgAssets\ImportConfig.xml' or 'ImportConfig.xml') in '$outDir'.")
    } else {
        $importConfigRaw = Get-Content -LiteralPath $importConfigPath -Raw
    }

    # 3. Planned Dataverse solutions
    foreach ($s in @($Plan.Solutions)) {
        if ($s.HasCdsProj) {
            $cdsFileName = [System.IO.Path]::GetFileName($s.CdsProjPath)
            $hasRef = -not [string]::IsNullOrWhiteSpace($csprojRaw) -and (
                ($csprojRaw -match [regex]::Escape($s.CdsProjPath)) -or
                ($csprojRaw -match ("ProjectReference[^>]*Include\s*=\s*['""][^'""]*" + [regex]::Escape($cdsFileName) + "['""]"))
            )
            if (-not $hasRef) {
                $missing.Add("Missing .cdsproj ProjectReference for solution '$($s.Name)' ('$cdsFileName') in Package Deployer .csproj.")
            }
        } else {
            $expectedZip = if (-not [string]::IsNullOrWhiteSpace($s.ExpectedZipPath)) {
                $s.ExpectedZipPath
            } else {
                Join-Path $outDir ("$($s.Name)_$($Plan.PackageType).zip")
            }
            $zipName = [System.IO.Path]::GetFileName($expectedZip)
            $pkgAssetsZip = Join-Path $pkgAssetsDir $zipName
            $foundZip = if (Test-Path -LiteralPath $expectedZip -PathType Leaf) {
                $expectedZip
            } elseif (Test-Path -LiteralPath $pkgAssetsZip -PathType Leaf) {
                $pkgAssetsZip
            } else {
                ''
            }

            if ([string]::IsNullOrWhiteSpace($foundZip)) {
                $missing.Add("Missing Dataverse solution archive for '$($s.Name)': expected '$expectedZip' (or 'PkgAssets\$zipName').")
            } elseif ((Get-Item -LiteralPath $foundZip).Length -le 0) {
                $missing.Add("Dataverse solution archive for '$($s.Name)' is empty (0 bytes): '$foundZip'.")
            }

            $zipEsc = [regex]::Escape($zipName)
            $isReferenced = ($importConfigRaw -match $zipEsc) -or ($csprojRaw -match $zipEsc)
            if (-not $isReferenced) {
                $missing.Add("Dataverse solution '$($s.Name)' ('$zipName') is not referenced in ImportConfig.xml or Package Deployer .csproj.")
            }
        }
    }

    # 4. Planned X++ ERP external packages (unless -SkipXppCompile)
    if (-not $Plan.SkipXppCompile) {
        foreach ($m in @($Plan.XppModels)) {
            $expectedErpZip = if (-not [string]::IsNullOrWhiteSpace($m.ExpectedZipPath)) {
                $m.ExpectedZipPath
            } else {
                Join-Path $Plan.ErpOutputDirectory ("{0}.zip" -f $m.Package)
            }
            $erpZipName = [System.IO.Path]::GetFileName($expectedErpZip)
            $pkgAssetsErpZip = Join-Path $pkgAssetsDir $erpZipName
            $pkgPattern = '^{0}([_.-].*)?\.zip$' -f [regex]::Escape($m.Package)

            $foundErpZip = ''
            if (Test-Path -LiteralPath $expectedErpZip -PathType Leaf) {
                $foundErpZip = $expectedErpZip
            } elseif (Test-Path -LiteralPath $pkgAssetsErpZip -PathType Leaf) {
                $foundErpZip = $pkgAssetsErpZip
            } else {
                foreach ($searchDir in @($Plan.ErpOutputDirectory, $pkgAssetsDir, $outDir)) {
                    if (-not [string]::IsNullOrWhiteSpace($searchDir) -and (Test-Path -LiteralPath $searchDir -PathType Container)) {
                        $cand = Get-ChildItem -LiteralPath $searchDir -Filter '*.zip' -File -ErrorAction SilentlyContinue |
                            Where-Object { $_.Name -match $pkgPattern } |
                            Select-Object -First 1
                        if ($null -ne $cand) {
                            $foundErpZip = $cand.FullName
                            break
                        }
                    }
                }
            }

            $matchedErpName = if (-not [string]::IsNullOrWhiteSpace($foundErpZip)) {
                [System.IO.Path]::GetFileName($foundErpZip)
            } else {
                $erpZipName
            }

            if ([string]::IsNullOrWhiteSpace($foundErpZip)) {
                $missing.Add("Missing compiled X++ external package archive for '$($m.Package)': expected '$expectedErpZip'.")
            } elseif ((Get-Item -LiteralPath $foundErpZip).Length -le 0) {
                $missing.Add("Compiled X++ external package archive for '$($m.Package)' is empty (0 bytes): '$foundErpZip'.")
            }

            $erpEsc = [regex]::Escape($matchedErpName)
            $erpReferenced = ($importConfigRaw -match $erpEsc) -or ($csprojRaw -match $erpEsc)
            if (-not $erpReferenced) {
                $missing.Add("X++ external package '$($m.Package)' ('$matchedErpName') is not referenced in ImportConfig.xml or Package Deployer .csproj.")
            }
        }
    }

    if ($missing.Count -gt 0) {
        $details = ($missing | ForEach-Object { "  - $_" }) -join [Environment]::NewLine
        throw ("Unified package completeness check failed for '{0}' ({1} issue(s)):{2}{3}" -f $outDir, $missing.Count, [Environment]::NewLine, $details)
    }

    return [pscustomobject]@{
        IsComplete          = $true
        OutputDirectory     = $outDir
        CsProjPath          = $csprojFiles[0].FullName
        ImportConfigPath    = $importConfigPath
        VerifiedSolutions   = @($Plan.Solutions | ForEach-Object { $_.Name })
        VerifiedXppPackages = if ($Plan.SkipXppCompile) { @() } else { @($Plan.XppModels | ForEach-Object { $_.Package }) }
        Issues              = @()
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $plan = Resolve-UnifiedPackagePlan `
        -RepoRoot $_repoRoot `
        -ReleaseId $ReleaseId `
        -OutputDirectory $OutputDirectory `
        -PackageType $PackageType `
        -ExplicitSolutions $Solutions `
        -IncludeTestModels:$IncludeTestModels `
        -SkipXppCompile:$SkipXppCompile

    Write-Host "Unified Deployable Package Plan (F&O + Power Platform)"
    Write-Host "  Release ID       : $($plan.ReleaseId)"
    Write-Host "  Output Directory : $($plan.OutputDirectory)"
    Write-Host "  ERP Output Dir   : $($plan.ErpOutputDirectory)"
    Write-Host "  Solution Type    : $($plan.PackageType)"
    Write-Host "  Skip X++ Compile : $($plan.SkipXppCompile)"
    Write-Host "  X++ Packages(DAG): $(if ($plan.XppModels.Count) { ($plan.XppModels | ForEach-Object { "$($_.Package) [$($_.Models -join ', ')]" }) -join ' -> ' } else { '(none)' })"
    Write-Host "  PP Solutions     : $(if ($plan.Solutions.Count) { ($plan.Solutions | ForEach-Object { $_.Name + $(if ($_.HasCdsProj) { ' [.cdsproj]' } else { '' }) }) -join ', ' } else { '(none)' })"
    Write-Host "  DryRun           : $DryRun"
    Write-Host "  Planned commands :"
    foreach ($step in $plan.Steps) {
        Write-Host "    [$($step.Id)] $($step.DisplayCommand)"
    }

    if (-not $DryRun) {
        $null = Invoke-UnifiedPackagePlanSteps -Plan $plan
        $completeness = Test-UnifiedPackageCompleteness -Plan $plan
        Write-Host "Unified package built and verified complete at: $($completeness.OutputDirectory)"
    }
}
