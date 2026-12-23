<#
.SYNOPSIS
  Metadata root resolution, element lookup/disambiguation across reference and custom
  metadata roots, and Extensions mode discovery (Ax*Extension XML files and CoC classes).
#>

$ErrorActionPreference = 'Stop'

if (-not (Get-Command -Name 'Read-DotEnvFile' -ErrorAction SilentlyContinue)) {
    Import-Module -Name (Join-Path $PSScriptRoot 'Common.psm1') -DisableNameChecking
}

$script:ExcludedPackageChildDirs = @(
    'XppMetadata', 'bin', 'Descriptor', 'Resources', 'Reports', 'WebContent', 'SCMControls', 'AxIgnoreDiagnosticList'
)
$script:ExcludedRootDirs = @(
    'bin', 'XppMetadata', 'AxIgnoreDiagnosticList'
)
$script:ExcludedAxTypeDirs = @(
    'AxIgnoreDiagnosticList'
)
$script:TypePriority = @{
    'AxTable'          = 0
    'AxClass'          = 1
    'AxForm'           = 2
    'AxDataEntityView' = 3
    'AxEdt'            = 4
    'AxEnum'           = 5
    'AxQuery'          = 6
    'AxReport'         = 7
}

function Resolve-XppMetadataConfig {
    param(
        [string]$EnvFilePath,
        [string]$RefMetadataPath,
        [string]$CustomMetadataPath,
        [hashtable]$ProcessEnv
    )

    $dotEnv = Read-DotEnvFile -Path $EnvFilePath

    $resolvedRef = if (-not [string]::IsNullOrWhiteSpace($RefMetadataPath)) {
        $RefMetadataPath.Trim()
    } else {
        Get-MergedConfigValue -Name 'D365_REF_METADATA' -DotEnv $dotEnv -ProcessEnv $ProcessEnv
    }

    $resolvedCustom = if (-not [string]::IsNullOrWhiteSpace($CustomMetadataPath)) {
        $CustomMetadataPath.Trim()
    } else {
        Get-MergedConfigValue -Name 'D365_CUSTOM_METADATA' -DotEnv $dotEnv -ProcessEnv $ProcessEnv
    }

    $refFull = $null
    if (-not [string]::IsNullOrWhiteSpace($resolvedRef)) {
        if (-not (Test-Path -LiteralPath $resolvedRef -PathType Container)) {
            throw "Reference metadata folder does not exist: '$resolvedRef'."
        }
        $refFull = [System.IO.Path]::GetFullPath($resolvedRef).TrimEnd('\', '/')
    }

    $customFull = $null
    if (-not [string]::IsNullOrWhiteSpace($resolvedCustom)) {
        if (Test-Path -LiteralPath $resolvedCustom -PathType Container) {
            $customFull = [System.IO.Path]::GetFullPath($resolvedCustom).TrimEnd('\', '/')
        } elseif (-not [string]::IsNullOrWhiteSpace($CustomMetadataPath)) {
            throw "Custom metadata folder does not exist: '$resolvedCustom'."
        }
    }

    if ([string]::IsNullOrWhiteSpace($refFull) -and [string]::IsNullOrWhiteSpace($customFull)) {
        throw "No metadata root configured. Set D365_REF_METADATA (or pass -RefMetadata / -CustomMetadata) or configure '$EnvFilePath'."
    }

    return [pscustomobject]@{
        RefMetadata    = $refFull
        CustomMetadata = $customFull
    }
}

function New-ResolvedElementRecord {
    param(
        [Parameter(Mandatory)][string]$FullPath,
        [Parameter(Mandatory)][string]$RootPath,
        [Parameter(Mandatory)][string]$RootKind
    )

    $rel = Get-RelativePathFromRoot -FullPath $FullPath -RootPath $RootPath
    $parts = $rel -split '[\\/]'
    $pkg = if ($parts.Count -ge 4) { $parts[0] } else { '' }
    $mdl = if ($parts.Count -ge 4) { $parts[1] } else { '' }
    $axType = if ($parts.Count -ge 2) { $parts[$parts.Count - 2] } else { '' }
    $elemName = [System.IO.Path]::GetFileNameWithoutExtension($FullPath)

    $xppMetaPath = $null
    $hasXppMeta = $false
    if (-not [string]::IsNullOrWhiteSpace($pkg) -and -not [string]::IsNullOrWhiteSpace($mdl) -and -not [string]::IsNullOrWhiteSpace($axType)) {
        $candidate = Join-Path (Join-Path (Join-Path (Join-Path (Join-Path $RootPath $pkg) 'XppMetadata') $mdl) $axType) ("$elemName.xml")
        if ([System.IO.File]::Exists($candidate)) {
            $xppMetaPath = $candidate
            $hasXppMeta = $true
        }
    }

    return [pscustomobject]@{
        FullPath        = [System.IO.Path]::GetFullPath($FullPath)
        RelativePath    = $rel
        RootKind        = $RootKind
        RootPath        = $RootPath
        Package         = $pkg
        Model           = $mdl
        AxType          = $axType
        ElementName     = $elemName
        XppMetadataPath = $xppMetaPath
        HasXppMetadata  = $hasXppMeta
        OtherMatches    = @()
    }
}

function Get-MetadataRootsList {
    param(
        [string]$RefMetadata,
        [string]$CustomMetadata
    )

    $roots = [System.Collections.Generic.List[object]]::new()
    if (-not [string]::IsNullOrWhiteSpace($RefMetadata) -and (Test-Path -LiteralPath $RefMetadata -PathType Container)) {
        $roots.Add([pscustomobject]@{ Kind = 'Ref'; Path = [System.IO.Path]::GetFullPath($RefMetadata).TrimEnd('\', '/') })
    }
    if (-not [string]::IsNullOrWhiteSpace($CustomMetadata) -and (Test-Path -LiteralPath $CustomMetadata -PathType Container)) {
        $roots.Add([pscustomobject]@{ Kind = 'Custom'; Path = [System.IO.Path]::GetFullPath($CustomMetadata).TrimEnd('\', '/') })
    }
    return $roots
}

function Resolve-XppElementFile {
    param(
        [Parameter(Mandatory)][string]$Element,
        [string]$Type,
        [string]$RefMetadata,
        [string]$CustomMetadata
    )

    Test-SafeSegment -Value $Element -ParameterName 'Element' -AllowPathSeparators
    if (-not [string]::IsNullOrWhiteSpace($Type)) {
        Test-SafeSegment -Value $Type -ParameterName 'Type'
    }

    $roots = @(Get-MetadataRootsList -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    if ($roots.Count -eq 0) {
        throw 'No valid metadata root directory is available.'
    }

    $isPathInput = ($Element.IndexOf('\') -ge 0) -or ($Element.IndexOf('/') -ge 0) -or ($Element.IndexOf(':') -ge 0)

    if ($isPathInput) {
        if ([System.IO.Path]::IsPathRooted($Element)) {
            $full = [System.IO.Path]::GetFullPath($Element)
            $matchedRoot = $null
            foreach ($r in $roots) {
                if (Test-PathEqualOrInside -CandidatePath $full -ParentPath $r.Path) {
                    $matchedRoot = $r
                    break
                }
            }
            if ($null -eq $matchedRoot) {
                throw "Path '$Element' is outside configured metadata roots (RefMetadata / CustomMetadata)."
            }
            if (-not [System.IO.File]::Exists($full)) {
                throw "Metadata file not found: '$full'."
            }
            return (New-ResolvedElementRecord -FullPath $full -RootPath $matchedRoot.Path -RootKind $matchedRoot.Kind)
        }

        $relNormalized = $Element.TrimStart('\', '/')
        foreach ($r in $roots) {
            $candidate = [System.IO.Path]::GetFullPath((Join-Path $r.Path $relNormalized))
            if (-not (Test-PathEqualOrInside -CandidatePath $candidate -ParentPath $r.Path)) {
                throw "Resolved path escapes metadata root: '$Element'."
            }
            if ([System.IO.File]::Exists($candidate)) {
                return (New-ResolvedElementRecord -FullPath $candidate -RootPath $r.Path -RootKind $r.Kind)
            }
        }
        throw "Relative metadata file '$Element' not found under configured metadata roots."
    }

    $cleanName = if ($Element.EndsWith('.xml', [System.StringComparison]::OrdinalIgnoreCase)) {
        $Element.Substring(0, $Element.Length - 4)
    } else {
        $Element
    }

    $matches = [System.Collections.Generic.List[object]]::new()
    $targetFileName = "$cleanName.xml"

    foreach ($r in $roots) {
        $pkgDirs = [System.IO.Directory]::GetDirectories($r.Path)
        foreach ($pkgDir in $pkgDirs) {
            $pkgName = [System.IO.Path]::GetFileName($pkgDir)
            if ($script:ExcludedRootDirs -contains $pkgName) { continue }

            $modelDirs = [System.IO.Directory]::GetDirectories($pkgDir)
            foreach ($modelDir in $modelDirs) {
                $modelName = [System.IO.Path]::GetFileName($modelDir)
                if ($script:ExcludedPackageChildDirs -contains $modelName) { continue }

                if (-not [string]::IsNullOrWhiteSpace($Type)) {
                    $typeDir = Join-Path $modelDir $Type
                    if ([System.IO.Directory]::Exists($typeDir)) {
                        $candidate = Join-Path $typeDir $targetFileName
                        if ([System.IO.File]::Exists($candidate)) {
                            # Use GetFiles to preserve exact on-disk casing
                            $exact = [System.IO.Directory]::GetFiles($typeDir, $targetFileName)
                            $resolvedPath = if ($exact.Count -gt 0) { $exact[0] } else { $candidate }
                            $matches.Add((New-ResolvedElementRecord -FullPath $resolvedPath -RootPath $r.Path -RootKind $r.Kind))
                        }
                    }
                } else {
                    $axDirs = [System.IO.Directory]::GetDirectories($modelDir, 'Ax*')
                    foreach ($axDir in $axDirs) {
                        $axName = [System.IO.Path]::GetFileName($axDir)
                        if ($script:ExcludedAxTypeDirs -contains $axName) { continue }
                        $candidate = Join-Path $axDir $targetFileName
                        if ([System.IO.File]::Exists($candidate)) {
                            $exact = [System.IO.Directory]::GetFiles($axDir, $targetFileName)
                            $resolvedPath = if ($exact.Count -gt 0) { $exact[0] } else { $candidate }
                            $matches.Add((New-ResolvedElementRecord -FullPath $resolvedPath -RootPath $r.Path -RootKind $r.Kind))
                        }
                    }
                }
            }
        }
    }

    if ($matches.Count -eq 0) {
        $typeHint = if (-not [string]::IsNullOrWhiteSpace($Type)) { " of type '$Type'" } else { '' }
        throw "Element '$cleanName'$typeHint not found under configured metadata roots."
    }

    $sorted = @($matches | Sort-Object `
        @{ Expression = { if ($script:TypePriority.ContainsKey($_.AxType)) { $script:TypePriority[$_.AxType] } else { 99 } } }, `
        @{ Expression = { $_.AxType } }, `
        @{ Expression = { $_.RelativePath } })

    $selected = $sorted[0]
    if ($sorted.Count -gt 1) {
        $others = [System.Collections.Generic.List[string]]::new()
        for ($i = 1; $i -lt $sorted.Count; $i++) {
            $m = $sorted[$i]
            $label = if ($m.AxType -ne $selected.AxType) { $m.AxType } else { "$($m.AxType) ($($m.RelativePath))" }
            if (-not $others.Contains($label)) {
                $others.Add($label)
            }
        }
        $selected.OtherMatches = @($others)
    }

    return $selected
}

function Find-XppMetadataExtensionFiles {
    param(
        [Parameter(Mandatory)][string]$ElementName,
        [string]$RefMetadata,
        [string]$CustomMetadata,
        [string]$Filter
    )

    $roots = @(Get-MetadataRootsList -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    $results = [System.Collections.Generic.List[string]]::new()
    $pattern = "*$ElementName*.xml"

    foreach ($r in $roots) {
        $pkgDirs = [System.IO.Directory]::GetDirectories($r.Path)
        foreach ($pkgDir in $pkgDirs) {
            $pkgName = [System.IO.Path]::GetFileName($pkgDir)
            if ($script:ExcludedRootDirs -contains $pkgName) { continue }

            $modelDirs = [System.IO.Directory]::GetDirectories($pkgDir)
            foreach ($modelDir in $modelDirs) {
                $modelName = [System.IO.Path]::GetFileName($modelDir)
                if ($script:ExcludedPackageChildDirs -contains $modelName) { continue }

                $extDirs = [System.IO.Directory]::GetDirectories($modelDir, 'Ax*Extension')
                foreach ($extDir in $extDirs) {
                    $files = [System.IO.Directory]::GetFiles($extDir, $pattern)
                    foreach ($f in $files) {
                        $rel = Get-RelativePathFromRoot -FullPath $f -RootPath $r.Path
                        if (-not [string]::IsNullOrWhiteSpace($Filter)) {
                            $leaf = [System.IO.Path]::GetFileName($f)
                            if (-not ($rel -like $Filter -or $leaf -like $Filter)) { continue }
                        }
                        $results.Add("[$($r.Kind)] $rel")
                    }
                }
            }
        }
    }

    return @($results | Sort-Object -Unique)
}

function Find-XppCocExtensionClasses {
    param(
        [Parameter(Mandatory)][string]$ElementName,
        [string]$RefMetadata,
        [string]$CustomMetadata,
        [string]$Filter,
        [switch]$ForceFallback
    )

    $roots = @(Get-MetadataRootsList -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    $escaped = [regex]::Escape($ElementName)
    $regex = "\[ExtensionOf\s*\(\s*[A-Za-z]+\s*\(\s*$escaped\s*(?:,|\))"
    $results = [System.Collections.Generic.List[string]]::new()

    $rgCmd = if (-not $ForceFallback) { Get-Command 'rg' -ErrorAction SilentlyContinue } else { $null }

    foreach ($r in $roots) {
        $classDirs = [System.Collections.Generic.List[string]]::new()
        $pkgDirs = [System.IO.Directory]::GetDirectories($r.Path)
        foreach ($pkgDir in $pkgDirs) {
            $pkgName = [System.IO.Path]::GetFileName($pkgDir)
            if ($script:ExcludedRootDirs -contains $pkgName) { continue }

            $modelDirs = [System.IO.Directory]::GetDirectories($pkgDir)
            foreach ($modelDir in $modelDirs) {
                $modelName = [System.IO.Path]::GetFileName($modelDir)
                if ($script:ExcludedPackageChildDirs -contains $modelName) { continue }

                $classDir = Join-Path $modelDir 'AxClass'
                if ([System.IO.Directory]::Exists($classDir)) {
                    $classDirs.Add($classDir)
                }
            }
        }

        if ($classDirs.Count -eq 0) { continue }

        if ($null -ne $rgCmd) {
            # Pass explicit AxClass directories in batches so rg never walks XppMetadata, bin, or AxReport
            $batchSize = 100
            for ($offset = 0; $offset -lt $classDirs.Count; $offset += $batchSize) {
                $end = [math]::Min($offset + $batchSize - 1, $classDirs.Count - 1)
                $batch = for ($i = $offset; $i -le $end; $i++) { $classDirs[$i] }
                $rgArgs = @(
                    '--files-with-matches',
                    '--ignore-case',
                    '--no-messages',
                    '--max-depth', '1',
                    '--glob', '*.xml',
                    '--', $regex
                ) + $batch
                $rgHits = @(& $rgCmd.Source @rgArgs 2>$null)
                foreach ($hit in $rgHits) {
                    if ([string]::IsNullOrWhiteSpace($hit)) { continue }
                    $rel = Get-RelativePathFromRoot -FullPath $hit -RootPath $r.Path
                    if (-not [string]::IsNullOrWhiteSpace($Filter)) {
                        $leaf = [System.IO.Path]::GetFileName($hit)
                        if (-not ($rel -like $Filter -or $leaf -like $Filter)) { continue }
                    }
                    $results.Add("[$($r.Kind)] $rel")
                }
            }
        } else {
            # Pure PowerShell fallback when ripgrep is unavailable
            $rx = [regex]::new($regex, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            foreach ($classDir in $classDirs) {
                $files = Get-ChildItem -LiteralPath $classDir -Filter '*.xml' -File -ErrorAction SilentlyContinue
                foreach ($f in $files) {
                    $content = [System.IO.File]::ReadAllText($f.FullName)
                    if ($rx.IsMatch($content)) {
                        $rel = Get-RelativePathFromRoot -FullPath $f.FullName -RootPath $r.Path
                        if (-not [string]::IsNullOrWhiteSpace($Filter)) {
                            if (-not ($rel -like $Filter -or $f.Name -like $Filter)) { continue }
                        }
                        $results.Add("[$($r.Kind)] $rel")
                    }
                }
            }
        }
    }

    return @($results | Sort-Object -Unique)
}

function Find-XppExtensions {
    param(
        [Parameter(Mandatory)][string]$ElementName,
        [string]$RefMetadata,
        [string]$CustomMetadata,
        [string]$Filter,
        [switch]$ForceFallback
    )

    Test-SafeSegment -Value $ElementName -ParameterName 'Element'

    $extFiles = @(Find-XppMetadataExtensionFiles -ElementName $ElementName -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata -Filter $Filter)
    $cocFiles = @(Find-XppCocExtensionClasses -ElementName $ElementName -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata -Filter $Filter -ForceFallback:$ForceFallback)

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $ElementName | Mode: Extensions (Metadata=$($extFiles.Count), CoC=$($cocFiles.Count))")
    if (-not [string]::IsNullOrWhiteSpace($Filter)) {
        $lines.Add("Filter: $Filter")
    }

    $lines.Add("Metadata Extensions ($($extFiles.Count)):")
    if ($extFiles.Count -eq 0) {
        $lines.Add('  (none)')
    } else {
        foreach ($ef in $extFiles) { $lines.Add("  $ef") }
    }

    $lines.Add("CoC Extension Classes ($($cocFiles.Count)):")
    if ($cocFiles.Count -eq 0) {
        $lines.Add('  (none)')
    } else {
        foreach ($cf in $cocFiles) { $lines.Add("  $cf") }
    }

    return @($lines)
}

Export-ModuleMember -Function @(
    'Resolve-XppMetadataConfig'
    'New-ResolvedElementRecord'
    'Get-MetadataRootsList'
    'Resolve-XppElementFile'
    'Find-XppMetadataExtensionFiles'
    'Find-XppCocExtensionClasses'
    'Find-XppExtensions'
)
