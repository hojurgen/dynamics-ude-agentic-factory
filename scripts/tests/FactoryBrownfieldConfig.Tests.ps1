$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$inventoryScript = Join-Path $repoRoot 'scripts\Get-FactoryRepoInventory.ps1'
$versionScript = Join-Path $repoRoot 'scripts\Set-ReleaseVersion.ps1'
$ppScript = Join-Path $repoRoot 'scripts\Invoke-PowerPlatformValidateDeploy.ps1'

. $inventoryScript
. $versionScript
. $ppScript

Describe 'Greenfield vs. Brownfield inventory & factory.config.yaml path overrides' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'detects a fresh template repo with MyFactoryCore placeholders as Greenfield' {
        $solOther = Join-Path $case 'src\power-platform\solutions\MyFactoryCore\src\Other'
        New-Item -ItemType Directory -Path $solOther -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $solOther 'Solution.xml'), @'
<ImportExportXml><SolutionManifest>
  <UniqueName>MyFactoryCore</UniqueName><Version>1.0.0.0</Version>
  <Publisher><UniqueName>MyFactory</UniqueName><CustomizationPrefix>myf</CustomizationPrefix></Publisher>
</SolutionManifest></ImportExportXml>
'@)

        $inv = Get-FactoryRepoInventory -RootPath $case
        $inv.DetectedMode | Should Be 'Greenfield'
        $inv.PowerPlatformSolutions.Count | Should Be 1
        $inv.PowerPlatformSolutions[0].UniqueName | Should Be 'MyFactoryCore'
        $inv.PowerPlatformSolutions[0].HasSrcSubfolder | Should Be $true
    }

    It 'detects custom X++ Metadata/, .rnrproj, and direct brownfield Dataverse solution folders as Brownfield' {
        $xppDesc = Join-Path $case 'Metadata\ContosoCore\Descriptor'
        $ppOther = Join-Path $case 'powerplatform\ContosoSales\Other'
        New-Item -ItemType Directory -Path $xppDesc, $ppOther -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $xppDesc 'ContosoCore.xml'), @'
<AxModelInfo><Name>ContosoCore</Name><Publisher>Contoso</Publisher><VersionMajor>1</VersionMajor><VersionMinor>0</VersionMinor><VersionBuild>0</VersionBuild><VersionRevision>0</VersionRevision></AxModelInfo>
'@)
        [System.IO.File]::WriteAllText((Join-Path $case 'ContosoCore.rnrproj'), '<Project/>')
        [System.IO.File]::WriteAllText((Join-Path $ppOther 'Solution.xml'), @'
<ImportExportXml><SolutionManifest>
  <UniqueName>ContosoSales</UniqueName><Version>1.0.0.0</Version>
  <Publisher><UniqueName>Contoso</UniqueName><CustomizationPrefix>cnt</CustomizationPrefix></Publisher>
</SolutionManifest></ImportExportXml>
'@)
        [System.IO.File]::WriteAllText((Join-Path $case 'factory.config.yaml'), @'
version: 1
mode: brownfield
power_platform:
  solutions_root: powerplatform
xpp:
  custom_metadata_path: Metadata
'@)

        $inv = Get-FactoryRepoInventory -RootPath $case
        $inv.DetectedMode | Should Be 'Brownfield'
        $inv.DetectedStack | Should Be 'both'
        ($inv.XppMetadataRoots -join ',') | Should Be 'Metadata'
        $inv.XppModels[0].ModelName | Should Be 'ContosoCore'
        $inv.LegacyProjectFiles.Count | Should Be 1
        ($inv.PowerPlatformRoots -join ',') | Should Be 'powerplatform'
        $inv.PowerPlatformSolutions[0].UniqueName | Should Be 'ContosoSales'
        $inv.PowerPlatformSolutions[0].HasSrcSubfolder | Should Be $false

        # Verify Set-ReleaseVersion respects factory.config.yaml brownfield paths
        $verRes = Set-ReleaseVersionFiles -RepoRoot $case -ReleaseId 'R-2026-01' -DryRun
        $verRes.UpdatedFiles.Count | Should Be 2
        ($verRes.UpdatedFiles | Where-Object Kind -eq 'DataverseSolution').NewVersion | Should Be '2026.1.0.0'
        ($verRes.UpdatedFiles | Where-Object Kind -eq 'XppModelDescriptor').NewVersion | Should Be '2026.1.0.0'

        # Verify Get-FactoryConfigPathValue resolves custom solutions_root
        $resolvedRoot = Get-FactoryConfigPathValue -RepoRoot $case -KeyName 'solutions_root' -DefaultRelative 'src\power-platform\solutions'
        $resolvedRoot | Should Be (Join-Path $case 'powerplatform')
    }
}
