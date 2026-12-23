$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$xppScript = Join-Path $repoRoot 'scripts\Invoke-XppBuildValidate.ps1'
$ppScript = Join-Path $repoRoot 'scripts\Invoke-PowerPlatformValidateDeploy.ps1'
$unifiedScript = Join-Path $repoRoot 'scripts\Invoke-UnifiedPackageBuild.ps1'
$releaseVerScript = Join-Path $repoRoot 'scripts\Set-ReleaseVersion.ps1'

. $xppScript
. $ppScript
. $unifiedScript
. $releaseVerScript

Describe 'Multi-Model X++ topological dependency DAG (Resolve-XppModelBuildOrder)' {
    BeforeEach {
        $script:tmpMeta = Join-Path $env:TEMP ('pester-xpp-dag-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:tmpMeta -Force | Out-Null
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:tmpMeta) { Remove-Item -LiteralPath $script:tmpMeta -Recurse -Force }
    }

    function New-MockModelDescriptor {
        param([string]$Root, [string]$Pkg, [string]$Model, [string[]]$Refs = @())
        $descDir = Join-Path (Join-Path $Root $Pkg) 'Descriptor'
        New-Item -ItemType Directory -Path $descDir -Force | Out-Null
        $refXml = ($Refs | ForEach-Object { "<d2p1:string>$_</d2p1:string>" }) -join ''
        $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxModelInfo xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Customization>DoNotAllow</Customization>
  <ModelModule>$Pkg</ModelModule>
  <ModuleReferences xmlns:d2p1="http://schemas.microsoft.com/2003/10/Serialization/Arrays">$refXml</ModuleReferences>
  <Name>$Model</Name>
</AxModelInfo>
"@
        Set-Content -LiteralPath (Join-Path $descDir "$Model.xml") -Value $xml -Encoding utf8
    }

    It 'orders dependent custom models before consumers and SysTest models last' {
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppIntegrations' -Model 'AppIntegrations' -Refs @('ApplicationSuite', 'AppFinance')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppCore' -Model 'AppCore' -Refs @('ApplicationSuite')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppFinance' -Model 'AppFinance' -Refs @('AppCore')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppCoreTest' -Model 'AppCoreTest' -Refs @('AppCore')

        $order = @(Resolve-XppModelBuildOrder -CustomMetadata $script:tmpMeta)
        ($order | ForEach-Object { $_.Package }) -join '->' | Should Be 'AppCore->AppFinance->AppIntegrations->AppCoreTest'
    }

    It 'excludes *Test models when -ExcludeTestModels is set' {
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppCore' -Model 'AppCore' -Refs @('ApplicationSuite')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppCoreTest' -Model 'AppCoreTest' -Refs @('AppCore')

        $order = @(Resolve-XppModelBuildOrder -CustomMetadata $script:tmpMeta -ExcludeTestModels)
        $order.Count | Should Be 1
        $order[0].Package | Should Be 'AppCore'
    }

    It 'aggregates multiple models in the same X++ package without overwriting or false self-cycles' {
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppBase' -Model 'AppBase' -Refs @('ApplicationSuite')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppShared' -Model 'AppSharedCore' -Refs @('ApplicationSuite', 'AppShared')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppShared' -Model 'AppSharedExt' -Refs @('ApplicationSuite', 'AppBase', 'AppShared')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'AppConsumer' -Model 'AppConsumer' -Refs @('AppShared')

        $order = @(Resolve-XppModelBuildOrder -CustomMetadata $script:tmpMeta)
        ($order | ForEach-Object { $_.Package }) -join '->' | Should Be 'AppBase->AppShared->AppConsumer'

        $shared = $order | Where-Object { $_.Package -eq 'AppShared' }
        $shared.Model | Should Be 'AppSharedCore'
        ($shared.Models -is [System.Collections.Generic.List[string]]) | Should Be $true
        ($shared.Models -join ',') | Should Be 'AppSharedCore,AppSharedExt'
        ($shared.References -join ',') | Should Be 'ApplicationSuite,AppBase'
        ($shared.References -contains 'AppShared') | Should Be $false
    }

    It 'throws cleanly on circular custom module dependencies' {
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'PkgA' -Model 'PkgA' -Refs @('PkgB')
        New-MockModelDescriptor -Root $script:tmpMeta -Pkg 'PkgB' -Model 'PkgB' -Refs @('PkgA')

        { Resolve-XppModelBuildOrder -CustomMetadata $script:tmpMeta } | Should Throw 'Circular X++ module dependency'
    }
}

Describe 'Power Platform Multi-Solution & .cdsproj project detection' {
    BeforeEach {
        $script:tmpPp = Join-Path $env:TEMP ('pester-pp-multi-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:tmpPp -Force | Out-Null
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:tmpPp) { Remove-Item -LiteralPath $script:tmpPp -Recurse -Force }
    }

    It 'discovers all unpacked solutions in order when -All is passed and respects explicit -ExplicitSolutions' {
        foreach ($s in @('SolB_Apps', 'SolA_Core')) {
            $other = Join-Path $script:tmpPp "$s\src\Other"
            New-Item -ItemType Directory -Path $other -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $other 'Solution.xml') -Value '<ImportExportXml />'
        }

        $all = @(Get-OrderedSolutions -SolutionsRoot $script:tmpPp -All)
        ($all -join ',') | Should Be 'SolA_Core,SolB_Apps'

        $explicit = @(Get-OrderedSolutions -SolutionsRoot $script:tmpPp -ExplicitSolutions @('SolB_Apps', 'SolA_Core'))
        ($explicit -join ',') | Should Be 'SolB_Apps,SolA_Core'
    }

    It 'selects DotnetCdsProj mode when a .cdsproj contains ProjectReference elements and PacSolutionPack otherwise' {
        $solXmlOnly = Join-Path $script:tmpPp 'DeclarativeOnly'
        New-Item -ItemType Directory -Path $solXmlOnly -Force | Out-Null
        (Resolve-SolutionBuildMode -SolutionDir $solXmlOnly).Mode | Should Be 'PacSolutionPack'

        $solProCode = Join-Path $script:tmpPp 'WithPlugin'
        New-Item -ItemType Directory -Path $solProCode -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solProCode 'WithPlugin.cdsproj') -Value '<Project><ItemGroup><ProjectReference Include="..\..\plugins\MyPlugin\MyPlugin.csproj" /></ItemGroup></Project>'
        $mode = Resolve-SolutionBuildMode -SolutionDir $solProCode
        $mode.Mode | Should Be 'DotnetCdsProj'
        $mode.ProjectReferences.Count | Should Be 1
    }
}

Describe 'Unified Deployable Package Plan (F&O + Dataverse)' {
    BeforeEach {
        $script:tmpUni = Join-Path $env:TEMP ('pester-unified-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:tmpUni -Force | Out-Null
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:tmpUni) { Remove-Item -LiteralPath $script:tmpUni -Recurse -Force }
    }

    function New-UnifiedFixture {
        param(
            [Parameter(Mandatory)][string]$Root,
            [switch]$BrownfieldConfig
        )

        $repo = Join-Path $Root 'repo'
        $outDir = Join-Path $Root 'pkg-out'
        $metaRel = if ($BrownfieldConfig) { 'Metadata' } else { 'src\xpp\Metadata' }
        $solRel = if ($BrownfieldConfig) { 'powerplatform\solutions' } else { 'src\power-platform\solutions' }

        if ($BrownfieldConfig) {
            New-Item -ItemType Directory -Path $repo -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $repo 'factory.config.yaml') -Value @"
version: 1
mode: brownfield
xpp:
  custom_metadata_path: Metadata
power_platform:
  solutions_root: powerplatform/solutions
"@ -Encoding utf8
        }

        # Multi-model X++ package (CorePkg with two models + self-reference) and dependent AppPkg
        $coreDesc = Join-Path $repo "$metaRel\CorePkg\Descriptor"
        $appDesc = Join-Path $repo "$metaRel\AppPkg\Descriptor"
        New-Item -ItemType Directory -Path $coreDesc, $appDesc -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $coreDesc 'CoreAlpha.xml') -Value @'
<AxModelInfo xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <ModelModule>CorePkg</ModelModule>
  <ModuleReferences xmlns:d2p1="http://schemas.microsoft.com/2003/10/Serialization/Arrays"><d2p1:string>ApplicationSuite</d2p1:string><d2p1:string>CorePkg</d2p1:string></ModuleReferences>
  <Name>CoreAlpha</Name>
</AxModelInfo>
'@ -Encoding utf8
        Set-Content -LiteralPath (Join-Path $coreDesc 'CoreBeta.xml') -Value @'
<AxModelInfo xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <ModelModule>CorePkg</ModelModule>
  <ModuleReferences xmlns:d2p1="http://schemas.microsoft.com/2003/10/Serialization/Arrays"><d2p1:string>ApplicationFoundation</d2p1:string><d2p1:string>ApplicationSuite</d2p1:string></ModuleReferences>
  <Name>CoreBeta</Name>
</AxModelInfo>
'@ -Encoding utf8
        Set-Content -LiteralPath (Join-Path $appDesc 'AppExt.xml') -Value @'
<AxModelInfo xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <ModelModule>AppPkg</ModelModule>
  <ModuleReferences xmlns:d2p1="http://schemas.microsoft.com/2003/10/Serialization/Arrays"><d2p1:string>CorePkg</d2p1:string></ModuleReferences>
  <Name>AppExt</Name>
</AxModelInfo>
'@ -Encoding utf8

        # Unpacked solution (direct Other\Solution.xml when Brownfield, src\Other\Solution.xml otherwise)
        $unpackedOther = if ($BrownfieldConfig) {
            Join-Path $repo "$solRel\SolUnpacked\Other"
        } else {
            Join-Path $repo "$solRel\SolUnpacked\src\Other"
        }
        New-Item -ItemType Directory -Path $unpackedOther -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $unpackedOther 'Solution.xml') -Value '<ImportExportXml><SolutionManifest><UniqueName>SolUnpacked</UniqueName></SolutionManifest></ImportExportXml>' -Encoding utf8

        # .cdsproj solution
        $cdsSolDir = Join-Path $repo "$solRel\SolProCode"
        $cdsOther = Join-Path $cdsSolDir 'src\Other'
        New-Item -ItemType Directory -Path $cdsOther -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $cdsOther 'Solution.xml') -Value '<ImportExportXml><SolutionManifest><UniqueName>SolProCode</UniqueName></SolutionManifest></ImportExportXml>' -Encoding utf8
        Set-Content -LiteralPath (Join-Path $cdsSolDir 'SolProCode.cdsproj') -Value '<Project Sdk="Microsoft.NET.Sdk" />' -Encoding utf8

        return [pscustomobject]@{
            RepoRoot = $repo
            OutDir   = $outDir
        }
    }

    It 'resolves a combined DryRun plan including discovered X++ models and Power Platform solutions' {
        $plan = Resolve-UnifiedPackagePlan -RepoRoot $repoRoot -ReleaseId 'R-2026-01' -PackageType 'Managed'
        $plan.ReleaseId | Should Be 'R-2026-01'
        $plan.PackageType | Should Be 'Managed'
        $plan.Solutions.Count | Should BeGreaterThan 0
        $plan.Steps.Count | Should Be $plan.PlannedCommands.Count
        ($plan.PlannedCommands -join "`n") | Should Match 'pac package init'
        ($plan.PlannedCommands -join "`n") | Should Match 'pac package add-solution'
    }

    It 'aggregates multi-model packages, honors brownfield config, and guarantees Steps/PlannedCommands parity with pac 2.13.1 contracts' {
        $fx = New-UnifiedFixture -Root $script:tmpUni -BrownfieldConfig
        $plan = Resolve-UnifiedPackagePlan -RepoRoot $fx.RepoRoot -ReleaseId 'R-2026-02' -OutputDirectory $fx.OutDir -PackageType 'Managed'

        # Multi-model per-package aggregation and DAG order
        ($plan.XppModels | ForEach-Object { $_.Package }) -join '->' | Should Be 'CorePkg->AppPkg'
        $core = $plan.XppModels[0]
        $core.Model | Should Be 'CoreAlpha'
        ($core.Models -is [System.Collections.Generic.List[string]]) | Should Be $true
        ($core.Models -join ',') | Should Be 'CoreAlpha,CoreBeta'
        ($core.References -join ',') | Should Be 'ApplicationSuite,ApplicationFoundation'
        ($core.References -contains 'CorePkg') | Should Be $false

        # Brownfield direct Other\Solution.xml support
        $unpacked = $plan.Solutions | Where-Object { $_.Name -eq 'SolUnpacked' }
        $unpacked.SourcePath | Should Be (Join-Path $fx.RepoRoot 'powerplatform\solutions\SolUnpacked')

        # Exact 1:1 parity between Steps.DisplayCommand and PlannedCommands
        $plan.Steps.Count | Should Be $plan.PlannedCommands.Count
        for ($i = 0; $i -lt $plan.Steps.Count; $i++) {
            $plan.Steps[$i].DisplayCommand | Should Be $plan.PlannedCommands[$i]
            $plan.Steps[$i].Id | Should Not BeNullOrEmpty
            $plan.Steps[$i].Kind | Should Not BeNullOrEmpty
            $plan.Steps[$i].Executable | Should Not BeNullOrEmpty
            $plan.Steps[$i].WorkingDirectory | Should Not BeNullOrEmpty
        }

        # Verified pac 2.13.1 X++ compile contract (outputs outside RepoRoot)
        $compileStep = $plan.Steps | Where-Object { $_.Kind -eq 'XppCompile' }
        $compileStep.Executable | Should Be 'pac'
        ($compileStep.Arguments -join ' ') | Should Match 'package compile --package-type erp --solution-root'
        ($compileStep.Arguments -join ' ') | Should Match '--model CoreAlpha,CoreBeta,AppExt'
        $plan.ErpOutputDirectory.StartsWith($fx.RepoRoot, [System.StringComparison]::OrdinalIgnoreCase) | Should Be $false

        # Verified .cdsproj build + pac package add-reference inside outDir
        $addRefStep = $plan.Steps | Where-Object { $_.Kind -eq 'PackageAddReference' }
        $addRefStep.Executable | Should Be 'pac'
        $addRefStep.WorkingDirectory | Should Be $fx.OutDir
        ($addRefStep.Arguments -join ' ') | Should Match 'package add-reference --path'
        $addRefStep.DisplayCommand | Should Match 'pac package add-reference'

        # Verified --package-type xpp on pac package add-external-package inside outDir
        $extSteps = @($plan.Steps | Where-Object { $_.Kind -eq 'PackageAddExternalXpp' })
        $extSteps.Count | Should Be 2
        foreach ($es in $extSteps) {
            $es.WorkingDirectory | Should Be $fx.OutDir
            ($es.Arguments -contains '--package-type') | Should Be $true
            ($es.Arguments -contains 'xpp') | Should Be $true
            $es.DisplayCommand | Should Match '--package-type xpp'
        }

        # Live step executor runs the exact Steps array
        $ranIds = [System.Collections.Generic.List[string]]::new()
        $null = Invoke-UnifiedPackagePlanSteps -Plan $plan -StepRunner {
            param($exe, $argsList, $wd, $stepObj)
            $ranIds.Add($stepObj.Id)
            return 0
        }
        ($ranIds -join ',') | Should Be (($plan.Steps | ForEach-Object { $_.Id }) -join ',')

        # -SkipXppCompile omits X++ compile and external-package steps
        $ppOnly = Resolve-UnifiedPackagePlan -RepoRoot $fx.RepoRoot -ReleaseId 'R-2026-02' -OutputDirectory $fx.OutDir -SkipXppCompile
        $ppOnly.SkipXppCompile | Should Be $true
        (@($ppOnly.Steps | Where-Object { $_.Kind -in @('XppCompile', 'PackageAddExternalXpp') }).Count) | Should Be 0
    }

    It 'verifies unified package completeness on a complete fixture and reports actionable diagnostics when artifacts are missing' {
        $fx = New-UnifiedFixture -Root $script:tmpUni
        $plan = Resolve-UnifiedPackagePlan -RepoRoot $fx.RepoRoot -ReleaseId 'R-2026-03' -OutputDirectory $fx.OutDir -PackageType 'Managed'

        $pkgAssets = Join-Path $fx.OutDir 'PkgAssets'
        New-Item -ItemType Directory -Path $pkgAssets, $plan.ErpOutputDirectory -Force | Out-Null

        # Create complete Package Deployer fixture
        Set-Content -LiteralPath (Join-Path $fx.OutDir 'UnifiedPkg.csproj') -Value @'
<Project Sdk="Microsoft.NET.Sdk">
  <ItemGroup>
    <ProjectReference Include="..\repo\src\power-platform\solutions\SolProCode\SolProCode.cdsproj" />
    <Content Include="PkgAssets\SolUnpacked_Managed.zip" />
    <Content Include="PkgAssets\CorePkg.zip" />
    <Content Include="PkgAssets\AppPkg.zip" />
  </ItemGroup>
</Project>
'@ -Encoding utf8
        Set-Content -LiteralPath (Join-Path $pkgAssets 'ImportConfig.xml') -Value @'
<configdatastorage>
  <solutions>
    <configsolutionfile solutionpackagefilename="SolUnpacked_Managed.zip" />
  </solutions>
  <externalpackages>
    <package filename="CorePkg.zip" type="xpp" />
    <package filename="AppPkg.zip" type="xpp" />
  </externalpackages>
</configdatastorage>
'@ -Encoding utf8
        [System.IO.File]::WriteAllText((Join-Path $fx.OutDir 'SolUnpacked_Managed.zip'), 'PK-sol')
        [System.IO.File]::WriteAllText((Join-Path $plan.ErpOutputDirectory 'CorePkg.zip'), 'PK-core')
        [System.IO.File]::WriteAllText((Join-Path $plan.ErpOutputDirectory 'AppPkg.zip'), 'PK-app')

        $ok = Test-UnifiedPackageCompleteness -Plan $plan
        $ok.IsComplete | Should Be $true
        ($ok.VerifiedSolutions -join ',') | Should Be 'SolProCode,SolUnpacked'
        ($ok.VerifiedXppPackages -join ',') | Should Be 'CorePkg,AppPkg'

        # Remove unpacked solution ZIP -> actionable failure mentioning missing solution archive
        Remove-Item -LiteralPath (Join-Path $fx.OutDir 'SolUnpacked_Managed.zip') -Force
        { Test-UnifiedPackageCompleteness -Plan $plan } | Should Throw 'Missing Dataverse solution archive for ''SolUnpacked'''

        # Restore solution ZIP, remove ERP package ZIP -> actionable failure mentioning missing X++ package archive
        [System.IO.File]::WriteAllText((Join-Path $fx.OutDir 'SolUnpacked_Managed.zip'), 'PK-sol')
        Remove-Item -LiteralPath (Join-Path $plan.ErpOutputDirectory 'CorePkg.zip') -Force
        { Test-UnifiedPackageCompleteness -Plan $plan } | Should Throw "Missing compiled X++ external package archive for 'CorePkg'"

        # Restore ERP ZIP, drop .cdsproj ProjectReference -> actionable failure mentioning missing ProjectReference
        [System.IO.File]::WriteAllText((Join-Path $plan.ErpOutputDirectory 'CorePkg.zip'), 'PK-core')
        Set-Content -LiteralPath (Join-Path $fx.OutDir 'UnifiedPkg.csproj') -Value '<Project Sdk="Microsoft.NET.Sdk" />' -Encoding utf8
        { Test-UnifiedPackageCompleteness -Plan $plan } | Should Throw "Missing .cdsproj ProjectReference for solution 'SolProCode'"
    }
}

Describe 'Release Tagging & 4-Part Version Sync (Set-ReleaseVersion.ps1)' {
    BeforeEach {
        $script:tmpRel = Join-Path $env:TEMP ('pester-rel-ver-' + [guid]::NewGuid().ToString('N'))
        $solDir = Join-Path $script:tmpRel 'src\power-platform\solutions\SampleCore\src\Other'
        $xppDir = Join-Path $script:tmpRel 'src\xpp\Metadata\SampleModel\Descriptor'
        New-Item -ItemType Directory -Path $solDir -Force | Out-Null
        New-Item -ItemType Directory -Path $xppDir -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $solDir 'Solution.xml') -Value '<ImportExportXml><SolutionManifest><UniqueName>SampleCore</UniqueName><Version>1.0.0.0</Version></SolutionManifest></ImportExportXml>' -Encoding utf8
        Set-Content -LiteralPath (Join-Path $xppDir 'SampleModel.xml') -Value '<AxModelInfo><Name>SampleModel</Name><VersionMajor>1</VersionMajor><VersionMinor>0</VersionMinor><VersionBuild>0</VersionBuild><VersionRevision>0</VersionRevision></AxModelInfo>' -Encoding utf8
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:tmpRel) { Remove-Item -LiteralPath $script:tmpRel -Recurse -Force }
    }

    It 'derives 4-part versions and rel/<ReleaseId> tag names from CalVer, SemVer, and explicit -Version' {
        $cal = Resolve-ReleaseFourPartVersion -ReleaseId 'R-2026-01'
        $cal.TagName | Should Be 'rel/R-2026-01'
        $cal.Version | Should Be '2026.1.0.0'

        $calPatch = Resolve-ReleaseFourPartVersion -ReleaseId 'R-2026.02-3'
        $calPatch.Version | Should Be '2026.2.3.0'

        $sem = Resolve-ReleaseFourPartVersion -ReleaseId 'v1.4.2'
        $sem.TagName | Should Be 'rel/v1.4.2'
        $sem.Version | Should Be '1.4.2.0'

        $exp = Resolve-ReleaseFourPartVersion -ReleaseId 'hotfix-tax' -Version '2026.1.1.5'
        $exp.TagName | Should Be 'rel/hotfix-tax'
        $exp.Version | Should Be '2026.1.1.5'

        { Resolve-ReleaseFourPartVersion -ReleaseId 'custom-name' } | Should Throw 'Cannot derive a 4-part numeric version'
        { Resolve-ReleaseFourPartVersion -ReleaseId 'R-2026-01' -Version '1.2' } | Should Throw '4-part numeric version'
    }

    It 'honors -DryRun and synchronizes Solution.xml + AxModelInfo descriptors atomically when applied' {
        $dry = Set-ReleaseVersionFiles -RepoRoot $script:tmpRel -ReleaseId 'R-2026-01' -DryRun
        $dry.Version | Should Be '2026.1.0.0'
        $dry.UpdatedFiles.Count | Should Be 2
        (Get-Content -LiteralPath (Join-Path $script:tmpRel 'src\power-platform\solutions\SampleCore\src\Other\Solution.xml') -Raw) | Should Match '<Version>1\.0\.0\.0</Version>'

        $live = Set-ReleaseVersionFiles -RepoRoot $script:tmpRel -ReleaseId 'R-2026-01'
        $live.TagName | Should Be 'rel/R-2026-01'
        (Get-Content -LiteralPath (Join-Path $script:tmpRel 'src\power-platform\solutions\SampleCore\src\Other\Solution.xml') -Raw) | Should Match '<Version>2026\.1\.0\.0</Version>'
        $xppRaw = Get-Content -LiteralPath (Join-Path $script:tmpRel 'src\xpp\Metadata\SampleModel\Descriptor\SampleModel.xml') -Raw
        $xppRaw | Should Match '<VersionMajor>2026</VersionMajor>'
        $xppRaw | Should Match '<VersionMinor>1</VersionMinor>'
        $xppRaw | Should Match '<VersionBuild>0</VersionBuild>'
        $xppRaw | Should Match '<VersionRevision>0</VersionRevision>'
    }
}
