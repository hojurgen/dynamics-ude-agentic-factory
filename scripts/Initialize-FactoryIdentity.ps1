<#
.SYNOPSIS
  Customizes a fresh clone of the Dynamics UDE Agentic Factory template with a customer-neutral identity.
.DESCRIPTION
  Replaces template placeholders (`MyFactoryCore`, `MyFactory`, `myf`, `MYF`, `ude-rel-`), renames the unpacked
  Dataverse solution folder, scaffolds extension-only F&O X++ custom & SysTest model descriptors under
  `src/xpp/Metadata`, and updates `.erp/xpp.json` without hand-writing `.rnrproj` or `.sln` files.
.PARAMETER FactoryName
  PascalCase factory / publisher / main X++ model name (e.g. `NorthwindFactory`).
.PARAMETER Prefix
  2-5 letter lowercase prefix for Dataverse columns (`<prefix>_`) and uppercase X++ element prefix (`<PREFIX>`).
.PARAMETER DisposablePrefix
  Lowercase disposable UDE prefix ending with `-` (e.g. `nwf-rel-`).
.PARAMETER WorkspaceRoot
  Repository root (defaults to parent of `scripts\`).
.PARAMETER SyncGitHubLabels
  When set, creates or updates the canonical factory GitHub labels (`spec-in-review`, `tdd-request`, `tdd-in-review`, `tdd-approved`, `config-only`, `release`, `teardown-ude`) via `gh label create --force`.
.EXAMPLE
  pwsh -NoProfile -File scripts\Initialize-FactoryIdentity.ps1 -FactoryName NorthwindFactory -Prefix nwf -DisposablePrefix nwf-rel- -SyncGitHubLabels
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[A-Z][A-Za-z0-9]{2,30}$')][string]$FactoryName,
    [Parameter(Mandatory)][ValidatePattern('^[a-z]{2,5}$')][string]$Prefix,
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]+-[a-z0-9-]+-$')][string]$DisposablePrefix,
    [string]$WorkspaceRoot = '',
    [switch]$SyncGitHubLabels
)

$ErrorActionPreference = 'Stop'
$root = if ($WorkspaceRoot) { $WorkspaceRoot } else { Split-Path -Path $PSScriptRoot -Parent }
$solutionName = "${FactoryName}Core"
$testModelName = "${FactoryName}Test"
$upperPrefix = $Prefix.ToUpperInvariant()
$labelFile = ($Prefix.Substring(0, 1).ToUpperInvariant() + $Prefix.Substring(1)) + 'Factory'

# 1. Rename unpacked Dataverse solution folder if still MyFactoryCore
$oldSol = Join-Path $root 'src\power-platform\solutions\MyFactoryCore'
$newSol = Join-Path $root "src\power-platform\solutions\$solutionName"
if ((Test-Path -LiteralPath $oldSol) -and -not (Test-Path -LiteralPath $newSol)) {
    Move-Item -LiteralPath $oldSol -Destination $newSol
    Write-Host "Renamed solution folder: MyFactoryCore -> $solutionName"
}

# 2. Replace template tokens across text files (excluding .git and binary files)
$replacements = @(
    @('MyFactoryCore', $solutionName),
    @('MyFactoryTest', $testModelName),
    @('MyFactory', $FactoryName),
    @('myfactory', $FactoryName.ToLowerInvariant()),
    @('ude-rel-', $DisposablePrefix),
    @('myf_', "${Prefix}_"),
    @('prefix: myf', "prefix: $Prefix"),
    @('`myf`', "``$Prefix``"),
    @('MYF', $upperPrefix)
)
$textExts = @('.md', '.yaml', '.yml', '.json', '.xml', '.ps1', '.mjs', '.js', '.ts', '.example', '.txt', '.csv')
$files = Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
    $_.FullName -notmatch '\\\.git\\' -and
    $_.FullName -ne $PSCommandPath -and
    ($textExts -contains $_.Extension.ToLowerInvariant() -or $_.Name -eq '.env.example')
}
$touched = 0
foreach ($f in $files) {
    $orig = [System.IO.File]::ReadAllText($f.FullName)
    $curr = $orig
    foreach ($r in $replacements) { $curr = $curr.Replace($r[0], $r[1]) }
    # Fix Solution.xml CustomizationPrefix tag cleanly
    if ($f.Name -eq 'Solution.xml') {
        $curr = $curr -replace '<CustomizationPrefix>myf</CustomizationPrefix>', "<CustomizationPrefix>$Prefix</CustomizationPrefix>"
    }
    if ($curr -cne $orig) {
        [System.IO.File]::WriteAllText($f.FullName, $curr, [System.Text.UTF8Encoding]::new($false))
        $touched++
    }
}
Write-Host "Updated identity tokens across $touched files."

# 3. Scaffold extension-only X++ custom model + companion SysTest model descriptors
$mainDescDir = Join-Path $root "src\xpp\Metadata\$FactoryName\Descriptor"
$mainModDir  = Join-Path $root "src\xpp\Metadata\$FactoryName\$FactoryName"
$testDescDir = Join-Path $root "src\xpp\Metadata\$testModelName\Descriptor"
$testModDir  = Join-Path $root "src\xpp\Metadata\$testModelName\$testModelName"

foreach ($d in @(
    $mainDescDir, (Join-Path $mainModDir 'AxClass'), (Join-Path $mainModDir 'AxTableExtension'),
    (Join-Path $mainModDir 'AxFormExtension'), (Join-Path $mainModDir 'AxDataEntityViewExtension'),
    (Join-Path $mainModDir 'AxEdt'), (Join-Path $mainModDir 'AxEnum'),
    (Join-Path $mainModDir 'AxLabelFile\LabelResources\en-US'), (Join-Path $mainModDir 'AxSkills'),
    $testDescDir, (Join-Path $testModDir 'AxClass')
)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }

$mainXml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxModelInfo xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Customization>DoNotAllow</Customization>
  <Description>Extension-only custom F&amp;O model for $FactoryName.</Description>
  <DisplayName>$FactoryName</DisplayName>
  <Id>897101</Id>
  <Layer>14</Layer>
  <ModelModule>$FactoryName</ModelModule>
  <ModuleReferences xmlns:d2p1="http://schemas.microsoft.com/2003/10/Serialization/Arrays">
    <d2p1:string>ApplicationFoundation</d2p1:string>
    <d2p1:string>ApplicationPlatform</d2p1:string>
    <d2p1:string>ApplicationCommon</d2p1:string>
    <d2p1:string>ApplicationSuite</d2p1:string>
    <d2p1:string>ContactPerson</d2p1:string>
    <d2p1:string>CreditManagement</d2p1:string>
    <d2p1:string>Currency</d2p1:string>
    <d2p1:string>Dimensions</d2p1:string>
    <d2p1:string>Directory</d2p1:string>
    <d2p1:string>Ledger</d2p1:string>
    <d2p1:string>PersonnelCore</d2p1:string>
    <d2p1:string>Tax</d2p1:string>
  </ModuleReferences>
  <Name>$FactoryName</Name>
  <Publisher>$FactoryName</Publisher>
  <VersionBuild>0</VersionBuild>
  <VersionMajor>1</VersionMajor>
  <VersionMinor>0</VersionMinor>
  <VersionRevision>0</VersionRevision>
</AxModelInfo>
"@
[System.IO.File]::WriteAllText((Join-Path $mainDescDir "$FactoryName.xml"), $mainXml, [System.Text.UTF8Encoding]::new($false))

$testXml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxModelInfo xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Customization>DoNotAllow</Customization>
  <Description>SysTest unit tests for $FactoryName.</Description>
  <DisplayName>$testModelName</DisplayName>
  <Id>897102</Id>
  <Layer>14</Layer>
  <ModelModule>$testModelName</ModelModule>
  <ModuleReferences xmlns:d2p1="http://schemas.microsoft.com/2003/10/Serialization/Arrays">
    <d2p1:string>ApplicationFoundation</d2p1:string>
    <d2p1:string>ApplicationPlatform</d2p1:string>
    <d2p1:string>ApplicationCommon</d2p1:string>
    <d2p1:string>ApplicationSuite</d2p1:string>
    <d2p1:string>ContactPerson</d2p1:string>
    <d2p1:string>Currency</d2p1:string>
    <d2p1:string>Directory</d2p1:string>
    <d2p1:string>$FactoryName</d2p1:string>
    <d2p1:string>TestEssentials</d2p1:string>
  </ModuleReferences>
  <Name>$testModelName</Name>
  <Publisher>$FactoryName</Publisher>
  <VersionBuild>0</VersionBuild>
  <VersionMajor>1</VersionMajor>
  <VersionMinor>0</VersionMinor>
  <VersionRevision>0</VersionRevision>
</AxModelInfo>
"@
[System.IO.File]::WriteAllText((Join-Path $testDescDir "$testModelName.xml"), $testXml, [System.Text.UTF8Encoding]::new($false))

# 4. Scaffold base AxLabelFile descriptor + empty en-US label resource
$lblDesc = @"
<?xml version="1.0" encoding="utf-8"?>
<AxLabelFile xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>${labelFile}_en-US</Name>
  <LabelContentFileName>${labelFile}.en-US.label.txt</LabelContentFileName>
  <LabelFileId>${labelFile}</LabelFileId>
  <Language>en-US</Language>
  <RelativeUriInModelStore>${labelFile}\LabelResources\en-US\${labelFile}.en-US.label.txt</RelativeUriInModelStore>
</AxLabelFile>
"@
[System.IO.File]::WriteAllText((Join-Path $mainModDir "AxLabelFile\${labelFile}_en-US.xml"), $lblDesc, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $mainModDir "AxLabelFile\LabelResources\en-US\${labelFile}.en-US.label.txt"), "ModelReady=$FactoryName model initialized.`r`n ;Base label entry.`r`n", [System.Text.UTF8Encoding]::new($false))

# 5. Update .erp/xpp.json for pac package compile/deploy
$erpDir = Join-Path $root '.erp'
New-Item -ItemType Directory -Path $erpDir -Force | Out-Null
$erpJson = @{
    models     = @($FactoryName, $testModelName)
    sourceRoot = './src/xpp/Metadata'
} | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText((Join-Path $erpDir 'xpp.json'), $erpJson, [System.Text.UTF8Encoding]::new($false))

# 6. Optionally bootstrap canonical factory GitHub labels (GitHub Use-this-template does not copy labels)
if ($SyncGitHubLabels) {
    $ghCmd = Get-Command gh -ErrorAction SilentlyContinue
    if (-not $ghCmd) { throw "gh CLI not found on PATH; cannot sync GitHub labels." }
    $factoryLabels = @(
        @{ Name = 'spec-in-review'; Color = '0E8A16'; Desc = 'Sanitized Story Spec awaiting Product Owner approval' },
        @{ Name = 'tdd-request';    Color = '1D76DB'; Desc = 'Approved Spec ready for Technical Design Document authoring' },
        @{ Name = 'tdd-in-review';  Color = 'FBCA04'; Desc = 'Technical Design Document posted on issue and awaiting review' },
        @{ Name = 'tdd-approved';   Color = '5319E7'; Desc = 'Approved Technical Design Document ready to bundle into a Release' },
        @{ Name = 'config-only';      Color = '006B75'; Desc = 'Standard-fit configuration change (zero custom code)' },
        @{ Name = 'release';          Color = 'D93F0B'; Desc = 'Release tracker bundling approved TDDs and Config changes' },
        @{ Name = 'provision-ude';    Color = '0052CC'; Desc = 'Opt in to provisioning an isolated Story UDE for a PR targeting release/*' },
        @{ Name = 'provision-pp-ude'; Color = '0E8A16'; Desc = 'Opt in to provisioning a fast DataverseSandbox Story UDE for a Power Platform PR targeting release/*' },
        @{ Name = 'teardown-ude';     Color = 'B60205'; Desc = 'Trigger guarded teardown of a Disposable UDE (Release UDE or Story UDE)' }
    )
    Push-Location $root
    try {
        foreach ($lbl in $factoryLabels) {
            & gh label create $lbl.Name --color $lbl.Color --description $lbl.Desc --force | Out-Null
        }
        Write-Host "Synced $($factoryLabels.Count) canonical factory GitHub labels."
    } finally {
        Pop-Location
    }
}

Write-Host "Initialized $FactoryName (prefix=$Prefix, solution=$solutionName, label=$labelFile, disposable=$DisposablePrefix)"
