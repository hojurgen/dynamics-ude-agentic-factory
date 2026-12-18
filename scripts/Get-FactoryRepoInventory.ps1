<#
.SYNOPSIS
  Read-only repository inventory for Greenfield vs. Brownfield factory configuration (/configure-factory).
.DESCRIPTION
  Scans a workspace without modifying any files to detect:
  - Whether the repo is a fresh Greenfield template clone (MyFactory/MyFactoryCore placeholders) or an
    existing Brownfield Dynamics 365 F&O / Power Platform repository.
  - Existing F&O X++ custom metadata roots (Descriptor/*.xml with <AxModelInfo>), model names, and .rnrproj/.sln files.
  - Existing unpacked Power Platform / Dataverse solutions (*/src/Other/Solution.xml or */Other/Solution.xml),
    publishers, prefixes, versions, .cdsproj files, and Workflows/ folders.
  - Git default branch and presence of factory files (factory.config.yaml, AGENTS.md, CODEOWNERS, workflows).
.PARAMETER WorkspaceRoot
  Repository root to inspect (defaults to parent of scripts\).
.PARAMETER Json
  Emit machine-readable JSON (used by the configure-factory skill).
#>
[CmdletBinding()]
param(
    [string]$WorkspaceRoot = '',
    [switch]$Json
)

$ErrorActionPreference = 'Stop'

function Get-FactoryRepoInventory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RootPath)

    $root = [System.IO.Path]::GetFullPath($RootPath).TrimEnd('\', '/')
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "WorkspaceRoot does not exist: '$root'."
    }

    function To-Rel([string]$fullPath) {
        return $fullPath.Substring($root.Length).TrimStart('\', '/').Replace('\', '/')
    }

    # Skip heavy/irrelevant directories
    $skipDirs = @('.git', 'node_modules', 'bin', 'obj', 'XppMetadata', 'artifacts', '.vs', '.vscode')
    $allFiles = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($root)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($sub in (Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue)) {
            if ($skipDirs -contains $sub.Name) { continue }
            $stack.Push($sub.FullName)
        }
        foreach ($f in (Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) {
            $allFiles.Add($f)
        }
    }

    # 1. Discover X++ AxModelInfo descriptors
    $xppModels = [System.Collections.Generic.List[object]]::new()
    $xppRootSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $allFiles) {
        if ($f.Extension -ne '.xml') { continue }
        if ($f.Directory.Name -ne 'Descriptor') { continue }
        $raw = [System.IO.File]::ReadAllText($f.FullName)
        if ($raw -notmatch '<AxModelInfo\b') { continue }
        $pkgDir = $f.Directory.Parent
        $metaRoot = if ($pkgDir -and $pkgDir.Parent) { $pkgDir.Parent.FullName } else { '' }
        if ($metaRoot) { $null = $xppRootSet.Add((To-Rel $metaRoot)) }
        $modelName = if ($raw -match '<Name>([^<]+)</Name>') { $Matches[1].Trim() } else { $f.BaseName }
        $publisher = if ($raw -match '<Publisher>([^<]+)</Publisher>') { $Matches[1].Trim() } else { '' }
        $xppModels.Add([pscustomobject]@{
            ModelName     = $modelName
            PackageName   = if ($pkgDir) { $pkgDir.Name } else { $modelName }
            Publisher     = $publisher
            MetadataRoot  = if ($metaRoot) { To-Rel $metaRoot } else { '' }
            DescriptorRel = To-Rel $f.FullName
        })
    }

    $rnrprojFiles = @($allFiles | Where-Object { $_.Extension -in @('.rnrproj', '.sln') } | ForEach-Object { To-Rel $_.FullName })

    # 2. Discover unpacked Dataverse solutions (*/src/Other/Solution.xml or */Other/Solution.xml)
    $ppSolutions = [System.Collections.Generic.List[object]]::new()
    $ppRootSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $allFiles) {
        if ($f.Name -ne 'Solution.xml') { continue }
        if ($f.Directory.Name -ne 'Other') { continue }
        $raw = [System.IO.File]::ReadAllText($f.FullName)
        if ($raw -notmatch '<SolutionManifest\b') { continue }

        $srcOrSolDir = $f.Directory.Parent
        $hasSrcSubfolder = ($srcOrSolDir.Name -eq 'src')
        $solDir = if ($hasSrcSubfolder -and $srcOrSolDir.Parent) { $srcOrSolDir.Parent } else { $srcOrSolDir }
        $solRoot = if ($solDir -and $solDir.Parent) { $solDir.Parent.FullName } else { '' }
        if ($solRoot) { $null = $ppRootSet.Add((To-Rel $solRoot)) }

        $uniqueName = if ($raw -match '<UniqueName>([^<]+)</UniqueName>') { $Matches[1].Trim() } else { $solDir.Name }
        $version = if ($raw -match '<Version>([^<]+)</Version>') { $Matches[1].Trim() } else { '1.0.0.0' }
        $pubBlock = if ($raw -match '(?s)<Publisher>(.*?)</Publisher>') { $Matches[1] } else { '' }
        $pubName = if ($pubBlock -match '<UniqueName>([^<]+)</UniqueName>') { $Matches[1].Trim() } else { '' }
        $prefix = if ($pubBlock -match '<CustomizationPrefix>([^<]+)</CustomizationPrefix>') { $Matches[1].Trim() } else { '' }

        $cdsProj = Get-ChildItem -LiteralPath $solDir.FullName -Filter '*.cdsproj' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        $hasWorkflows = Test-Path -LiteralPath (Join-Path $srcOrSolDir.FullName 'Workflows') -PathType Container

        $ppSolutions.Add([pscustomobject]@{
            UniqueName      = $uniqueName
            Version         = $version
            Publisher       = $pubName
            Prefix          = $prefix
            FolderName      = $solDir.Name
            SolutionsRoot   = if ($solRoot) { To-Rel $solRoot } else { '' }
            SolutionRelPath = To-Rel $solDir.FullName
            HasSrcSubfolder = $hasSrcSubfolder
            HasCdsProj      = [bool]$cdsProj
            HasWorkflows    = $hasWorkflows
        })
    }

    # 3. Git default branch
    $defaultBranch = 'main'
    if (Test-Path -LiteralPath (Join-Path $root '.git')) {
        try {
            $b = (& git -C $root rev-parse --abbrev-ref HEAD 2>$null)
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($b) -and $b -ne 'HEAD') {
                $defaultBranch = $b.Trim()
            }
        } catch { }
    }

    # 4. Detect Greenfield vs. Brownfield
    $hasTemplatePlaceholder = ($ppSolutions | Where-Object { $_.UniqueName -eq 'MyFactoryCore' -or $_.Prefix -eq 'myf' }).Count -gt 0
    $nonTemplateSolutions = @($ppSolutions | Where-Object { $_.UniqueName -ne 'MyFactoryCore' -and $_.Prefix -ne 'myf' })
    $hasCustomXpp = ($xppModels.Count -gt 0)
    $hasNonDefaultPaths = (@($xppRootSet) | Where-Object { $_ -ne 'src/xpp/Metadata' }).Count -gt 0 -or
                          (@($ppRootSet) | Where-Object { $_ -ne 'src/power-platform/solutions' }).Count -gt 0

    $detectedMode = if ($hasTemplatePlaceholder -and $nonTemplateSolutions.Count -eq 0 -and -not $hasCustomXpp) {
        'Greenfield'
    } elseif ($hasCustomXpp -or $nonTemplateSolutions.Count -gt 0 -or $rnrprojFiles.Count -gt 0 -or $hasNonDefaultPaths) {
        'Brownfield'
    } else {
        'Greenfield'
    }

    $detectedStack = if ($hasCustomXpp -and $ppSolutions.Count -gt 0) { 'both' }
                     elseif ($hasCustomXpp) { 'fno' }
                     elseif ($ppSolutions.Count -gt 0) { 'power-platform' }
                     else { 'both' }

    return [pscustomobject]@{
        WorkspaceRoot          = $root
        DetectedMode           = $detectedMode
        DetectedStack          = $detectedStack
        DefaultBranch          = $defaultBranch
        XppMetadataRoots       = @($xppRootSet)
        XppModels              = $xppModels.ToArray()
        LegacyProjectFiles     = $rnrprojFiles
        PowerPlatformRoots     = @($ppRootSet)
        PowerPlatformSolutions = $ppSolutions.ToArray()
        ExistingFactoryFiles   = [pscustomobject]@{
            FactoryConfigYaml = Test-Path -LiteralPath (Join-Path $root 'factory.config.yaml') -PathType Leaf
            AgentsMd          = Test-Path -LiteralPath (Join-Path $root 'AGENTS.md') -PathType Leaf
            Codeowners        = Test-Path -LiteralPath (Join-Path $root '.github\CODEOWNERS') -PathType Leaf
            ProvisionWorkflow = Test-Path -LiteralPath (Join-Path $root '.github\workflows\provision-release-ude.yml') -PathType Leaf
            TeardownWorkflow  = Test-Path -LiteralPath (Join-Path $root '.github\workflows\teardown-release-ude.yml') -PathType Leaf
            IntakeAgentSpec   = Test-Path -LiteralPath (Join-Path $root 'copilot-studio\intake-agent\agent-spec.md') -PathType Leaf
            PlaywrightTests   = Test-Path -LiteralPath (Join-Path $root 'tests\playwright\package.json') -PathType Leaf
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $resolvedRoot = if (-not [string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
        $WorkspaceRoot
    } else {
        Split-Path -Path $PSScriptRoot -Parent
    }
    $inv = Get-FactoryRepoInventory -RootPath $resolvedRoot
    if ($Json) {
        $inv | ConvertTo-Json -Depth 6
    } else {
        Write-Host "Factory Repository Inventory ($($inv.WorkspaceRoot))"
        Write-Host "  Detected mode    : $($inv.DetectedMode)"
        Write-Host "  Detected stack   : $($inv.DetectedStack)"
        Write-Host "  Current branch   : $($inv.DefaultBranch)"
        Write-Host "  X++ roots        : $(if ($inv.XppMetadataRoots.Count) { $inv.XppMetadataRoots -join ', ' } else { '(none)' })"
        Write-Host "  X++ models       : $(if ($inv.XppModels.Count) { ($inv.XppModels.ModelName) -join ', ' } else { '(none)' })"
        Write-Host "  Legacy proj/sln  : $($inv.LegacyProjectFiles.Count)"
        Write-Host "  PP roots         : $(if ($inv.PowerPlatformRoots.Count) { $inv.PowerPlatformRoots -join ', ' } else { '(none)' })"
        Write-Host "  PP solutions     : $(if ($inv.PowerPlatformSolutions.Count) { ($inv.PowerPlatformSolutions.UniqueName) -join ', ' } else { '(none)' })"
    }
}
