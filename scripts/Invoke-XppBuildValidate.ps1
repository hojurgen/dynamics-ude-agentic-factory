<#
.SYNOPSIS
  Compiles an X++ custom model (and optional companion SysTest model) and runs best-practice checks locally.
.DESCRIPTION
  Automates the local UDE agent build-and-validate workflow using LabelC.exe, xppc.exe, and xppbp.exe
  from <D365_REF_METADATA>\bin:
  1. Loads missing D365_* variables from .env.local without overwriting already-set environment variables.
  2. Validates required metadata paths and guarantees D365_CUSTOM_METADATA is never equal to or inside
     D365_REF_METADATA (reference metadata is strictly read-only; -compilermetadata always targets custom metadata).
  3. Runs LabelC.exe when AxLabelFile descriptors exist in the model.
  4. Runs xppc.exe with -output and -log under $env:TEMP (outside the repository), ignoring only the documented
     baseline AttributeBasedPricing external reference warning when counting custom warnings.
  5. Runs xppbp.exe -all on the model.
  6. Unless -SkipTestModel is specified, detects and compiles/checks the companion SysTest model (staging the
     compiled main-model output into a temporary <StageRoot>\<Package>\bin reference folder).
  7. Prints a summary table and exits 0 only when all steps pass; cleans up temporary folders and
     <D365_CUSTOM_METADATA>\<Package>\Resources in a finally block.
.PARAMETER EnvFile
  Path to the local environment file. Defaults to .env.local at the repository root.
.PARAMETER Package
  X++ package (module) name. Defaults to D365_PACKAGE from the environment or EnvFile.
.PARAMETER Model
  X++ model name. Defaults to D365_MODEL from the environment or EnvFile.
.PARAMETER TestPackage
  Companion SysTest package name. Defaults to "<Package>Test" if its Descriptor folder exists under custom metadata.
.PARAMETER TestModel
  Companion SysTest model name. Defaults to "<Model>Test".
.PARAMETER SkipTestModel
  Skip compiling and checking the companion SysTest package.
.PARAMETER Incremental
  Pass -incremental to xppc.exe to compile only changed elements.
.PARAMETER FailOnBpWarnings
  Fail with exit code 1 when xppbp.exe reports any warnings or errors. Defaults to $true.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-XppBuildValidate.ps1
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-XppBuildValidate.ps1 -Incremental -SkipTestModel
#>
[CmdletBinding()]
param(
    [string]$EnvFile = (Join-Path (Split-Path $PSScriptRoot -Parent) '.env.local'),
    [string]$Package,
    [string]$Model,
    [string]$TestPackage,
    [string]$TestModel,
    [switch]$AllModels,
    [switch]$SkipTestModel,
    [switch]$Incremental,
    [switch]$FailOnBpWarnings = $true
)

$ErrorActionPreference = 'Stop'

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

function Test-PathEqualOrInside {
    param(
        [Parameter(Mandatory)][string]$CandidatePath,
        [Parameter(Mandatory)][string]$ParentPath
    )

    $candidateFull = [System.IO.Path]::GetFullPath($CandidatePath).TrimEnd('\', '/')
    $parentFull = [System.IO.Path]::GetFullPath($ParentPath).TrimEnd('\', '/')
    if ([string]::Equals($candidateFull, $parentFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }
    $prefix = $parentFull + [System.IO.Path]::DirectorySeparatorChar
    return $candidateFull.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Resolve-XppBuildConfig {
    param(
        [string]$EnvFilePath,
        [string]$PackageName,
        [string]$ModelName,
        [string]$TestPackageName,
        [string]$TestModelName,
        [switch]$SkipTest,
        [hashtable]$ProcessEnv
    )

    $dotEnv = Read-DotEnvFile -Path $EnvFilePath

    $refMetadata = Get-MergedConfigValue -Name 'D365_REF_METADATA' -DotEnv $dotEnv -ProcessEnv $ProcessEnv
    $customMetadata = Get-MergedConfigValue -Name 'D365_CUSTOM_METADATA' -DotEnv $dotEnv -ProcessEnv $ProcessEnv
    if ([string]::IsNullOrWhiteSpace($customMetadata) -and -not [string]::IsNullOrWhiteSpace($EnvFilePath)) {
        $cfgDir = Split-Path -Path $EnvFilePath -Parent
        $cfgPath = if ($cfgDir) { Join-Path $cfgDir 'factory.config.yaml' } else { '' }
        if ($cfgPath -and (Test-Path -LiteralPath $cfgPath -PathType Leaf)) {
            $cfgRaw = Get-Content -LiteralPath $cfgPath -Raw
            if ($cfgRaw -match "(?m)^\s*custom_metadata_path:\s*['""]?([^'""#\r\n]+?)['""]?\s*(?:#.*)?$") {
                $rel = $Matches[1].Trim()
                if (-not [string]::IsNullOrWhiteSpace($rel)) {
                    $cand = if ([System.IO.Path]::IsPathRooted($rel)) { $rel } else { Join-Path $cfgDir ($rel -replace '/', '\') }
                    if (Test-Path -LiteralPath $cand -PathType Container) { $customMetadata = $cand }
                }
            }
        }
    }
    $extraRefRaw = Get-MergedConfigValue -Name 'D365_EXTRA_REF_METADATA' -DotEnv $dotEnv -ProcessEnv $ProcessEnv

    $resolvedPackage = if (-not [string]::IsNullOrWhiteSpace($PackageName)) {
        $PackageName.Trim()
    } else {
        Get-MergedConfigValue -Name 'D365_PACKAGE' -DotEnv $dotEnv -ProcessEnv $ProcessEnv
    }

    $resolvedModel = if (-not [string]::IsNullOrWhiteSpace($ModelName)) {
        $ModelName.Trim()
    } else {
        Get-MergedConfigValue -Name 'D365_MODEL' -DotEnv $dotEnv -ProcessEnv $ProcessEnv
    }

    $missing = [System.Collections.Generic.List[string]]::new()
    if ([string]::IsNullOrWhiteSpace($refMetadata)) { $missing.Add('D365_REF_METADATA') }
    if ([string]::IsNullOrWhiteSpace($customMetadata)) { $missing.Add('D365_CUSTOM_METADATA') }
    if ([string]::IsNullOrWhiteSpace($resolvedPackage)) { $missing.Add('D365_PACKAGE (or -Package)') }
    if ([string]::IsNullOrWhiteSpace($resolvedModel)) { $missing.Add('D365_MODEL (or -Model)') }
    if ($missing.Count -gt 0) {
        throw ("Missing required configuration: {0}. Set them in the environment, in '{1}', or via parameters." -f ($missing -join ', '), $EnvFilePath)
    }

    if (-not (Test-Path -LiteralPath $refMetadata -PathType Container)) {
        throw "D365_REF_METADATA folder does not exist: '$refMetadata'."
    }
    if (-not (Test-Path -LiteralPath $customMetadata -PathType Container)) {
        throw "D365_CUSTOM_METADATA folder does not exist: '$customMetadata'."
    }

    $refFull = [System.IO.Path]::GetFullPath($refMetadata).TrimEnd('\', '/')
    $customFull = [System.IO.Path]::GetFullPath($customMetadata).TrimEnd('\', '/')
    if (Test-PathEqualOrInside -CandidatePath $customFull -ParentPath $refFull) {
        throw "D365_CUSTOM_METADATA ('$customFull') must not be equal to or inside D365_REF_METADATA ('$refFull'). Reference metadata is read-only."
    }

    $extraRefs = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($extraRefRaw)) {
        foreach ($part in ($extraRefRaw -split ';')) {
            $trimmed = $part.Trim()
            if ([string]::IsNullOrWhiteSpace($trimmed)) { continue }
            if (-not (Test-Path -LiteralPath $trimmed -PathType Container)) {
                throw "D365_EXTRA_REF_METADATA folder does not exist: '$trimmed'."
            }
            $extraRefs.Add([System.IO.Path]::GetFullPath($trimmed).TrimEnd('\', '/'))
        }
    }

    $pkgDir = Join-Path $customFull $resolvedPackage
    $pkgDescriptor = Join-Path $pkgDir 'Descriptor'
    if (-not (Test-Path -LiteralPath $pkgDescriptor -PathType Container)) {
        throw "Package descriptor folder not found: '$pkgDescriptor'."
    }
    $pkgModelDir = Join-Path $pkgDir $resolvedModel
    if (-not (Test-Path -LiteralPath $pkgModelDir -PathType Container)) {
        throw "Model folder not found: '$pkgModelDir'."
    }

    $resolvedTestPackage = $null
    $resolvedTestModel = $null
    if (-not $SkipTest) {
        if (-not [string]::IsNullOrWhiteSpace($TestPackageName)) {
            $candidatePkg = $TestPackageName.Trim()
            $candidateDesc = Join-Path (Join-Path $customFull $candidatePkg) 'Descriptor'
            if (-not (Test-Path -LiteralPath $candidateDesc -PathType Container)) {
                throw "Test package descriptor folder not found: '$candidateDesc'."
            }
            $resolvedTestPackage = $candidatePkg
        } else {
            $candidatePkg = "${resolvedPackage}Test"
            $candidateDesc = Join-Path (Join-Path $customFull $candidatePkg) 'Descriptor'
            if (Test-Path -LiteralPath $candidateDesc -PathType Container) {
                $resolvedTestPackage = $candidatePkg
            }
        }

        if ($null -ne $resolvedTestPackage) {
            $resolvedTestModel = if (-not [string]::IsNullOrWhiteSpace($TestModelName)) {
                $TestModelName.Trim()
            } else {
                "${resolvedModel}Test"
            }
            $testModelDir = Join-Path (Join-Path $customFull $resolvedTestPackage) $resolvedTestModel
            if (-not (Test-Path -LiteralPath $testModelDir -PathType Container)) {
                throw "Test model folder not found: '$testModelDir'."
            }
        }
    }

    $binDir = Join-Path $refFull 'bin'
    $xppcExe = Join-Path $binDir 'xppc.exe'
    $xppbpExe = Join-Path $binDir 'xppbp.exe'
    $labelCExe = Join-Path $binDir 'LabelC.exe'
    if (-not (Test-Path -LiteralPath $xppcExe -PathType Leaf)) {
        throw "xppc.exe not found at '$xppcExe'. Verify D365_REF_METADATA points to extracted UDE metadata."
    }
    if (-not (Test-Path -LiteralPath $xppbpExe -PathType Leaf)) {
        throw "xppbp.exe not found at '$xppbpExe'. Verify D365_REF_METADATA points to extracted UDE metadata."
    }

    return [pscustomobject]@{
        RefMetadata      = $refFull
        CustomMetadata   = $customFull
        ExtraRefMetadata = @($extraRefs)
        Package          = $resolvedPackage
        Model            = $resolvedModel
        TestPackage      = $resolvedTestPackage
        TestModel        = $resolvedTestModel
        BinDir           = $binDir
        XppcExe          = $xppcExe
        XppBpExe         = $xppbpExe
        LabelCExe        = $labelCExe
    }
}

function ConvertFrom-XppcLog {
    param([string[]]$Lines)

    $errors = 0
    $rawWarnings = 0
    $hasErrorsLine = $false
    $hasWarningsLine = $false
    $ignoredBaseline = 0
    $diagnostics = [System.Collections.Generic.List[string]]::new()

    foreach ($line in @($Lines)) {
        if ($null -eq $line) { continue }
        if ($line -match '^\s*Errors:\s*(\d+)\s*$') {
            $errors = [int]$Matches[1]
            $hasErrorsLine = $true
            continue
        }
        if ($line -match '^\s*Warnings:\s*(\d+)\s*$') {
            $rawWarnings = [int]$Matches[1]
            $hasWarningsLine = $true
            continue
        }
        if ($line -match 'ExternalReference\s+Warning' -and $line -match 'AttributeBasedPricing') {
            $ignoredBaseline++
            continue
        }
        if ($line -match '(?i)(Compile\s+Error:|Error:|Warning:)') {
            $diagnostics.Add($line)
        }
    }

    $customWarnings = [math]::Max(0, $rawWarnings - $ignoredBaseline)
    return [pscustomobject]@{
        Errors                  = $errors
        Warnings                = $customWarnings
        RawWarnings             = $rawWarnings
        IgnoredBaselineWarnings = $ignoredBaseline
        HasSummary              = ($hasErrorsLine -and $hasWarningsLine)
        Diagnostics             = @($diagnostics)
    }
}

function ConvertFrom-XppBpOutput {
    param([string[]]$Lines)

    $errors = 0
    $warnings = 0
    $hasErrorsLine = $false
    $hasWarningsLine = $false
    $diagnostics = [System.Collections.Generic.List[string]]::new()

    foreach ($line in @($Lines)) {
        if ($null -eq $line) { continue }
        if ($line -match '^\s*Errors:\s*(\d+)\s*$') {
            $errors = [int]$Matches[1]
            $hasErrorsLine = $true
            continue
        }
        if ($line -match '^\s*Warnings:\s*(\d+)\s*$') {
            $warnings = [int]$Matches[1]
            $hasWarningsLine = $true
            continue
        }
        if ($line -match '(?i)(BestPractices\s+(Warning|Error):|^\s*Error:)') {
            $diagnostics.Add($line)
        }
    }

    return [pscustomobject]@{
        Errors      = $errors
        Warnings    = $warnings
        HasSummary  = ($hasErrorsLine -and $hasWarningsLine)
        Diagnostics = @($diagnostics)
    }
}

function Test-HasLabelFiles {
    param(
        [Parameter(Mandatory)][string]$CustomMetadata,
        [Parameter(Mandatory)][string]$PackageName,
        [Parameter(Mandatory)][string]$ModelName
    )

    $labelDir = Join-Path (Join-Path (Join-Path $CustomMetadata $PackageName) $ModelName) 'AxLabelFile'
    if (-not (Test-Path -LiteralPath $labelDir -PathType Container)) {
        return $false
    }
    $xmlFiles = @(Get-ChildItem -LiteralPath $labelDir -Filter '*.xml' -File -ErrorAction SilentlyContinue)
    return ($xmlFiles.Count -gt 0)
}

function Get-XppBpStepStatus {
    param(
        [int]$ExitCode,
        [int]$Errors,
        [int]$Warnings,
        [bool]$HasSummary,
        [bool]$FailOnWarnings
    )

    if ($ExitCode -ne 0 -or $Errors -gt 0 -or -not $HasSummary) {
        return 'Fail'
    }
    if ($Warnings -gt 0) {
        if ($FailOnWarnings) { return 'Fail' }
        return 'Warn'
    }
    return 'Pass'
}

function Get-XppcStepStatus {
    param(
        [int]$ExitCode,
        [int]$Errors,
        [int]$Warnings,
        [bool]$HasSummary
    )

    if ($ExitCode -ne 0 -or $Errors -gt 0 -or -not $HasSummary) {
        return 'Fail'
    }
    if ($Warnings -gt 0) {
        return 'Warn'
    }
    return 'Pass'
}

function Resolve-XppModelBuildOrder {
    param(
        [Parameter(Mandatory)][string]$CustomMetadata,
        [switch]$ExcludeTestModels
    )

    if (-not (Test-Path -LiteralPath $CustomMetadata -PathType Container)) {
        throw "Custom metadata folder does not exist: '$CustomMetadata'."
    }
    $nodes = @{}
    foreach ($pkgDir in (Get-ChildItem -LiteralPath $CustomMetadata -Directory | Sort-Object Name)) {
        $descDir = Join-Path $pkgDir.FullName 'Descriptor'
        if (-not (Test-Path -LiteralPath $descDir -PathType Container)) { continue }
        foreach ($desc in (Get-ChildItem -LiteralPath $descDir -Filter '*.xml' -File | Sort-Object Name)) {
            [xml]$xml = Get-Content -LiteralPath $desc.FullName -Raw
            $pkgName = ([string]$xml.AxModelInfo.ModelModule).Trim()
            $mdlName = ([string]$xml.AxModelInfo.Name).Trim()
            if ([string]::IsNullOrWhiteSpace($pkgName) -or [string]::IsNullOrWhiteSpace($mdlName)) { continue }
            $isTestModel = ($mdlName -match 'Test$')
            if ($ExcludeTestModels -and $isTestModel) { continue }
            $refs = @(
                $xml.AxModelInfo.ModuleReferences.ChildNodes |
                    ForEach-Object { ([string]$_.InnerText).Trim() } |
                    Where-Object {
                        -not [string]::IsNullOrWhiteSpace($_) -and
                        -not [string]::Equals($_, $pkgName, [System.StringComparison]::OrdinalIgnoreCase)
                    }
            )

            if (-not $nodes.ContainsKey($pkgName)) {
                $modelsList = [System.Collections.Generic.List[string]]::new()
                $modelsList.Add($mdlName)
                $refList = [System.Collections.Generic.List[string]]::new()
                foreach ($r in $refs) {
                    if (-not ($refList | Where-Object { [string]::Equals($_, $r, [System.StringComparison]::OrdinalIgnoreCase) })) {
                        $refList.Add($r)
                    }
                }
                $nodes[$pkgName] = [pscustomobject]@{
                    Package    = $pkgName
                    Model      = $mdlName
                    Models     = $modelsList
                    IsTest     = $isTestModel
                    References = $refList
                }
            } else {
                $existing = $nodes[$pkgName]
                if (-not ($existing.Models | Where-Object { [string]::Equals($_, $mdlName, [System.StringComparison]::OrdinalIgnoreCase) })) {
                    $existing.Models.Add($mdlName)
                }
                $existing.IsTest = ($existing.IsTest -and $isTestModel)
                foreach ($r in $refs) {
                    if (-not ($existing.References | Where-Object { [string]::Equals($_, $r, [System.StringComparison]::OrdinalIgnoreCase) })) {
                        $existing.References.Add($r)
                    }
                }
            }
        }
    }

    # Finalize References as string arrays while preserving Models as List[string]
    foreach ($k in @($nodes.Keys)) {
        $nodes[$k].References = @($nodes[$k].References)
    }

    $visited = @{}
    $ordered = [System.Collections.Generic.List[object]]::new()
    $visit = $null
    $visit = {
        param([string]$key)
        if ($visited[$key] -eq 'done') { return }
        if ($visited[$key] -eq 'visiting') {
            throw "Circular X++ module dependency detected involving package '$key'."
        }
        $visited[$key] = 'visiting'
        foreach ($r in $nodes[$key].References) {
            if ($nodes.ContainsKey($r)) { & $visit $r }
        }
        $visited[$key] = 'done'
        $ordered.Add($nodes[$key])
    }

    # Build non-test models first in topological order, then test models
    $sortedKeys = @($nodes.Keys | Sort-Object { $nodes[$_].IsTest }, { $_ })
    foreach ($k in $sortedKeys) { & $visit $k }
    return $ordered.ToArray()
}

if ($MyInvocation.InvocationName -ne '.') {
    $config = Resolve-XppBuildConfig `
        -EnvFilePath $EnvFile `
        -PackageName $Package `
        -ModelName $Model `
        -TestPackageName $TestPackage `
        -TestModelName $TestModel `
        -SkipTest:$SkipTestModel

    if ($AllModels) {
        $dag = @(Resolve-XppModelBuildOrder -CustomMetadata $config.CustomMetadata -ExcludeTestModels:$SkipTestModel)
        Write-Host ("Multi-Model X++ Build Order (DAG): {0}" -f (($dag | ForEach-Object { $_.Package }) -join ' -> '))
        $dagResults = [System.Collections.Generic.List[object]]::new()
        $dagRoot = Join-Path $env:TEMP ('xpp-dag-' + [guid]::NewGuid().ToString('N'))
        $stageRoot = Join-Path $dagRoot 'stage'
        $dagCleanup = [System.Collections.Generic.List[string]]::new()
        try {
            New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null
            foreach ($node in $dag) {
                $pkg = $node.Package
                $pkgModels = if ($node.Models -and $node.Models.Count -gt 0) { @($node.Models) } else { @($node.Model) }
                $hasLabels = $false
                foreach ($mdl in $pkgModels) {
                    if (Test-HasLabelFiles -CustomMetadata $config.CustomMetadata -PackageName $pkg -ModelName $mdl) {
                        $hasLabels = $true
                        break
                    }
                }
                if ($hasLabels) {
                    $dagCleanup.Add((Join-Path (Join-Path $config.CustomMetadata $pkg) 'Resources'))
                    & $config.LabelCExe "-Metadata=$($config.CustomMetadata)" "-Output=$(Join-Path $config.CustomMetadata $pkg)" "-ModelModule=$pkg" "-OutLog=$(Join-Path $dagRoot "$pkg-lbl-out.log")" "-ErrLog=$(Join-Path $dagRoot "$pkg-lbl-err.log")" | Out-Null
                    $dagResults.Add([pscustomobject]@{ Tool = 'LabelC'; Module = $pkg; ExitCode = $LASTEXITCODE; Errors = if ($LASTEXITCODE -ne 0) { 1 } else { 0 }; Warnings = 0; Status = if ($LASTEXITCODE -eq 0) { 'Pass' } else { 'Fail' } })
                }
                $outDir = Join-Path $dagRoot "$pkg-out"
                $logFile = Join-Path $dagRoot "$pkg-xppc.log"
                $xArgs = [System.Collections.Generic.List[string]]::new()
                $xArgs.Add("-metadata=$($config.CustomMetadata)")
                $xArgs.Add("-compilermetadata=$($config.CustomMetadata)")
                $xArgs.Add("-referenceFolder=$($config.RefMetadata)")
                $xArgs.Add("-referenceFolder=$stageRoot")
                foreach ($er in $config.ExtraRefMetadata) { $xArgs.Add("-referenceFolder=$er") }
                $xArgs.Add("-modelmodule=$pkg")
                $xArgs.Add("-output=$outDir")
                $xArgs.Add("-log=$logFile")
                if ($Incremental) { $xArgs.Add('-incremental') }
                Write-Host ("Running xppc for $pkg ({0})..." -f ($pkgModels -join ', '))
                & $config.XppcExe @xArgs | Out-Null
                $xExit = $LASTEXITCODE
                $parsed = ConvertFrom-XppcLog -Lines (if (Test-Path -LiteralPath $logFile) { Get-Content -LiteralPath $logFile } else { @() })
                $xStat = Get-XppcStepStatus -ExitCode $xExit -Errors $parsed.Errors -Warnings $parsed.Warnings -HasSummary $parsed.HasSummary
                $dagResults.Add([pscustomobject]@{ Tool = 'xppc'; Module = $pkg; ExitCode = $xExit; Errors = $parsed.Errors; Warnings = $parsed.Warnings; Status = $xStat })
                if ($xStat -eq 'Fail') { break }
                if (Test-Path -LiteralPath $outDir) {
                    $stageBin = Join-Path (Join-Path $stageRoot $pkg) 'bin'
                    New-Item -ItemType Directory -Path $stageBin -Force | Out-Null
                    Copy-Item -Path (Join-Path $outDir '*') -Destination $stageBin -Recurse -Force -ErrorAction SilentlyContinue
                }
                $bpFailed = $false
                foreach ($mdl in $pkgModels) {
                    $bpOut = @(& $config.XppBpExe "-metadata=$($config.CustomMetadata)" "-module=$pkg" "-model=$mdl" "-packagesRoot=$($config.RefMetadata)" "-compilerMetadata=$($config.CustomMetadata)" '-all' 2>&1 | ForEach-Object { "$_" })
                    $bpExit = $LASTEXITCODE
                    $bpParsed = ConvertFrom-XppBpOutput -Lines $bpOut
                    $bpStat = Get-XppBpStepStatus -ExitCode $bpExit -Errors $bpParsed.Errors -Warnings $bpParsed.Warnings -HasSummary $bpParsed.HasSummary -FailOnWarnings ([bool]$FailOnBpWarnings)
                    $dagResults.Add([pscustomobject]@{ Tool = 'xppbp'; Module = "$pkg/$mdl"; ExitCode = $bpExit; Errors = $bpParsed.Errors; Warnings = $bpParsed.Warnings; Status = $bpStat })
                    if ($bpStat -eq 'Fail') { $bpFailed = $true; break }
                }
                if ($bpFailed) { break }
            }
        } finally {
            foreach ($d in $dagCleanup) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } }
            if (Test-Path -LiteralPath $dagRoot) { Remove-Item -LiteralPath $dagRoot -Recurse -Force -ErrorAction SilentlyContinue }
        }
        ($dagResults | Format-Table -Property Tool, Module, ExitCode, Errors, Warnings, Status -AutoSize | Out-String).TrimEnd() | Write-Host
        if (@($dagResults | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0) { exit 1 }
        exit 0
    }

    $results = [System.Collections.Generic.List[object]]::new()
    $runRoot = Join-Path $env:TEMP ('xpp-build-' + [guid]::NewGuid().ToString('N'))
    $cleanupResourcesDirs = [System.Collections.Generic.List[string]]::new()

    try {
        New-Item -ItemType Directory -Path $runRoot -Force | Out-Null

        # 1. Compile custom label files if AxLabelFile descriptors exist
        $mainResourcesDir = Join-Path (Join-Path $config.CustomMetadata $config.Package) 'Resources'
        if (Test-HasLabelFiles -CustomMetadata $config.CustomMetadata -PackageName $config.Package -ModelName $config.Model) {
            if (-not (Test-Path -LiteralPath $config.LabelCExe -PathType Leaf)) {
                throw "LabelC.exe not found at '$($config.LabelCExe)'."
            }
            $cleanupResourcesDirs.Add($mainResourcesDir)

            $lblOutLog = Join-Path $runRoot "$($config.Package)-labelc-out.log"
            $lblErrLog = Join-Path $runRoot "$($config.Package)-labelc-err.log"
            $labelArgs = @(
                "-Metadata=$($config.CustomMetadata)",
                "-Output=$(Join-Path $config.CustomMetadata $config.Package)",
                "-ModelModule=$($config.Package)",
                "-OutLog=$lblOutLog",
                "-ErrLog=$lblErrLog"
            )
            Write-Host "Running LabelC for $($config.Package)..."
            $labelConsole = @(& $config.LabelCExe @labelArgs 2>&1 | ForEach-Object { "$_" })
            $labelExit = $LASTEXITCODE
            $errLines = if (Test-Path -LiteralPath $lblErrLog -PathType Leaf) {
                @(Get-Content -LiteralPath $lblErrLog | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            } else { @() }
            $labelErrors = if ($labelExit -ne 0 -or $errLines.Count -gt 0) { [math]::Max(1, $errLines.Count) } else { 0 }
            $labelStatus = if ($labelExit -eq 0 -and $labelErrors -eq 0) { 'Pass' } else { 'Fail' }
            $results.Add([pscustomobject]@{
                Tool     = 'LabelC'
                Module   = $config.Package
                ExitCode = $labelExit
                Errors   = $labelErrors
                Warnings = 0
                Status   = $labelStatus
            })
            if ($labelStatus -eq 'Fail') {
                foreach ($line in $errLines) { Write-Host "  [LabelC] $line" }
                if ($errLines.Count -eq 0) {
                    foreach ($line in $labelConsole) { Write-Host "  [LabelC] $line" }
                }
            }
        }

        # 2. Compile main package with xppc (-compilermetadata ALWAYS targets custom metadata)
        $outMain = Join-Path $runRoot "$($config.Package)-out"
        $logMain = Join-Path $runRoot "$($config.Package)-xppc.log"
        $xppcMainArgs = [System.Collections.Generic.List[string]]::new()
        $xppcMainArgs.Add("-metadata=$($config.CustomMetadata)")
        $xppcMainArgs.Add("-compilermetadata=$($config.CustomMetadata)")
        $xppcMainArgs.Add("-referenceFolder=$($config.RefMetadata)")
        foreach ($extraRef in $config.ExtraRefMetadata) {
            $xppcMainArgs.Add("-referenceFolder=$extraRef")
        }
        $xppcMainArgs.Add("-modelmodule=$($config.Package)")
        $xppcMainArgs.Add("-output=$outMain")
        $xppcMainArgs.Add("-log=$logMain")
        if ($Incremental) { $xppcMainArgs.Add('-incremental') }

        Write-Host "Running xppc for $($config.Package)..."
        $xppcMainConsole = @(& $config.XppcExe @xppcMainArgs 2>&1 | ForEach-Object { "$_" })
        $xppcMainExit = $LASTEXITCODE
        $mainLogLines = if (Test-Path -LiteralPath $logMain -PathType Leaf) { Get-Content -LiteralPath $logMain } else { @() }
        $mainParsed = ConvertFrom-XppcLog -Lines $mainLogLines
        $mainXppcStatus = Get-XppcStepStatus -ExitCode $xppcMainExit -Errors $mainParsed.Errors -Warnings $mainParsed.Warnings -HasSummary $mainParsed.HasSummary
        $results.Add([pscustomobject]@{
            Tool     = 'xppc'
            Module   = $config.Package
            ExitCode = $xppcMainExit
            Errors   = $mainParsed.Errors
            Warnings = $mainParsed.Warnings
            Status   = $mainXppcStatus
        })
        if ($mainParsed.Diagnostics.Count -gt 0) {
            foreach ($line in $mainParsed.Diagnostics) { Write-Host "  [xppc/$($config.Package)] $line" }
        } elseif ($mainXppcStatus -eq 'Fail') {
            foreach ($line in ($xppcMainConsole | Select-Object -Last 20)) { Write-Host "  [xppc/$($config.Package)] $line" }
        }

        # 3. Best-practice checks on main model
        $bpMainArgs = @(
            "-metadata=$($config.CustomMetadata)",
            "-module=$($config.Package)",
            "-model=$($config.Model)",
            "-packagesRoot=$($config.RefMetadata)",
            "-compilerMetadata=$($config.CustomMetadata)",
            '-all'
        )
        Write-Host "Running xppbp -all for $($config.Package)/$($config.Model)..."
        $bpMainOut = @(& $config.XppBpExe @bpMainArgs 2>&1 | ForEach-Object { "$_" })
        $bpMainExit = $LASTEXITCODE
        $bpMainParsed = ConvertFrom-XppBpOutput -Lines $bpMainOut
        $bpMainStatus = Get-XppBpStepStatus `
            -ExitCode $bpMainExit `
            -Errors $bpMainParsed.Errors `
            -Warnings $bpMainParsed.Warnings `
            -HasSummary $bpMainParsed.HasSummary `
            -FailOnWarnings ([bool]$FailOnBpWarnings)
        $results.Add([pscustomobject]@{
            Tool     = 'xppbp'
            Module   = $config.Package
            ExitCode = $bpMainExit
            Errors   = $bpMainParsed.Errors
            Warnings = $bpMainParsed.Warnings
            Status   = $bpMainStatus
        })
        if ($bpMainParsed.Diagnostics.Count -gt 0) {
            foreach ($line in $bpMainParsed.Diagnostics) { Write-Host "  [xppbp/$($config.Package)] $line" }
        } elseif ($bpMainStatus -eq 'Fail') {
            foreach ($line in ($bpMainOut | Select-Object -Last 20)) { Write-Host "  [xppbp/$($config.Package)] $line" }
        }

        # 4. Companion SysTest model (if present and not skipped)
        if ($null -ne $config.TestPackage) {
            if ($mainXppcStatus -eq 'Fail' -or -not (Test-Path -LiteralPath $outMain -PathType Container)) {
                Write-Host "Skipping $($config.TestPackage) because main compilation of $($config.Package) failed."
                $results.Add([pscustomobject]@{
                    Tool     = 'xppc'
                    Module   = $config.TestPackage
                    ExitCode = -1
                    Errors   = 1
                    Warnings = 0
                    Status   = 'Fail'
                })
            } else {
                if (Test-HasLabelFiles -CustomMetadata $config.CustomMetadata -PackageName $config.TestPackage -ModelName $config.TestModel) {
                    if (-not (Test-Path -LiteralPath $config.LabelCExe -PathType Leaf)) {
                        throw "LabelC.exe not found at '$($config.LabelCExe)'."
                    }
                    $testResourcesDir = Join-Path (Join-Path $config.CustomMetadata $config.TestPackage) 'Resources'
                    $cleanupResourcesDirs.Add($testResourcesDir)

                    $testLblOutLog = Join-Path $runRoot "$($config.TestPackage)-labelc-out.log"
                    $testLblErrLog = Join-Path $runRoot "$($config.TestPackage)-labelc-err.log"
                    $testLabelArgs = @(
                        "-Metadata=$($config.CustomMetadata)",
                        "-Output=$(Join-Path $config.CustomMetadata $config.TestPackage)",
                        "-ModelModule=$($config.TestPackage)",
                        "-OutLog=$testLblOutLog",
                        "-ErrLog=$testLblErrLog"
                    )
                    Write-Host "Running LabelC for $($config.TestPackage)..."
                    $testLabelConsole = @(& $config.LabelCExe @testLabelArgs 2>&1 | ForEach-Object { "$_" })
                    $testLabelExit = $LASTEXITCODE
                    $testErrLines = if (Test-Path -LiteralPath $testLblErrLog -PathType Leaf) {
                        @(Get-Content -LiteralPath $testLblErrLog | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    } else { @() }
                    $testLabelErrors = if ($testLabelExit -ne 0 -or $testErrLines.Count -gt 0) { [math]::Max(1, $testErrLines.Count) } else { 0 }
                    $testLabelStatus = if ($testLabelExit -eq 0 -and $testLabelErrors -eq 0) { 'Pass' } else { 'Fail' }
                    $results.Add([pscustomobject]@{
                        Tool     = 'LabelC'
                        Module   = $config.TestPackage
                        ExitCode = $testLabelExit
                        Errors   = $testLabelErrors
                        Warnings = 0
                        Status   = $testLabelStatus
                    })
                    if ($testLabelStatus -eq 'Fail') {
                        foreach ($line in $testErrLines) { Write-Host "  [LabelC] $line" }
                        if ($testErrLines.Count -eq 0) {
                            foreach ($line in $testLabelConsole) { Write-Host "  [LabelC] $line" }
                        }
                    }
                }

                # Stage compiled main package assembly into $stage\<Package>\bin
                $stageRoot = Join-Path $runRoot 'stage'
                $stagePkgBin = Join-Path (Join-Path $stageRoot $config.Package) 'bin'
                New-Item -ItemType Directory -Path $stagePkgBin -Force | Out-Null
                Copy-Item -Path (Join-Path $outMain '*') -Destination $stagePkgBin -Recurse -Force

                $outTest = Join-Path $runRoot "$($config.TestPackage)-out"
                $logTest = Join-Path $runRoot "$($config.TestPackage)-xppc.log"
                $xppcTestArgs = [System.Collections.Generic.List[string]]::new()
                $xppcTestArgs.Add("-metadata=$($config.CustomMetadata)")
                $xppcTestArgs.Add("-compilermetadata=$($config.CustomMetadata)")
                $xppcTestArgs.Add("-referenceFolder=$stageRoot")
                $xppcTestArgs.Add("-referenceFolder=$($config.RefMetadata)")
                $xppcTestArgs.Add("-referenceFolder=$($config.CustomMetadata)")
                foreach ($extraRef in $config.ExtraRefMetadata) {
                    $xppcTestArgs.Add("-referenceFolder=$extraRef")
                }
                $xppcTestArgs.Add("-modelmodule=$($config.TestPackage)")
                $xppcTestArgs.Add("-output=$outTest")
                $xppcTestArgs.Add("-log=$logTest")
                if ($Incremental) { $xppcTestArgs.Add('-incremental') }

                Write-Host "Running xppc for $($config.TestPackage)..."
                $xppcTestConsole = @(& $config.XppcExe @xppcTestArgs 2>&1 | ForEach-Object { "$_" })
                $xppcTestExit = $LASTEXITCODE
                $testLogLines = if (Test-Path -LiteralPath $logTest -PathType Leaf) { Get-Content -LiteralPath $logTest } else { @() }
                $testParsed = ConvertFrom-XppcLog -Lines $testLogLines
                $testXppcStatus = Get-XppcStepStatus -ExitCode $xppcTestExit -Errors $testParsed.Errors -Warnings $testParsed.Warnings -HasSummary $testParsed.HasSummary
                $results.Add([pscustomobject]@{
                    Tool     = 'xppc'
                    Module   = $config.TestPackage
                    ExitCode = $xppcTestExit
                    Errors   = $testParsed.Errors
                    Warnings = $testParsed.Warnings
                    Status   = $testXppcStatus
                })
                if ($testParsed.Diagnostics.Count -gt 0) {
                    foreach ($line in $testParsed.Diagnostics) { Write-Host "  [xppc/$($config.TestPackage)] $line" }
                } elseif ($testXppcStatus -eq 'Fail') {
                    foreach ($line in ($xppcTestConsole | Select-Object -Last 20)) { Write-Host "  [xppc/$($config.TestPackage)] $line" }
                }

                $bpTestArgs = @(
                    "-metadata=$($config.CustomMetadata)",
                    "-module=$($config.TestPackage)",
                    "-model=$($config.TestModel)",
                    "-packagesRoot=$($config.RefMetadata)",
                    "-compilerMetadata=$($config.CustomMetadata)",
                    '-all'
                )
                Write-Host "Running xppbp -all for $($config.TestPackage)/$($config.TestModel)..."
                $bpTestOut = @(& $config.XppBpExe @bpTestArgs 2>&1 | ForEach-Object { "$_" })
                $bpTestExit = $LASTEXITCODE
                $bpTestParsed = ConvertFrom-XppBpOutput -Lines $bpTestOut
                $bpTestStatus = Get-XppBpStepStatus `
                    -ExitCode $bpTestExit `
                    -Errors $bpTestParsed.Errors `
                    -Warnings $bpTestParsed.Warnings `
                    -HasSummary $bpTestParsed.HasSummary `
                    -FailOnWarnings ([bool]$FailOnBpWarnings)
                $results.Add([pscustomobject]@{
                    Tool     = 'xppbp'
                    Module   = $config.TestPackage
                    ExitCode = $bpTestExit
                    Errors   = $bpTestParsed.Errors
                    Warnings = $bpTestParsed.Warnings
                    Status   = $bpTestStatus
                })
                if ($bpTestParsed.Diagnostics.Count -gt 0) {
                    foreach ($line in $bpTestParsed.Diagnostics) { Write-Host "  [xppbp/$($config.TestPackage)] $line" }
                } elseif ($bpTestStatus -eq 'Fail') {
                    foreach ($line in ($bpTestOut | Select-Object -Last 20)) { Write-Host "  [xppbp/$($config.TestPackage)] $line" }
                }
            }
        }
    } finally {
        foreach ($resDir in $cleanupResourcesDirs) {
            if (Test-Path -LiteralPath $resDir) {
                Remove-Item -LiteralPath $resDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        if (Test-Path -LiteralPath $runRoot) {
            Remove-Item -LiteralPath $runRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Host ''
    ($results | Format-Table -Property Tool, Module, ExitCode, Errors, Warnings, Status -AutoSize | Out-String).TrimEnd() | Write-Host

    $hasFailures = @($results | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0
    if ($hasFailures) {
        exit 1
    }
    exit 0
}
