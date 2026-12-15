$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$xppScript = Join-Path $repoRoot 'scripts\Invoke-XppBuildValidate.ps1'
$ppScript = Join-Path $repoRoot 'scripts\Invoke-PowerPlatformValidateDeploy.ps1'
$unifiedScript = Join-Path $repoRoot 'scripts\Invoke-UnifiedPackageBuild.ps1'

. $xppScript
. $ppScript
. $unifiedScript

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
    It 'resolves a combined DryRun plan including discovered X++ models and Power Platform solutions' {
        $plan = Resolve-UnifiedPackagePlan -RepoRoot $repoRoot -ReleaseId 'R-2026-01' -PackageType 'Managed'
        $plan.ReleaseId | Should Be 'R-2026-01'
        $plan.PackageType | Should Be 'Managed'
        $plan.Solutions.Count | Should BeGreaterThan 0
        ($plan.PlannedCommands -join "`n") | Should Match 'pac package init'
        ($plan.PlannedCommands -join "`n") | Should Match 'pac package add-solution'
    }
}
