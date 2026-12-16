<#
.SYNOPSIS
  Read-only structured extractor for Dynamics 365 F&O X++ reference and custom metadata XML files.
.DESCRIPTION
  Inspects X++ metadata under D365_REF_METADATA and D365_CUSTOM_METADATA without ever modifying
  reference metadata. Enforces a hard stdout line and byte budget so large elements (tables, forms,
  classes, and multi-megabyte SSRS reports) stay concise and safe for agent and terminal use.

  Supported modes:
    - Outline    : Element summary, scalar properties, section counts, AxReport datasets/designs
                   (streaming XmlReader that skips RDL <Text> blobs), and existing extension count.
    - Schema     : Compact 1-line fields, field groups, indexes, and relations for tables/entities/
                   table extensions, or values/properties for enums and EDTs.
    - Methods    : Compact method signatures from companion XppMetadata (falling back to source XML),
                   with visibility, static/final/display/edit modifiers, attributes, -Filter, and
                   -WrappableOnly.
    - Method     : Exact 1-based XML line range and CDATA source body for one -Member (including
                   Declaration / classDeclaration).
    - Controls   : Form DataSources and indented control tree up to -MaxDepth; preserves full
                   ancestor chain when -Filter is provided.
    - Extensions : Discovers Ax*Extension XML files and [ExtensionOf(...(<Element>))] CoC classes
                   across reference and custom metadata (excluding bin, XppMetadata,
                   AxIgnoreDiagnosticList, and AxReport).
.PARAMETER Mode
  Extraction mode: Outline, Schema, Methods, Method, Controls, or Extensions.
.PARAMETER Element
  Element name (e.g. SalesTable, CustTable, SalesInvoice) or relative/full path inside
  D365_REF_METADATA or D365_CUSTOM_METADATA.
.PARAMETER Type
  Optional element folder type (e.g. AxTable, AxClass, AxForm, AxEdt, AxEnum, AxDataEntityView,
  AxReport, AxQuery, AxTableExtension, AxFormExtension) to disambiguate same-named elements.
.PARAMETER Member
  Method or Declaration name (required when -Mode Method).
.PARAMETER Filter
  Optional wildcard filter (e.g. *Credit*, *validate*, *Blocked*) for Schema, Methods, Controls,
  and Extensions modes.
.PARAMETER WrappableOnly
  When -Mode Methods is used, keeps only Public/Protected non-delegate methods that are wrappable
  via Chain of Command (excludes [Wrappable(false)] and final methods unless explicitly marked
  [Wrappable(true)]; preserves static methods).
.PARAMETER MaxDepth
  Maximum form control tree nesting depth for -Mode Controls. Defaults to 5.
.PARAMETER MaxLines
  Hard stdout line cap. Defaults to 150.
.PARAMETER MaxBytes
  Hard stdout UTF-8 byte cap. Defaults to 12288 (12 KB). Automatically scales up to 48 KB when
  -MaxLines > 150 and -MaxBytes is not explicitly specified.
.PARAMETER RefMetadata
  Path to reference metadata (PackagesLocalDirectory). Defaults to D365_REF_METADATA from
  environment or .env.local.
.PARAMETER CustomMetadata
  Path to custom metadata root. Defaults to D365_CUSTOM_METADATA from environment or .env.local.
.PARAMETER EnvFile
  Path to the local environment file. Defaults to .env.local at the repository root.
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Outline -Element SalesTable -Type AxTable
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Methods -Element SalesTable -Type AxTable -Filter "*validate*" -WrappableOnly
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Method -Element CustTable -Type AxTable -Member validateWrite
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Controls -Element CustTable -Type AxForm -Filter "*Blocked*"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Outline', 'Schema', 'Methods', 'Method', 'Controls', 'Extensions')]
    [string]$Mode,

    [Parameter(Mandatory)]
    [string]$Element,

    [string]$Type,
    [string]$Member,
    [string]$Filter,
    [switch]$WrappableOnly,
    [int]$MaxDepth = 5,
    [int]$MaxLines = 150,
    [int]$MaxBytes = 12288,
    [string]$RefMetadata,
    [string]$CustomMetadata,
    [string]$EnvFile = (Join-Path (Split-Path $PSScriptRoot -Parent) '.env.local')
)

$ErrorActionPreference = 'Stop'

$script:XsiNamespace = 'http://www.w3.org/2001/XMLSchema-instance'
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

function Test-SafeSegment {
    param(
        [Parameter(Mandatory)][string]$Value,
        [Parameter(Mandatory)][string]$ParameterName,
        [switch]$AllowPathSeparators
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw "$ParameterName must not be empty."
    }
    if ($Value.IndexOf([char]0) -ge 0) {
        throw "$ParameterName contains an invalid null character."
    }
    if ($Value -match '(^|[\\/])\.\.([\\/]|$)' -or $Value.Contains('..')) {
        throw "Path traversal ('..') is not allowed in $ParameterName ('$Value')."
    }
    if (-not $AllowPathSeparators -and ($Value.IndexOf('\') -ge 0 -or $Value.IndexOf('/') -ge 0 -or $Value.IndexOf(':') -ge 0)) {
        throw "$ParameterName must be a simple folder name without path separators: '$Value'."
    }
}

function Get-RelativePathFromRoot {
    param(
        [Parameter(Mandatory)][string]$FullPath,
        [Parameter(Mandatory)][string]$RootPath
    )

    $full = [System.IO.Path]::GetFullPath($FullPath)
    $root = [System.IO.Path]::GetFullPath($RootPath).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    if ($full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $full.Substring($root.Length)
    }
    return $full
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

function Read-XmlDocumentSafe {
    param([Parameter(Mandatory)][string]$Path)

    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.IgnoreComments = $true

    $doc = [System.Xml.XmlDocument]::new()
    $reader = [System.Xml.XmlReader]::Create($Path, $settings)
    try {
        $doc.Load($reader)
    } finally {
        $reader.Close()
    }
    return $doc
}

function Get-XmlChildElement {
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Parent,
        [Parameter(Mandatory)][string]$LocalName
    )

    foreach ($child in $Parent.ChildNodes) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -eq $LocalName) {
            return $child
        }
    }
    return $null
}

function Get-XmlChildElements {
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Parent,
        [string]$LocalName
    )

    $items = [System.Collections.Generic.List[System.Xml.XmlElement]]::new()
    foreach ($child in $Parent.ChildNodes) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) {
            if ([string]::IsNullOrEmpty($LocalName) -or $child.LocalName -eq $LocalName) {
                $items.Add([System.Xml.XmlElement]$child)
            }
        }
    }
    return $items
}

function Get-XmlChildText {
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Parent,
        [Parameter(Mandatory)][string]$LocalName
    )

    $el = Get-XmlChildElement -Parent $Parent -LocalName $LocalName
    if ($null -eq $el) { return '' }
    return $el.InnerText.Trim()
}

function Get-XmlXsiType {
    param([Parameter(Mandatory)][System.Xml.XmlElement]$Element)

    $t = $Element.GetAttribute('type', $script:XsiNamespace)
    if (-not [string]::IsNullOrWhiteSpace($t)) { return $t }
    return ''
}

function Get-FileLineCountFast {
    param([Parameter(Mandatory)][string]$Path)

    $count = 0
    $sr = [System.IO.StreamReader]::new($Path)
    try {
        while ($null -ne $sr.ReadLine()) {
            $count++
        }
    } finally {
        $sr.Dispose()
    }
    return $count
}

function Count-FormControlsRecursive {
    param([System.Xml.XmlNode]$ControlsContainer)

    if ($null -eq $ControlsContainer) { return 0 }
    $total = 0
    foreach ($child in $ControlsContainer.ChildNodes) {
        if ($child.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($child.LocalName -eq 'AxFormControl') {
            $total++
            $nested = Get-XmlChildElement -Parent $child -LocalName 'Controls'
            if ($null -ne $nested) {
                $total += Count-FormControlsRecursive -ControlsContainer $nested
            }
        } elseif ($child.LocalName -eq 'AxFormExtensionControl') {
            $total++
            $fc = Get-XmlChildElement -Parent $child -LocalName 'FormControl'
            if ($null -ne $fc) {
                $nested = Get-XmlChildElement -Parent $fc -LocalName 'Controls'
                if ($null -ne $nested) {
                    $total += Count-FormControlsRecursive -ControlsContainer $nested
                }
            }
        }
    }
    return $total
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

function Get-XppReportOutline {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$RefMetadata,
        [string]$CustomMetadata
    )

    $fi = [System.IO.FileInfo]::new($Resolved.FullPath)
    $sizeKb = [math]::Round($fi.Length / 1KB, 1)
    $lineCount = Get-FileLineCountFast -Path $Resolved.FullPath

    $props = [ordered]@{}
    $dataSets = [System.Collections.Generic.List[object]]::new()
    $designs = [System.Collections.Generic.List[object]]::new()
    $dataMethodCount = 0
    $paramCount = 0

    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.IgnoreComments = $true

    $reader = [System.Xml.XmlReader]::Create($Resolved.FullPath, $settings)
    $inDataSets = $false
    $inDesigns = $false
    $inDataMethods = $false
    $inParams = $false
    $curDs = $null
    $curDesign = $null
    $scalarPropNames = @('Name', 'Label', 'HelpText', 'ConfigurationKey', 'StyleTemplate')

    try {
        $hasNode = $reader.Read()
        while ($hasNode) {
            if ($reader.NodeType -eq [System.Xml.XmlNodeType]::Element) {
                $local = $reader.LocalName
                $depth = $reader.Depth

                # Never read giant SSRS RDL <Text> blobs into memory
                if ($local -eq 'Text') {
                    $reader.Skip()
                    $hasNode = (-not $reader.EOF)
                    continue
                }

                if ($depth -eq 1) {
                    if ($local -eq 'DataSets') { $inDataSets = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'Designs') { $inDesigns = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'DataMethods') { $inDataMethods = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'DefaultParameterGroup') { $inParams = (-not $reader.IsEmptyElement) }
                    elseif ($scalarPropNames -contains $local) {
                        $val = $reader.ReadElementContentAsString().Trim()
                        if (-not [string]::IsNullOrWhiteSpace($val)) { $props[$local] = $val }
                        $hasNode = (-not $reader.EOF)
                        continue
                    }
                } elseif ($inDataSets) {
                    if ($depth -eq 2 -and $local -eq 'AxReportDataSet') {
                        $curDs = [ordered]@{ Name = ''; DataSourceType = ''; Query = '' }
                        if ($reader.IsEmptyElement) {
                            $dataSets.Add([pscustomobject]$curDs)
                            $curDs = $null
                        }
                    } elseif ($depth -eq 3 -and $null -ne $curDs -and ($local -in @('Name', 'DataSourceType', 'Query'))) {
                        $curDs[$local] = $reader.ReadElementContentAsString().Trim()
                        $hasNode = (-not $reader.EOF)
                        continue
                    }
                } elseif ($inDesigns) {
                    if ($depth -eq 2 -and $local -eq 'AxReportDesign') {
                        $curDesign = [ordered]@{ Name = ''; Caption = ''; StyleTemplate = '' }
                        if ($reader.IsEmptyElement) {
                            $designs.Add([pscustomobject]$curDesign)
                            $curDesign = $null
                        }
                    } elseif ($depth -eq 3 -and $null -ne $curDesign -and ($local -in @('Name', 'Caption', 'StyleTemplate'))) {
                        $curDesign[$local] = $reader.ReadElementContentAsString().Trim()
                        $hasNode = (-not $reader.EOF)
                        continue
                    }
                } elseif ($inDataMethods -and $depth -eq 2) {
                    $dataMethodCount++
                } elseif ($inParams -and $local -eq 'AxReportParameterBase') {
                    $paramCount++
                }
            } elseif ($reader.NodeType -eq [System.Xml.XmlNodeType]::EndElement) {
                $local = $reader.LocalName
                $depth = $reader.Depth
                if ($depth -eq 1) {
                    if ($local -eq 'DataSets') { $inDataSets = $false }
                    elseif ($local -eq 'Designs') { $inDesigns = $false }
                    elseif ($local -eq 'DataMethods') { $inDataMethods = $false }
                    elseif ($local -eq 'DefaultParameterGroup') { $inParams = $false }
                } elseif ($depth -eq 2) {
                    if ($local -eq 'AxReportDataSet' -and $null -ne $curDs) {
                        $dataSets.Add([pscustomobject]$curDs)
                        $curDs = $null
                    } elseif ($local -eq 'AxReportDesign' -and $null -ne $curDesign) {
                        $designs.Add([pscustomobject]$curDesign)
                        $curDesign = $null
                    }
                }
            }
            $hasNode = $reader.Read()
        }
    } finally {
        $reader.Close()
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType))")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    $xppStatus = if ($Resolved.HasXppMetadata) { 'Available' } else { 'Unavailable' }
    $lines.Add("Size: $sizeKb KB | Lines: $lineCount | XppMetadata: $xppStatus")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }

    $propParts = [System.Collections.Generic.List[string]]::new()
    foreach ($k in $props.Keys) {
        $propParts.Add("$k=$($props[$k])")
    }
    if ($propParts.Count -gt 0) {
        $lines.Add("Properties: $($propParts -join ' | ')")
    }
    $lines.Add("Counts: DataSets=$($dataSets.Count), Designs=$($designs.Count), DataMethods=$dataMethodCount, Parameters=$paramCount")

    if ($dataSets.Count -gt 0) {
        $lines.Add("DataSets ($($dataSets.Count)):")
        foreach ($ds in $dataSets) {
            $dsType = if (-not [string]::IsNullOrWhiteSpace($ds.DataSourceType)) { " [$($ds.DataSourceType)]" } else { '' }
            $dpInfo = ''
            if ($ds.Query -match '(?i)FROM\s+([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)') {
                $dpInfo = " (DP=$($Matches[1]), Table=$($Matches[2]))"
            }
            $queryText = if (-not [string]::IsNullOrWhiteSpace($ds.Query)) { " | $($ds.Query)" } else { '' }
            $lines.Add("  $($ds.Name)$dsType$dpInfo$queryText")
        }
    }

    if ($designs.Count -gt 0) {
        $lines.Add("Designs ($($designs.Count)):")
        foreach ($d in $designs) {
            $extra = [System.Collections.Generic.List[string]]::new()
            if (-not [string]::IsNullOrWhiteSpace($d.Caption)) { $extra.Add("Caption=$($d.Caption)") }
            if (-not [string]::IsNullOrWhiteSpace($d.StyleTemplate)) { $extra.Add("Style=$($d.StyleTemplate)") }
            $suffix = if ($extra.Count -gt 0) { " ($($extra -join ', '))" } else { '' }
            $lines.Add("  $($d.Name)$suffix")
        }
    }

    $extFiles = @(Find-XppMetadataExtensionFiles -ElementName $Resolved.ElementName -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    $lines.Add("Extensions: $($extFiles.Count) metadata extension file(s) found (run -Mode Extensions for CoC classes too)")
    foreach ($ef in ($extFiles | Select-Object -First 5)) {
        $lines.Add("  $ef")
    }

    return @($lines)
}

function Get-XppOutline {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$RefMetadata,
        [string]$CustomMetadata
    )

    if ($Resolved.AxType -eq 'AxReport') {
        return (Get-XppReportOutline -Resolved $Resolved -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    }

    $fi = [System.IO.FileInfo]::new($Resolved.FullPath)
    $sizeKb = [math]::Round($fi.Length / 1KB, 1)
    $lineCount = Get-FileLineCountFast -Path $Resolved.FullPath
    $doc = Read-XmlDocumentSafe -Path $Resolved.FullPath
    $root = $doc.DocumentElement

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType))")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    $xppStatus = if ($Resolved.HasXppMetadata) { 'Available' } else { 'Unavailable' }
    $lines.Add("Size: $sizeKb KB | Lines: $lineCount | XppMetadata: $xppStatus")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }

    $scalarKeys = @(
        'Name', 'Extends', 'Label', 'HelpText', 'TitleField1', 'TitleField2',
        'TableGroup', 'TableType', 'PrimaryIndex', 'ClusteredIndex', 'ReplacementKey',
        'CacheLookup', 'ConfigurationKey', 'CountryRegionCodes', 'FormRef',
        'EnumType', 'StringSize', 'ReferenceTable', 'UseEnumValue', 'IsExtensible',
        'IsPublic', 'PublicEntityName', 'PublicCollectionName',
        'DataManagementEnabled', 'DataManagementStagingTable', 'PrimaryKey', 'Style'
    )

    $propList = [System.Collections.Generic.List[string]]::new()
    $xsiType = Get-XmlXsiType -Element $root
    if (-not [string]::IsNullOrWhiteSpace($xsiType)) {
        $propList.Add("XsiType=$xsiType")
    }
    foreach ($key in $scalarKeys) {
        $val = Get-XmlChildText -Parent $root -LocalName $key
        if (-not [string]::IsNullOrWhiteSpace($val)) {
            $propList.Add("$key=$val")
        }
    }

    # For AxForm, surface key Design properties (Caption, Pattern, Style, DataSource)
    $designEl = Get-XmlChildElement -Parent $root -LocalName 'Design'
    if ($null -ne $designEl) {
        foreach ($dKey in @('Caption', 'Pattern', 'PatternVersion', 'Style', 'DataSource', 'TitleDataSource')) {
            $dVal = Get-XmlChildText -Parent $designEl -LocalName $dKey
            if (-not [string]::IsNullOrWhiteSpace($dVal)) {
                $propList.Add("Design.$dKey=$dVal")
            }
        }
    }

    # For AxClass, pull Extends / Implements / IsAbstract / IsFinal from XppMetadata when available
    if ($Resolved.AxType -eq 'AxClass' -and $Resolved.HasXppMetadata) {
        $metaDoc = Read-XmlDocumentSafe -Path $Resolved.XppMetadataPath
        $metaRoot = $metaDoc.DocumentElement
        foreach ($mKey in @('Extends', 'IsAbstract', 'IsFinal', 'IsStatic', 'IsPublic')) {
            $mVal = Get-XmlChildText -Parent $metaRoot -LocalName $mKey
            if (-not [string]::IsNullOrWhiteSpace($mVal)) {
                $propList.Add("$mKey=$mVal")
            }
        }
        $implEl = Get-XmlChildElement -Parent $metaRoot -LocalName 'Implements'
        if ($null -ne $implEl) {
            $impls = @(Get-XmlChildElements -Parent $implEl | ForEach-Object { $_.InnerText.Trim() } | Where-Object { $_ })
            if ($impls.Count -gt 0) {
                $propList.Add("Implements=$($impls -join ',')")
            }
        }
    }

    if ($propList.Count -gt 0) {
        $lines.Add('Properties:')
        # Group 4 properties per line for readability and low line count
        for ($i = 0; $i -lt $propList.Count; $i += 4) {
            $end = [math]::Min($i + 3, $propList.Count - 1)
            $chunk = for ($j = $i; $j -le $end; $j++) { $propList[$j] }
            $lines.Add("  $($chunk -join ' | ')")
        }
    }

    # Section counts
    $counts = [System.Collections.Generic.List[string]]::new()
    $sectionNames = @('Fields', 'FieldGroups', 'Indexes', 'Relations', 'DeleteActions', 'Mappings', 'EnumValues', 'DataSources', 'Keys', 'Ranges', 'Parts')
    foreach ($sec in $sectionNames) {
        $secEl = Get-XmlChildElement -Parent $root -LocalName $sec
        if ($null -ne $secEl) {
            $n = @(Get-XmlChildElements -Parent $secEl).Count
            $counts.Add("$sec=$n")
        }
    }

    $sourceCodeEl = Get-XmlChildElement -Parent $root -LocalName 'SourceCode'
    if ($null -ne $sourceCodeEl) {
        $methodsEl = Get-XmlChildElement -Parent $sourceCodeEl -LocalName 'Methods'
        $mCount = if ($null -ne $methodsEl) { @(Get-XmlChildElements -Parent $methodsEl -LocalName 'Method').Count } else { 0 }
        $counts.Add("Methods=$mCount")
    }

    if ($null -ne $designEl) {
        $ctrlEl = Get-XmlChildElement -Parent $designEl -LocalName 'Controls'
        if ($null -ne $ctrlEl) {
            $counts.Add("Controls=$(Count-FormControlsRecursive -ControlsContainer $ctrlEl)")
        }
    } else {
        $extCtrlEl = Get-XmlChildElement -Parent $root -LocalName 'Controls'
        if ($null -ne $extCtrlEl) {
            $counts.Add("Controls=$(Count-FormControlsRecursive -ControlsContainer $extCtrlEl)")
        }
    }

    if ($counts.Count -gt 0) {
        $lines.Add("Counts: $($counts -join ', ')")
    }

    $extFiles = @(Find-XppMetadataExtensionFiles -ElementName $Resolved.ElementName -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    $lines.Add("Extensions: $($extFiles.Count) metadata extension file(s) found (run -Mode Extensions for CoC classes too)")
    foreach ($ef in ($extFiles | Select-Object -First 5)) {
        $lines.Add("  $ef")
    }

    return @($lines)
}

function Format-TableFieldLine {
    param(
        [Parameter(Mandatory)][System.Xml.XmlElement]$FieldEl,
        [Parameter(Mandatory)][string]$AxType
    )

    $name = Get-XmlChildText -Parent $FieldEl -LocalName 'Name'
    $rawType = Get-XmlXsiType -Element $FieldEl
    $shortType = $rawType -replace '^AxTableField', '' -replace '^AxDataEntityView', ''
    if ([string]::IsNullOrWhiteSpace($shortType)) { $shortType = 'Field' }

    $mandatory = Get-XmlChildText -Parent $FieldEl -LocalName 'Mandatory'
    $mandText = if ($mandatory -eq 'Yes') { 'Mandatory' } else { 'Optional' }

    $label = Get-XmlChildText -Parent $FieldEl -LocalName 'Label'
    if ([string]::IsNullOrWhiteSpace($label)) { $label = '-' }

    if ($AxType -eq 'AxDataEntityView') {
        $ds = Get-XmlChildText -Parent $FieldEl -LocalName 'DataSource'
        $df = Get-XmlChildText -Parent $FieldEl -LocalName 'DataField'
        $edt = Get-XmlChildText -Parent $FieldEl -LocalName 'ExtendedDataType'
        $binding = if (-not [string]::IsNullOrWhiteSpace($ds) -and -not [string]::IsNullOrWhiteSpace($df)) {
            "$ds.$df"
        } elseif (-not [string]::IsNullOrWhiteSpace($edt)) {
            $edt
        } else {
            '-'
        }
        return "  $name | $shortType | $binding | $mandText | $label"
    }

    $edt = Get-XmlChildText -Parent $FieldEl -LocalName 'ExtendedDataType'
    $enumType = Get-XmlChildText -Parent $FieldEl -LocalName 'EnumType'
    $typeRef = if (-not [string]::IsNullOrWhiteSpace($edt)) {
        $edt
    } elseif (-not [string]::IsNullOrWhiteSpace($enumType)) {
        "Enum:$enumType"
    } else {
        '-'
    }

    return "  $name | $shortType | $typeRef | $mandText | $label"
}

function Format-RelationConstraints {
    param([System.Xml.XmlElement]$ConstraintsEl)

    if ($null -eq $ConstraintsEl) { return '' }
    $parts = [System.Collections.Generic.List[string]]::new()
    foreach ($c in (Get-XmlChildElements -Parent $ConstraintsEl)) {
        $cType = Get-XmlXsiType -Element $c
        $field = Get-XmlChildText -Parent $c -LocalName 'Field'
        $relField = Get-XmlChildText -Parent $c -LocalName 'RelatedField'
        $valStr = Get-XmlChildText -Parent $c -LocalName 'ValueStr'
        if ([string]::IsNullOrWhiteSpace($valStr)) {
            $valStr = Get-XmlChildText -Parent $c -LocalName 'Value'
        }
        if ($cType -like '*RelatedFixed*') {
            $parts.Add("Related.$relField==$valStr")
        } elseif ($cType -like '*Fixed*') {
            $parts.Add("$field==$valStr")
        } else {
            $parts.Add("$field==$relField")
        }
    }
    return ($parts -join '; ')
}

function Get-XppSchema {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$Filter
    )

    $doc = Read-XmlDocumentSafe -Path $Resolved.FullPath
    $root = $doc.DocumentElement
    $hasFilter = -not [string]::IsNullOrWhiteSpace($Filter)

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Mode: Schema")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    if ($hasFilter) {
        $lines.Add("Filter: $Filter")
    }

    if ($Resolved.AxType -in @('AxEnum', 'AxEnumExtension')) {
        $props = [System.Collections.Generic.List[string]]::new()
        foreach ($k in @('Label', 'HelpText', 'UseEnumValue', 'IsExtensible', 'ConfigurationKey')) {
            $v = Get-XmlChildText -Parent $root -LocalName $k
            if (-not [string]::IsNullOrWhiteSpace($v)) { $props.Add("$k=$v") }
        }
        if ($props.Count -gt 0) {
            $lines.Add("Properties: $($props -join ' | ')")
        }

        $valsEl = Get-XmlChildElement -Parent $root -LocalName 'EnumValues'
        $allVals = if ($null -ne $valsEl) { @(Get-XmlChildElements -Parent $valsEl -LocalName 'AxEnumValue') } else { @() }
        $matched = [System.Collections.Generic.List[string]]::new()
        $idx = 0
        foreach ($v in $allVals) {
            $vName = Get-XmlChildText -Parent $v -LocalName 'Name'
            $vNum = Get-XmlChildText -Parent $v -LocalName 'Value'
            if ([string]::IsNullOrWhiteSpace($vNum)) { $vNum = "$idx" }
            $vLabel = Get-XmlChildText -Parent $v -LocalName 'Label'
            if ([string]::IsNullOrWhiteSpace($vLabel)) { $vLabel = '-' }
            $line = "  $vNum | $vName | $vLabel"
            if (-not $hasFilter -or $line -like $Filter) {
                $matched.Add($line)
            }
            $idx++
        }
        $lines.Add("EnumValues ($($matched.Count)/$($allVals.Count)):")
        foreach ($m in $matched) { $lines.Add($m) }
        return @($lines)
    }

    if ($Resolved.AxType -in @('AxEdt', 'AxEdtExtension')) {
        $edtType = (Get-XmlXsiType -Element $root) -replace '^AxEdt', ''
        if (-not [string]::IsNullOrWhiteSpace($edtType)) {
            $lines.Add("Type: $edtType")
        }
        $edtProps = @(
            'Extends', 'StringSize', 'EnumType', 'ReferenceTable', 'Label', 'HelpText',
            'ConfigurationKey', 'CountryRegionCodes', 'AllowNegative', 'NoOfDecimals', 'DisplayLength'
        )
        foreach ($k in $edtProps) {
            $v = Get-XmlChildText -Parent $root -LocalName $k
            if (-not [string]::IsNullOrWhiteSpace($v)) {
                $entry = "  $k = $v"
                if (-not $hasFilter -or $entry -like $Filter) {
                    $lines.Add($entry)
                }
            }
        }
        $relEl = Get-XmlChildElement -Parent $root -LocalName 'Relations'
        if ($null -ne $relEl) {
            $rels = @(Get-XmlChildElements -Parent $relEl)
            if ($rels.Count -gt 0) {
                $lines.Add("Relations ($($rels.Count)):")
                foreach ($r in $rels) {
                    $t = Get-XmlChildText -Parent $r -LocalName 'Table'
                    $rf = Get-XmlChildText -Parent $r -LocalName 'RelatedField'
                    $entry = "  -> $t.$rf"
                    if (-not $hasFilter -or $entry -like $Filter) { $lines.Add($entry) }
                }
            }
        }
        return @($lines)
    }

    if ($Resolved.AxType -notin @('AxTable', 'AxDataEntityView', 'AxTableExtension', 'AxView')) {
        $lines.Add("Schema mode supports AxTable, AxDataEntityView, AxTableExtension, AxView, AxEnum, and AxEdt (got '$($Resolved.AxType)'). Use -Mode Outline or -Mode Controls instead.")
        return @($lines)
    }

    # Fields
    $fieldsEl = Get-XmlChildElement -Parent $root -LocalName 'Fields'
    $allFields = if ($null -ne $fieldsEl) { @(Get-XmlChildElements -Parent $fieldsEl) } else { @() }
    $matchedFields = [System.Collections.Generic.List[string]]::new()
    foreach ($f in $allFields) {
        $line = Format-TableFieldLine -FieldEl $f -AxType $Resolved.AxType
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedFields.Add($line)
        }
    }
    $lines.Add("Fields ($($matchedFields.Count)/$($allFields.Count)):")
    foreach ($l in $matchedFields) { $lines.Add($l) }

    # FieldGroups
    $fgEl = Get-XmlChildElement -Parent $root -LocalName 'FieldGroups'
    $allFgs = if ($null -ne $fgEl) { @(Get-XmlChildElements -Parent $fgEl) } else { @() }
    $matchedFgs = [System.Collections.Generic.List[string]]::new()
    foreach ($fg in $allFgs) {
        $fgName = Get-XmlChildText -Parent $fg -LocalName 'Name'
        $fgLabel = Get-XmlChildText -Parent $fg -LocalName 'Label'
        if ([string]::IsNullOrWhiteSpace($fgLabel)) { $fgLabel = '-' }
        $fgFieldsEl = Get-XmlChildElement -Parent $fg -LocalName 'Fields'
        $fgFieldNames = if ($null -ne $fgFieldsEl) {
            @(Get-XmlChildElements -Parent $fgFieldsEl | ForEach-Object { Get-XmlChildText -Parent $_ -LocalName 'DataField' } | Where-Object { $_ })
        } else { @() }
        $line = "  $fgName | $fgLabel | Fields($($fgFieldNames -join ', '))"
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedFgs.Add($line)
        }
    }
    if ($allFgs.Count -gt 0 -or -not $hasFilter) {
        $lines.Add("FieldGroups ($($matchedFgs.Count)/$($allFgs.Count)):")
        foreach ($l in $matchedFgs) { $lines.Add($l) }
    }

    # FieldGroupExtensions (AxTableExtension)
    $fgeEl = Get-XmlChildElement -Parent $root -LocalName 'FieldGroupExtensions'
    if ($null -ne $fgeEl) {
        $allFges = @(Get-XmlChildElements -Parent $fgeEl)
        if ($allFges.Count -gt 0) {
            $matchedFges = [System.Collections.Generic.List[string]]::new()
            foreach ($fge in $allFges) {
                $fgeName = Get-XmlChildText -Parent $fge -LocalName 'Name'
                $fgeFieldsEl = Get-XmlChildElement -Parent $fge -LocalName 'Fields'
                $fgeFieldNames = if ($null -ne $fgeFieldsEl) {
                    @(Get-XmlChildElements -Parent $fgeFieldsEl | ForEach-Object { Get-XmlChildText -Parent $_ -LocalName 'DataField' } | Where-Object { $_ })
                } else { @() }
                $line = "  $fgeName | +Fields($($fgeFieldNames -join ', '))"
                if (-not $hasFilter -or $line -like $Filter) { $matchedFges.Add($line) }
            }
            $lines.Add("FieldGroupExtensions ($($matchedFges.Count)/$($allFges.Count)):")
            foreach ($l in $matchedFges) { $lines.Add($l) }
        }
    }

    # Indexes (or Keys for AxDataEntityView)
    $idxContainerName = if ($Resolved.AxType -eq 'AxDataEntityView') { 'Keys' } else { 'Indexes' }
    $idxEl = Get-XmlChildElement -Parent $root -LocalName $idxContainerName
    $allIdxs = if ($null -ne $idxEl) { @(Get-XmlChildElements -Parent $idxEl) } else { @() }
    $matchedIdxs = [System.Collections.Generic.List[string]]::new()
    foreach ($idx in $allIdxs) {
        $iName = Get-XmlChildText -Parent $idx -LocalName 'Name'
        $allowDup = Get-XmlChildText -Parent $idx -LocalName 'AllowDuplicates'
        $altKey = Get-XmlChildText -Parent $idx -LocalName 'AlternateKey'
        $dupText = if (-not [string]::IsNullOrWhiteSpace($allowDup)) {
            $allowDup
        } elseif ($altKey -eq 'Yes') {
            'No (AlternateKey)'
        } else {
            'Yes'
        }
        $iFieldsEl = Get-XmlChildElement -Parent $idx -LocalName 'Fields'
        $iFieldNames = if ($null -ne $iFieldsEl) {
            @(Get-XmlChildElements -Parent $iFieldsEl | ForEach-Object { Get-XmlChildText -Parent $_ -LocalName 'DataField' } | Where-Object { $_ })
        } else { @() }
        $line = "  $iName | AllowDuplicates=$dupText | Fields($($iFieldNames -join ', '))"
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedIdxs.Add($line)
        }
    }
    if ($allIdxs.Count -gt 0 -or -not $hasFilter) {
        $lines.Add("$idxContainerName ($($matchedIdxs.Count)/$($allIdxs.Count)):")
        foreach ($l in $matchedIdxs) { $lines.Add($l) }
    }

    # Relations
    $relEl = Get-XmlChildElement -Parent $root -LocalName 'Relations'
    $allRels = if ($null -ne $relEl) { @(Get-XmlChildElements -Parent $relEl) } else { @() }
    $matchedRels = [System.Collections.Generic.List[string]]::new()
    foreach ($rel in $allRels) {
        $rName = Get-XmlChildText -Parent $rel -LocalName 'Name'
        $rTable = Get-XmlChildText -Parent $rel -LocalName 'RelatedTable'
        $cEl = Get-XmlChildElement -Parent $rel -LocalName 'Constraints'
        $cText = Format-RelationConstraints -ConstraintsEl $cEl
        $line = "  $rName | -> $rTable | $cText"
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedRels.Add($line)
        }
    }
    if ($allRels.Count -gt 0 -or -not $hasFilter) {
        $lines.Add("Relations ($($matchedRels.Count)/$($allRels.Count)):")
        foreach ($l in $matchedRels) { $lines.Add($l) }
    }

    return @($lines)
}

function Format-XppTypeDisplay {
    param(
        [string]$Type,
        [string]$TypeName
    )

    if (-not [string]::IsNullOrWhiteSpace($TypeName)) { return $TypeName }
    if (-not [string]::IsNullOrWhiteSpace($Type)) {
        switch ($Type) {
            'Container' { return 'container' }
            'String'    { return 'str' }
            'Int32'     { return 'int' }
            'Int64'     { return 'int64' }
            'Real'      { return 'real' }
            'Date'      { return 'date' }
            'UtcDateTime' { return 'utcdatetime' }
            'Guid'      { return 'guid' }
            'AnyType'   { return 'anytype' }
            default     { return $Type }
        }
    }
    return 'void'
}

function Test-MethodWrappable {
    param([Parameter(Mandatory)][psobject]$MethodInfo)

    if ($MethodInfo.Visibility -notin @('Public', 'Protected')) {
        return $false
    }
    if ($MethodInfo.IsDelegate) {
        return $false
    }
    if ($null -ne $MethodInfo.WrappableExplicit) {
        return [bool]$MethodInfo.WrappableExplicit
    }
    if ($MethodInfo.IsFinal) {
        return $false
    }
    return $true
}

function Read-MethodsFromXppMetadata {
    param([Parameter(Mandatory)][string]$XppMetadataPath)

    $doc = Read-XmlDocumentSafe -Path $XppMetadataPath
    $methodsEl = Get-XmlChildElement -Parent $doc.DocumentElement -LocalName 'Methods'
    $result = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $methodsEl) { return @() }

    foreach ($m in (Get-XmlChildElements -Parent $methodsEl -LocalName 'Method')) {
        $name = Get-XmlChildText -Parent $m -LocalName 'Name'
        # In XppMetadata DataContract serialization, Private is the default enum value and omitted
        $vis = Get-XmlChildText -Parent $m -LocalName 'Visibility'
        if ([string]::IsNullOrWhiteSpace($vis)) { $vis = 'Private' }

        $isStatic = (Get-XmlChildText -Parent $m -LocalName 'IsStatic') -eq 'true'
        $isFinal = (Get-XmlChildText -Parent $m -LocalName 'IsFinal') -eq 'true'
        $isDisplay = (Get-XmlChildText -Parent $m -LocalName 'IsDisplay') -eq 'true'
        $isEdit = (Get-XmlChildText -Parent $m -LocalName 'IsEdit') -eq 'true'
        $isDelegate = (Get-XmlChildText -Parent $m -LocalName 'IsDelegate') -eq 'true'

        $retEl = Get-XmlChildElement -Parent $m -LocalName 'ReturnType'
        $retType = if ($null -ne $retEl) {
            Format-XppTypeDisplay -Type (Get-XmlChildText -Parent $retEl -LocalName 'Type') -TypeName (Get-XmlChildText -Parent $retEl -LocalName 'TypeName')
        } else { 'void' }

        $paramTexts = [System.Collections.Generic.List[string]]::new()
        $paramsEl = Get-XmlChildElement -Parent $m -LocalName 'Parameters'
        if ($null -ne $paramsEl) {
            foreach ($p in (Get-XmlChildElements -Parent $paramsEl -LocalName 'AxMethodParameter')) {
                $pType = Format-XppTypeDisplay -Type (Get-XmlChildText -Parent $p -LocalName 'Type') -TypeName (Get-XmlChildText -Parent $p -LocalName 'TypeName')
                $pName = Get-XmlChildText -Parent $p -LocalName 'Name'
                $pDef = Get-XmlChildText -Parent $p -LocalName 'DefaultValue'
                if (-not [string]::IsNullOrWhiteSpace($pDef)) {
                    $shortDef = if ($pDef.Length -gt 24) { $pDef.Substring(0, 21) + '...' } else { $pDef }
                    $paramTexts.Add("$pType $pName = $shortDef")
                } else {
                    $paramTexts.Add("$pType $pName")
                }
            }
        }

        $attrTexts = [System.Collections.Generic.List[string]]::new()
        $wrappableExplicit = $null
        $attrsEl = Get-XmlChildElement -Parent $m -LocalName 'Attributes'
        if ($null -ne $attrsEl) {
            foreach ($a in (Get-XmlChildElements -Parent $attrsEl -LocalName 'AxAttribute')) {
                $aName = Get-XmlChildText -Parent $a -LocalName 'Name'
                $aParamsEl = Get-XmlChildElement -Parent $a -LocalName 'Parameters'
                $aVals = [System.Collections.Generic.List[string]]::new()
                if ($null -ne $aParamsEl) {
                    foreach ($ap in (Get-XmlChildElements -Parent $aParamsEl -LocalName 'AxAttributeParameter')) {
                        $apType = Get-XmlChildText -Parent $ap -LocalName 'Type'
                        $apVal = Get-XmlChildText -Parent $ap -LocalName 'TypeValue'
                        if ($apType -eq 'Boolean') { $apVal = $apVal.ToLowerInvariant() }
                        if ($apVal.Length -gt 36) { $apVal = $apVal.Substring(0, 33) + '...' }
                        if (-not [string]::IsNullOrWhiteSpace($apVal)) { $aVals.Add($apVal) }
                    }
                }
                if ($aName -in @('Wrappable', 'WrappableAttribute')) {
                    if ($aVals.Count -eq 0) {
                        $wrappableExplicit = $true
                    } elseif ($aVals[0] -eq 'false') {
                        $wrappableExplicit = $false
                    } elseif ($aVals[0] -eq 'true') {
                        $wrappableExplicit = $true
                    }
                }
                if ($aVals.Count -gt 0) {
                    $attrTexts.Add("$aName($($aVals -join ', '))")
                } else {
                    $attrTexts.Add($aName)
                }
            }
        }

        $result.Add([pscustomobject]@{
            Name              = $name
            Visibility        = $vis
            IsStatic          = $isStatic
            IsFinal           = $isFinal
            IsDisplay         = $isDisplay
            IsEdit            = $isEdit
            IsDelegate        = $isDelegate
            ReturnType        = $retType
            Parameters        = ($paramTexts -join ', ')
            Attributes        = @($attrTexts)
            WrappableExplicit = $wrappableExplicit
        })
    }

    return @($result)
}

function Read-MethodsFromSourceXml {
    param([Parameter(Mandatory)][string]$SourcePath)

    $doc = Read-XmlDocumentSafe -Path $SourcePath
    $scEl = Get-XmlChildElement -Parent $doc.DocumentElement -LocalName 'SourceCode'
    if ($null -eq $scEl) { return @() }
    $methodsEl = Get-XmlChildElement -Parent $scEl -LocalName 'Methods'
    if ($null -eq $methodsEl) { return @() }

    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($m in (Get-XmlChildElements -Parent $methodsEl -LocalName 'Method')) {
        $name = Get-XmlChildText -Parent $m -LocalName 'Name'
        $src = Get-XmlChildText -Parent $m -LocalName 'Source'

        $attrs = [System.Collections.Generic.List[string]]::new()
        $wrappableExplicit = $null
        $sigLine = ''

        foreach ($raw in ($src -split '\r?\n')) {
            $t = $raw.Trim()
            if ([string]::IsNullOrWhiteSpace($t) -or $t.StartsWith('//') -or $t.StartsWith('/*') -or $t.StartsWith('*')) {
                continue
            }
            if ($t.StartsWith('[') -and $t.EndsWith(']')) {
                $inner = $t.Substring(1, $t.Length - 2).Trim()
                $attrs.Add($inner)
                if ($inner -match '^(?i)Wrappable(?:Attribute)?\s*\(\s*(true|false)\s*\)$') {
                    $wrappableExplicit = ($Matches[1].ToLowerInvariant() -eq 'true')
                } elseif ($inner -match '^(?i)Wrappable(?:Attribute)?$') {
                    $wrappableExplicit = $true
                }
                continue
            }
            $sigLine = $t
            break
        }

        $vis = 'Public'
        if ($sigLine -match '\b(?i)(public|protected|private|internal)\b') {
            $rawVis = $Matches[1].ToLowerInvariant()
            $vis = $rawVis.Substring(0, 1).ToUpperInvariant() + $rawVis.Substring(1)
        }
        $isStatic = ($sigLine -match '\b(?i)static\b')
        $isFinal = ($sigLine -match '\b(?i)final\b')
        $isDisplay = ($sigLine -match '\b(?i)display\b')
        $isEdit = ($sigLine -match '\b(?i)edit\b')
        $isDelegate = ($sigLine -match '\b(?i)delegate\b')

        $retType = 'void'
        $paramStr = ''
        $escapedName = [regex]::Escape($name)
        if ($sigLine -match "(?i)([A-Za-z0-9_]+)\s+$escapedName\s*\(([^)]*)\)?") {
            $retType = $Matches[1]
            $paramStr = ($Matches[2] -replace '\s+', ' ').Trim()
        }

        $result.Add([pscustomobject]@{
            Name              = $name
            Visibility        = $vis
            IsStatic          = $isStatic
            IsFinal           = $isFinal
            IsDisplay         = $isDisplay
            IsEdit            = $isEdit
            IsDelegate        = $isDelegate
            ReturnType        = $retType
            Parameters        = $paramStr
            Attributes        = @($attrs)
            WrappableExplicit = $wrappableExplicit
        })
    }

    return @($result)
}

function Get-XppMethods {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$Filter,
        [switch]$WrappableOnly
    )

    $sourceLabel = if ($Resolved.HasXppMetadata) { 'XppMetadata' } else { 'SourceXML (XppMetadata unavailable)' }
    $allMethods = if ($Resolved.HasXppMetadata) {
        @(Read-MethodsFromXppMetadata -XppMetadataPath $Resolved.XppMetadataPath)
    } else {
        @(Read-MethodsFromSourceXml -SourcePath $Resolved.FullPath)
    }

    $filtered = [System.Collections.Generic.List[object]]::new()
    foreach ($m in $allMethods) {
        if (-not [string]::IsNullOrWhiteSpace($Filter) -and -not ($m.Name -like $Filter)) {
            continue
        }
        if ($WrappableOnly -and -not (Test-MethodWrappable -MethodInfo $m)) {
            continue
        }
        $filtered.Add($m)
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Mode: Methods ($($filtered.Count)/$($allMethods.Count))")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)] | Source: $sourceLabel")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    $flags = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($Filter)) { $flags.Add("Filter=$Filter") }
    if ($WrappableOnly) { $flags.Add('WrappableOnly=true') }
    if ($flags.Count -gt 0) {
        $lines.Add("Criteria: $($flags -join ' | ')")
    }

    foreach ($m in $filtered) {
        $mods = [System.Collections.Generic.List[string]]::new()
        if ($m.IsStatic) { $mods.Add('static') }
        if ($m.IsFinal) { $mods.Add('final') }
        if ($m.IsDisplay) { $mods.Add('display') }
        if ($m.IsEdit) { $mods.Add('edit') }
        if ($m.IsDelegate) { $mods.Add('delegate') }
        $modPrefix = if ($mods.Count -gt 0) { ($mods -join ' ') + ' ' } else { '' }
        $attrSuffix = if ($m.Attributes.Count -gt 0) { " [Attributes: $($m.Attributes -join ', ')]" } else { '' }
        $lines.Add("[$($m.Visibility)] $modPrefix$($m.ReturnType) $($m.Name)($($m.Parameters))$attrSuffix")
    }

    return @($lines)
}

function Get-XppMethodBody {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [AllowEmptyString()][string]$Member
    )

    if ([string]::IsNullOrWhiteSpace($Member)) {
        throw '-Member is required when -Mode Method is used.'
    }

    $wantDecl = ($Member -ieq 'Declaration' -or $Member -ieq 'classDeclaration')
    $wantScope = ''
    $wantName = $Member
    if ($Member.IndexOf('.') -gt 0) {
        $dotParts = $Member -split '\.', 2
        $wantScope = $dotParts[0]
        $wantName = $dotParts[1]
    }

    $reader = [System.Xml.XmlTextReader]::new($Resolved.FullPath)
    $reader.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit

    $found = $null
    $seenNames = [System.Collections.Generic.List[string]]::new()

    $inSourceCode = $false
    $inDeclaration = $false
    $declStartLine = 0
    $declBuf = [System.Text.StringBuilder]::new()

    $inMethod = $false
    $methodDepth = -1
    $methodStartLine = 0
    $inName = $false
    $inSource = $false
    $curMethodName = ''
    $curSourceBuf = [System.Text.StringBuilder]::new()

    # Track optional AxForm DataSource/Control scope inside <SourceCode>
    $inDataSource = $false
    $inControl = $false
    $curScopeName = ''
    $inScopeNameEl = $false

    try {
        while ($reader.Read()) {
            $nt = $reader.NodeType
            if ($nt -eq [System.Xml.XmlNodeType]::Element) {
                $local = $reader.LocalName
                if ($reader.Depth -eq 1 -and $local -eq 'SourceCode') {
                    $inSourceCode = (-not $reader.IsEmptyElement)
                    continue
                }
                if (-not $inSourceCode) { continue }

                if ($local -eq 'Declaration' -and -not $inMethod) {
                    if ($wantDecl) {
                        $inDeclaration = (-not $reader.IsEmptyElement)
                        $declStartLine = $reader.LineNumber
                        $null = $declBuf.Clear()
                    }
                    continue
                }
                if ($local -eq 'DataSource' -and -not $inMethod) {
                    $inDataSource = (-not $reader.IsEmptyElement)
                    $curScopeName = ''
                    continue
                }
                if ($local -eq 'Control' -and -not $inMethod) {
                    $inControl = (-not $reader.IsEmptyElement)
                    $curScopeName = ''
                    continue
                }
                if (($inDataSource -or $inControl) -and -not $inMethod -and $local -eq 'Name') {
                    $inScopeNameEl = (-not $reader.IsEmptyElement)
                    continue
                }
                if ($local -eq 'Method' -and -not $inMethod) {
                    $inMethod = (-not $reader.IsEmptyElement)
                    $methodDepth = $reader.Depth
                    $methodStartLine = $reader.LineNumber
                    $curMethodName = ''
                    $null = $curSourceBuf.Clear()
                    continue
                }
                if ($inMethod -and $reader.Depth -eq ($methodDepth + 1)) {
                    if ($local -eq 'Name') { $inName = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'Source') { $inSource = (-not $reader.IsEmptyElement) }
                }
            } elseif ($nt -eq [System.Xml.XmlNodeType]::Text -or $nt -eq [System.Xml.XmlNodeType]::CDATA -or $nt -eq [System.Xml.XmlNodeType]::SignificantWhitespace) {
                if ($inDeclaration) {
                    $null = $declBuf.Append($reader.Value)
                } elseif ($inScopeNameEl) {
                    $curScopeName += $reader.Value
                } elseif ($inName) {
                    $curMethodName += $reader.Value
                } elseif ($inSource) {
                    $null = $curSourceBuf.Append($reader.Value)
                }
            } elseif ($nt -eq [System.Xml.XmlNodeType]::EndElement) {
                $local = $reader.LocalName
                if ($reader.Depth -eq 1 -and $local -eq 'SourceCode') {
                    $inSourceCode = $false
                    break
                }
                if ($inDeclaration -and $local -eq 'Declaration') {
                    $inDeclaration = $false
                    $found = [pscustomobject]@{
                        Member    = 'Declaration'
                        StartLine = $declStartLine
                        EndLine   = $reader.LineNumber
                        Source    = $declBuf.ToString()
                    }
                    break
                }
                if ($inScopeNameEl -and $local -eq 'Name') {
                    $inScopeNameEl = $false
                    $curScopeName = $curScopeName.Trim()
                }
                if ($inMethod) {
                    if ($inName -and $local -eq 'Name') {
                        $inName = $false
                        $curMethodName = $curMethodName.Trim()
                    } elseif ($inSource -and $local -eq 'Source') {
                        $inSource = $false
                    } elseif ($local -eq 'Method' -and $reader.Depth -eq $methodDepth) {
                        $inMethod = $false
                        $endLine = $reader.LineNumber
                        $qualified = if (-not [string]::IsNullOrWhiteSpace($curScopeName)) { "$curScopeName.$curMethodName" } else { $curMethodName }
                        $seenNames.Add($qualified)

                        $isMatch = $false
                        if (-not [string]::IsNullOrWhiteSpace($wantScope)) {
                            $isMatch = ($curScopeName -ieq $wantScope -and $curMethodName -ieq $wantName)
                        } else {
                            $isMatch = ($curMethodName -ieq $wantName)
                            if (-not $isMatch -and $wantDecl -and $curMethodName -ieq 'classDeclaration') {
                                $isMatch = $true
                            }
                        }

                        if ($isMatch) {
                            $found = [pscustomobject]@{
                                Member    = $qualified
                                StartLine = $methodStartLine
                                EndLine   = $endLine
                                Source    = $curSourceBuf.ToString()
                            }
                            break
                        }
                    }
                } elseif ($local -eq 'DataSource') {
                    $inDataSource = $false
                    $curScopeName = ''
                } elseif ($local -eq 'Control') {
                    $inControl = $false
                    $curScopeName = ''
                }
            }
        }
    } finally {
        $reader.Close()
    }

    if ($null -eq $found) {
        $suggestions = @($seenNames | Where-Object { $_ -like "*$wantName*" } | Select-Object -First 5)
        $hint = if ($suggestions.Count -gt 0) { " Close matches: $($suggestions -join ', ')." } else { '' }
        throw "Method '$Member' not found in $($Resolved.AxType) '$($Resolved.ElementName)'.$hint"
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Member: $($found.Member)")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    $lines.Add("Lines: $($found.StartLine)-$($found.EndLine)")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    $lines.Add('---')

    $bodyText = $found.Source -replace '\r\n', "`n" -replace '\r', "`n"
    $bodyLines = @($bodyText -split "`n")
    # Trim leading and trailing blank lines only, preserving internal indentation
    $firstNonEmpty = 0
    while ($firstNonEmpty -lt $bodyLines.Count -and [string]::IsNullOrWhiteSpace($bodyLines[$firstNonEmpty])) {
        $firstNonEmpty++
    }
    $lastNonEmpty = $bodyLines.Count - 1
    while ($lastNonEmpty -ge $firstNonEmpty -and [string]::IsNullOrWhiteSpace($bodyLines[$lastNonEmpty])) {
        $lastNonEmpty--
    }
    for ($i = $firstNonEmpty; $i -le $lastNonEmpty; $i++) {
        $lines.Add($bodyLines[$i])
    }

    return @($lines)
}

function Build-FormControlNode {
    param(
        [Parameter(Mandatory)][System.Xml.XmlElement]$ControlEl,
        [int]$Depth,
        [int]$MaxDepth,
        [string]$Filter
    )

    $name = Get-XmlChildText -Parent $ControlEl -LocalName 'Name'
    $ctrlType = Get-XmlChildText -Parent $ControlEl -LocalName 'Type'
    if ([string]::IsNullOrWhiteSpace($ctrlType)) {
        $ctrlType = ((Get-XmlXsiType -Element $ControlEl) -replace '^AxForm', '' -replace 'Control$', '')
    }
    if ([string]::IsNullOrWhiteSpace($ctrlType)) { $ctrlType = 'Control' }

    $ds = Get-XmlChildText -Parent $ControlEl -LocalName 'DataSource'
    $df = Get-XmlChildText -Parent $ControlEl -LocalName 'DataField'
    $dg = Get-XmlChildText -Parent $ControlEl -LocalName 'DataGroup'
    $dm = Get-XmlChildText -Parent $ControlEl -LocalName 'DataMethod'
    $mi = Get-XmlChildText -Parent $ControlEl -LocalName 'MenuItemName'
    $caption = Get-XmlChildText -Parent $ControlEl -LocalName 'Caption'
    $text = Get-XmlChildText -Parent $ControlEl -LocalName 'Text'

    $bindings = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($ds) -and -not [string]::IsNullOrWhiteSpace($df)) {
        $bindings.Add("$ds.$df")
    } elseif (-not [string]::IsNullOrWhiteSpace($df)) {
        $bindings.Add("Field=$df")
    }
    if (-not [string]::IsNullOrWhiteSpace($ds) -and -not [string]::IsNullOrWhiteSpace($dg)) {
        $bindings.Add("$ds.DataGroup=$dg")
    } elseif (-not [string]::IsNullOrWhiteSpace($dg)) {
        $bindings.Add("DataGroup=$dg")
    }
    if (-not [string]::IsNullOrWhiteSpace($dm)) { $bindings.Add("Method=$dm") }
    if (-not [string]::IsNullOrWhiteSpace($mi)) { $bindings.Add("MenuItem=$mi") }

    $bindStr = if ($bindings.Count -gt 0) { " ($($bindings -join ', '))" } else { '' }
    $label = "$name [$ctrlType]$bindStr"

    $hasFilter = -not [string]::IsNullOrWhiteSpace($Filter)
    $selfMatch = $false
    if ($hasFilter) {
        $searchable = "$name $df $dg $ds $dm $mi $caption $text"
        $selfMatch = ($name -like $Filter) -or ($df -like $Filter) -or ($dg -like $Filter) -or ($searchable -like $Filter)
    }

    $childNodes = [System.Collections.Generic.List[object]]::new()
    $hiddenChildCount = 0
    $controlsEl = Get-XmlChildElement -Parent $ControlEl -LocalName 'Controls'
    if ($null -ne $controlsEl) {
        $rawChildren = @(Get-XmlChildElements -Parent $controlsEl -LocalName 'AxFormControl')
        if (($Depth + 1) -lt $MaxDepth) {
            foreach ($ch in $rawChildren) {
                $built = Build-FormControlNode -ControlEl $ch -Depth ($Depth + 1) -MaxDepth $MaxDepth -Filter $Filter
                if ($null -ne $built) {
                    $childNodes.Add($built)
                }
            }
        } else {
            $hiddenChildCount = $rawChildren.Count
        }
    }

    if ($hasFilter -and -not $selfMatch -and $childNodes.Count -eq 0) {
        return $null
    }

    return [pscustomobject]@{
        Depth            = $Depth
        Label            = $label
        SelfMatch        = $selfMatch
        HiddenChildCount = $hiddenChildCount
        Children         = @($childNodes)
    }
}

function Emit-FormControlTree {
    param(
        [Parameter(Mandatory)][psobject]$Node,
        [Parameter(Mandatory)][System.Collections.Generic.List[string]]$Output,
        [bool]$MarkMatches
    )

    $indent = '  ' * $Node.Depth
    $hiddenSuffix = if ($Node.HiddenChildCount -gt 0) { " [+$($Node.HiddenChildCount) nested]" } else { '' }
    $matchSuffix = if ($MarkMatches -and $Node.SelfMatch) { '  <-- match' } else { '' }
    $Output.Add("$indent$($Node.Label)$hiddenSuffix$matchSuffix")
    foreach ($ch in $Node.Children) {
        Emit-FormControlTree -Node $ch -Output $Output -MarkMatches $MarkMatches
    }
}

function Get-XppFormControls {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [int]$MaxDepth = 5,
        [string]$Filter
    )

    if ($Resolved.AxType -notin @('AxForm', 'AxFormExtension')) {
        throw "-Mode Controls requires an AxForm or AxFormExtension element (got '$($Resolved.AxType)'). Pass -Type AxForm if a form shares the same name."
    }
    if ($MaxDepth -lt 1) {
        throw '-MaxDepth must be >= 1.'
    }

    $doc = Read-XmlDocumentSafe -Path $Resolved.FullPath
    $root = $doc.DocumentElement
    $hasFilter = -not [string]::IsNullOrWhiteSpace($Filter)

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Mode: Controls (MaxDepth=$MaxDepth)")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    if ($hasFilter) {
        $lines.Add("Filter: $Filter (showing matches with full ancestor chain)")
    }

    # DataSources
    $dsEl = Get-XmlChildElement -Parent $root -LocalName 'DataSources'
    $allDs = if ($null -ne $dsEl) { @(Get-XmlChildElements -Parent $dsEl) } else { @() }
    $lines.Add("DataSources ($($allDs.Count)):")
    foreach ($ds in $allDs) {
        $dsName = Get-XmlChildText -Parent $ds -LocalName 'Name'
        $dsTable = Get-XmlChildText -Parent $ds -LocalName 'Table'
        $joinSrc = Get-XmlChildText -Parent $ds -LocalName 'JoinSource'
        $linkType = Get-XmlChildText -Parent $ds -LocalName 'LinkType'
        $joinInfo = [System.Collections.Generic.List[string]]::new()
        if (-not [string]::IsNullOrWhiteSpace($joinSrc)) { $joinInfo.Add("JoinSource=$joinSrc") }
        if (-not [string]::IsNullOrWhiteSpace($linkType)) { $joinInfo.Add("LinkType=$linkType") }
        $joinSuffix = if ($joinInfo.Count -gt 0) { " ($($joinInfo -join ', '))" } else { '' }
        $lines.Add("  $dsName -> $dsTable$joinSuffix")
    }

    $lines.Add('Controls:')
    if ($Resolved.AxType -eq 'AxForm') {
        $designEl = Get-XmlChildElement -Parent $root -LocalName 'Design'
        $controlsEl = if ($null -ne $designEl) { Get-XmlChildElement -Parent $designEl -LocalName 'Controls' } else { $null }
        $topControls = if ($null -ne $controlsEl) { @(Get-XmlChildElements -Parent $controlsEl -LocalName 'AxFormControl') } else { @() }

        $emittedAny = $false
        foreach ($tc in $topControls) {
            $tree = Build-FormControlNode -ControlEl $tc -Depth 0 -MaxDepth $MaxDepth -Filter $Filter
            if ($null -ne $tree) {
                $emittedAny = $true
                Emit-FormControlTree -Node $tree -Output $lines -MarkMatches $hasFilter
            }
        }
        if (-not $emittedAny) {
            $lines.Add('  (no matching controls)')
        }
    } else {
        # AxFormExtension
        $controlsEl = Get-XmlChildElement -Parent $root -LocalName 'Controls'
        $extControls = if ($null -ne $controlsEl) { @(Get-XmlChildElements -Parent $controlsEl -LocalName 'AxFormExtensionControl') } else { @() }
        $emittedAny = $false
        foreach ($ec in $extControls) {
            $parentName = Get-XmlChildText -Parent $ec -LocalName 'Parent'
            $prevSib = Get-XmlChildText -Parent $ec -LocalName 'PreviousSibling'
            $fc = Get-XmlChildElement -Parent $ec -LocalName 'FormControl'
            if ($null -eq $fc) { continue }
            $tree = Build-FormControlNode -ControlEl $fc -Depth 1 -MaxDepth ($MaxDepth + 1) -Filter $Filter
            if ($null -ne $tree -or ($hasFilter -and $parentName -like $Filter)) {
                $emittedAny = $true
                $sibSuffix = if (-not [string]::IsNullOrWhiteSpace($prevSib)) { " (After=$prevSib)" } else { '' }
                $lines.Add("Parent: $parentName$sibSuffix")
                if ($null -ne $tree) {
                    Emit-FormControlTree -Node $tree -Output $lines -MarkMatches $hasFilter
                }
            }
        }
        if (-not $emittedAny) {
            $lines.Add('  (no matching extension controls)')
        }
    }

    return @($lines)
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

function Format-BoundedOutput {
    param(
        [AllowEmptyCollection()][string[]]$Lines,
        [int]$MaxLines = 150,
        [int]$MaxBytes = 12288
    )

    if ($MaxLines -lt 1) { throw '-MaxLines must be >= 1.' }
    if ($MaxBytes -lt 128) { throw '-MaxBytes must be >= 128.' }

    $arr = if ($null -eq $Lines) { @() } else { @($Lines) }
    $total = $arr.Count
    if ($total -eq 0) { return @() }

    $utf8 = [System.Text.Encoding]::UTF8
    $nlBytes = $utf8.GetByteCount([Environment]::NewLine)

    $totalBytes = 0
    for ($i = 0; $i -lt $total; $i++) {
        $totalBytes += $utf8.GetByteCount($arr[$i])
        if ($i -lt ($total - 1)) { $totalBytes += $nlBytes }
    }

    if ($total -le $MaxLines -and $totalBytes -le $MaxBytes) {
        return $arr
    }

    $suggestedMaxLines = [math]::Min(600, [math]::Max($MaxLines * 2, $total))
    $sampleFooter = "Truncated: showing $total of $total lines ($MaxBytes bytes) - re-run with -Filter or -MaxLines $suggestedMaxLines."
    $footerReserve = $utf8.GetByteCount($sampleFooter) + $nlBytes + 8

    $kept = [System.Collections.Generic.List[string]]::new()
    $usedBytes = 0
    $contentLineCap = [math]::Max(0, $MaxLines - 1)

    for ($i = 0; $i -lt $total -and $kept.Count -lt $contentLineCap; $i++) {
        $lineBytes = $utf8.GetByteCount($arr[$i])
        $sep = if ($kept.Count -gt 0) { $nlBytes } else { 0 }
        if (($usedBytes + $sep + $lineBytes + $footerReserve) -gt $MaxBytes) {
            break
        }
        $kept.Add($arr[$i])
        $usedBytes += $sep + $lineBytes
    }

    $shown = $kept.Count
    $sepForFooter = if ($shown -gt 0) { $nlBytes } else { 0 }
    $draftFooter = "Truncated: showing $shown of $total lines ($totalBytes bytes) - re-run with -Filter or -MaxLines $suggestedMaxLines."
    $emittedBytes = $usedBytes + $sepForFooter + $utf8.GetByteCount($draftFooter)
    $footer = "Truncated: showing $shown of $total lines ($emittedBytes bytes) - re-run with -Filter or -MaxLines $suggestedMaxLines."
    $kept.Add($footer)

    return @($kept)
}

function Invoke-XppMetadataView {
    param(
        [Parameter(Mandatory)][ValidateSet('Outline', 'Schema', 'Methods', 'Method', 'Controls', 'Extensions')][string]$Mode,
        [Parameter(Mandatory)][string]$Element,
        [string]$Type,
        [string]$Member,
        [string]$Filter,
        [switch]$WrappableOnly,
        [int]$MaxDepth = 5,
        [int]$MaxLines = 150,
        [int]$MaxBytes = 12288,
        [bool]$MaxBytesExplicit = $false,
        [string]$RefMetadata,
        [string]$CustomMetadata,
        [string]$EnvFile
    )

    $cfg = Resolve-XppMetadataConfig `
        -EnvFilePath $EnvFile `
        -RefMetadataPath $RefMetadata `
        -CustomMetadataPath $CustomMetadata

    if (-not [string]::IsNullOrWhiteSpace($Filter) -and $Filter -notmatch '[\*\?\[\]]') {
        $Filter = "*$Filter*"
    }

    $effectiveMaxBytes = $MaxBytes
    if (-not $MaxBytesExplicit -and $MaxLines -gt 150) {
        $effectiveMaxBytes = [math]::Min(49152, [math]::Max($MaxBytes, $MaxLines * 100))
    }

    $rawLines = $null
    if ($Mode -eq 'Extensions') {
        $elemName = $Element
        if (($Element.IndexOf('\') -ge 0) -or ($Element.IndexOf('/') -ge 0) -or $Element.EndsWith('.xml', [System.StringComparison]::OrdinalIgnoreCase)) {
            $resolved = Resolve-XppElementFile -Element $Element -Type $Type -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata
            $elemName = $resolved.ElementName
        }
        $rawLines = Find-XppExtensions -ElementName $elemName -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata -Filter $Filter
    } else {
        $resolved = Resolve-XppElementFile -Element $Element -Type $Type -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata
        switch ($Mode) {
            'Outline'  { $rawLines = Get-XppOutline -Resolved $resolved -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata }
            'Schema'   { $rawLines = Get-XppSchema -Resolved $resolved -Filter $Filter }
            'Methods'  { $rawLines = Get-XppMethods -Resolved $resolved -Filter $Filter -WrappableOnly:$WrappableOnly }
            'Method'   { $rawLines = Get-XppMethodBody -Resolved $resolved -Member $Member }
            'Controls' { $rawLines = Get-XppFormControls -Resolved $resolved -MaxDepth $MaxDepth -Filter $Filter }
        }
    }

    return (Format-BoundedOutput -Lines $rawLines -MaxLines $MaxLines -MaxBytes $effectiveMaxBytes)
}

if ($MyInvocation.InvocationName -ne '.') {
    $out = Invoke-XppMetadataView `
        -Mode $Mode `
        -Element $Element `
        -Type $Type `
        -Member $Member `
        -Filter $Filter `
        -WrappableOnly:$WrappableOnly `
        -MaxDepth $MaxDepth `
        -MaxLines $MaxLines `
        -MaxBytes $MaxBytes `
        -MaxBytesExplicit ($PSBoundParameters.ContainsKey('MaxBytes')) `
        -RefMetadata $RefMetadata `
        -CustomMetadata $CustomMetadata `
        -EnvFile $EnvFile

    foreach ($line in $out) {
        Write-Output $line
    }
}
