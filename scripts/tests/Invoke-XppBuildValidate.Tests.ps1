$scriptPath = Join-Path $PSScriptRoot '..\Invoke-XppBuildValidate.ps1'
. $scriptPath

function New-FakeMetadataLayout {
    param(
        [Parameter(Mandatory)][string]$Root,
        [switch]$IncludeTestModel,
        [switch]$IncludeLabelFile,
        [switch]$OmitTools
    )

    $ref = Join-Path $Root 'RefMetadata'
    $custom = Join-Path $Root 'CustomMetadata'
    $bin = Join-Path $ref 'bin'
    New-Item -ItemType Directory -Path $bin -Force | Out-Null
    if (-not $OmitTools) {
        [System.IO.File]::WriteAllText((Join-Path $bin 'xppc.exe'), '')
        [System.IO.File]::WriteAllText((Join-Path $bin 'xppbp.exe'), '')
        [System.IO.File]::WriteAllText((Join-Path $bin 'LabelC.exe'), '')
    }

    New-Item -ItemType Directory -Path (Join-Path $custom 'SamplePkg\Descriptor') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $custom 'SamplePkg\SampleModel\AxLabelFile') -Force | Out-Null
    if ($IncludeLabelFile) {
        [System.IO.File]::WriteAllText((Join-Path $custom 'SamplePkg\SampleModel\AxLabelFile\Sample_en-US.xml'), '<AxLabelFile />')
    }

    if ($IncludeTestModel) {
        New-Item -ItemType Directory -Path (Join-Path $custom 'SamplePkgTest\Descriptor') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $custom 'SamplePkgTest\SampleModelTest\AxLabelFile') -Force | Out-Null
    }

    return [pscustomobject]@{
        Ref    = $ref
        Custom = $custom
        Bin    = $bin
    }
}

Describe 'Invoke-XppBuildValidate argument, env, and error handling' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'parses .env.local ignoring comments, blank lines, and matching quotes' {
        $envFile = Join-Path $case '.env.local'
        [System.IO.File]::WriteAllText($envFile, @"
# Comment line

D365_REF_METADATA="C:\Fake\Ref"
D365_CUSTOM_METADATA='C:\Fake\Custom'
  D365_PACKAGE = SamplePkg
# D365_MODEL=IgnoredComment
D365_MODEL=SampleModel
"@)

        $parsed = Read-DotEnvFile -Path $envFile

        $parsed['D365_REF_METADATA'] | Should Be 'C:\Fake\Ref'
        $parsed['D365_CUSTOM_METADATA'] | Should Be 'C:\Fake\Custom'
        $parsed['D365_PACKAGE'] | Should Be 'SamplePkg'
        $parsed['D365_MODEL'] | Should Be 'SampleModel'
    }

    It 'loads missing env vars from .env.local without overwriting already-set env vars' {
        $layout = New-FakeMetadataLayout -Root $case -IncludeTestModel
        $altRef = Join-Path $case 'AltRef'
        New-Item -ItemType Directory -Path (Join-Path $altRef 'bin') -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $altRef 'bin\xppc.exe'), '')
        [System.IO.File]::WriteAllText((Join-Path $altRef 'bin\xppbp.exe'), '')

        $envFile = Join-Path $case '.env.local'
        [System.IO.File]::WriteAllText($envFile, @"
D365_REF_METADATA=$($layout.Ref)
D365_CUSTOM_METADATA=$($layout.Custom)
D365_PACKAGE=SamplePkg
D365_MODEL=SampleModel
"@)

        $procEnv = @{ 'D365_REF_METADATA' = $altRef }
        $cfg = Resolve-XppBuildConfig -EnvFilePath $envFile -ProcessEnv $procEnv

        $cfg.RefMetadata | Should Be $altRef
        $cfg.CustomMetadata | Should Be $layout.Custom
        $cfg.Package | Should Be 'SamplePkg'
        $cfg.Model | Should Be 'SampleModel'
        $cfg.TestPackage | Should Be 'SamplePkgTest'
        $cfg.TestModel | Should Be 'SampleModelTest'
    }

    It 'respects explicit -Package, -Model, and -SkipTestModel overrides' {
        $layout = New-FakeMetadataLayout -Root $case -IncludeTestModel
        New-Item -ItemType Directory -Path (Join-Path $layout.Custom 'OverridePkg\Descriptor') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $layout.Custom 'OverridePkg\OverrideModel') -Force | Out-Null

        $envFile = Join-Path $case '.env.local'
        [System.IO.File]::WriteAllText($envFile, @"
D365_REF_METADATA=$($layout.Ref)
D365_CUSTOM_METADATA=$($layout.Custom)
D365_PACKAGE=SamplePkg
D365_MODEL=SampleModel
"@)

        $cfg = Resolve-XppBuildConfig `
            -EnvFilePath $envFile `
            -PackageName 'OverridePkg' `
            -ModelName 'OverrideModel' `
            -SkipTest `
            -ProcessEnv @{}

        $cfg.Package | Should Be 'OverridePkg'
        $cfg.Model | Should Be 'OverrideModel'
        $cfg.TestPackage | Should Be $null
        $cfg.TestModel | Should Be $null
    }

    It 'throws when required configuration values are missing' {
        $emptyEnv = Join-Path $case 'empty.env'
        [System.IO.File]::WriteAllText($emptyEnv, "# no settings`n")

        { Resolve-XppBuildConfig -EnvFilePath $emptyEnv -ProcessEnv @{} } | Should Throw 'Missing required configuration'
    }

    It 'rejects D365_CUSTOM_METADATA equal to or inside D365_REF_METADATA' {
        $layout = New-FakeMetadataLayout -Root $case
        $insideRef = Join-Path $layout.Ref 'NestedCustom'
        New-Item -ItemType Directory -Path $insideRef -Force | Out-Null

        $sameEnv = Join-Path $case 'same.env'
        [System.IO.File]::WriteAllText($sameEnv, @"
D365_REF_METADATA=$($layout.Ref)
D365_CUSTOM_METADATA=$($layout.Ref)\
D365_PACKAGE=SamplePkg
D365_MODEL=SampleModel
"@)
        { Resolve-XppBuildConfig -EnvFilePath $sameEnv -ProcessEnv @{} } | Should Throw 'must not be equal to or inside'

        $nestedEnv = Join-Path $case 'nested.env'
        [System.IO.File]::WriteAllText($nestedEnv, @"
D365_REF_METADATA=$($layout.Ref)
D365_CUSTOM_METADATA=$insideRef
D365_PACKAGE=SamplePkg
D365_MODEL=SampleModel
"@)
        { Resolve-XppBuildConfig -EnvFilePath $nestedEnv -ProcessEnv @{} } | Should Throw 'must not be equal to or inside'

        Test-PathEqualOrInside -CandidatePath ($layout.Ref + 'Sibling') -ParentPath $layout.Ref | Should Be $false
    }

    It 'rejects missing compiler binaries in reference metadata bin folder' {
        $layout = New-FakeMetadataLayout -Root $case -OmitTools
        $envFile = Join-Path $case '.env.local'
        [System.IO.File]::WriteAllText($envFile, @"
D365_REF_METADATA=$($layout.Ref)
D365_CUSTOM_METADATA=$($layout.Custom)
D365_PACKAGE=SamplePkg
D365_MODEL=SampleModel
"@)

        { Resolve-XppBuildConfig -EnvFilePath $envFile -ProcessEnv @{} } | Should Throw 'xppc.exe not found'
    }

    It 'rejects an explicitly specified TestPackage whose Descriptor does not exist' {
        $layout = New-FakeMetadataLayout -Root $case
        $envFile = Join-Path $case '.env.local'
        [System.IO.File]::WriteAllText($envFile, @"
D365_REF_METADATA=$($layout.Ref)
D365_CUSTOM_METADATA=$($layout.Custom)
D365_PACKAGE=SamplePkg
D365_MODEL=SampleModel
"@)

        { Resolve-XppBuildConfig -EnvFilePath $envFile -TestPackageName 'MissingTestPkg' -ProcessEnv @{} } | Should Throw 'Test package descriptor folder not found'
    }

    It 'detects AxLabelFile descriptors only when xml files exist' {
        $layoutNoLabels = New-FakeMetadataLayout -Root (Join-Path $case 'no-lbl')
        Test-HasLabelFiles -CustomMetadata $layoutNoLabels.Custom -PackageName 'SamplePkg' -ModelName 'SampleModel' | Should Be $false

        $layoutWithLabels = New-FakeMetadataLayout -Root (Join-Path $case 'with-lbl') -IncludeLabelFile
        Test-HasLabelFiles -CustomMetadata $layoutWithLabels.Custom -PackageName 'SamplePkg' -ModelName 'SampleModel' | Should Be $true
    }

    It 'ignores only the documented AttributeBasedPricing external reference warning in xppc logs' {
        $baselineOnlyLog = @(
            "ExternalReference Warning: Assembly 'Microsoft.Dynamics.Commerce.Runtime.Entities.AttributeBasedPricing' could not be resolved.",
            'Errors: 0',
            'Warnings: 1'
        )
        $parsedBaseline = ConvertFrom-XppcLog -Lines $baselineOnlyLog
        $parsedBaseline.Errors | Should Be 0
        $parsedBaseline.Warnings | Should Be 0
        $parsedBaseline.IgnoredBaselineWarnings | Should Be 1
        $parsedBaseline.Diagnostics.Count | Should Be 0
        (Get-XppcStepStatus -ExitCode 0 -Errors $parsedBaseline.Errors -Warnings $parsedBaseline.Warnings -HasSummary $parsedBaseline.HasSummary) | Should Be 'Pass'

        $mixedLog = @(
            "ExternalReference Warning: Assembly 'Microsoft.Dynamics.Commerce.Runtime.Entities.AttributeBasedPricing' could not be resolved.",
            'Compiler Warning: Unused local variable tmpValue.',
            'Errors: 0',
            'Warnings: 2'
        )
        $parsedMixed = ConvertFrom-XppcLog -Lines $mixedLog
        $parsedMixed.Errors | Should Be 0
        $parsedMixed.Warnings | Should Be 1
        $parsedMixed.Diagnostics.Count | Should Be 1
        (Get-XppcStepStatus -ExitCode 0 -Errors $parsedMixed.Errors -Warnings $parsedMixed.Warnings -HasSummary $parsedMixed.HasSummary) | Should Be 'Warn'

        $errorLog = @(
            'Compile Error: Syntax error in CustTable_MYF_Extension.',
            'Errors: 1',
            'Warnings: 0'
        )
        $parsedErr = ConvertFrom-XppcLog -Lines $errorLog
        $parsedErr.Errors | Should Be 1
        (Get-XppcStepStatus -ExitCode 1 -Errors $parsedErr.Errors -Warnings $parsedErr.Warnings -HasSummary $parsedErr.HasSummary) | Should Be 'Fail'
    }

    It 'evaluates xppbp warnings according to FailOnBpWarnings and always fails on errors' {
        $warnOut = @(
            'Enabled rules: *',
            'BestPractices Warning: BPXmlDoc - Missing XML doc comment.',
            'Warnings: 1',
            'Errors: 0'
        )
        $parsedWarn = ConvertFrom-XppBpOutput -Lines $warnOut
        $parsedWarn.Warnings | Should Be 1
        $parsedWarn.Errors | Should Be 0
        $parsedWarn.Diagnostics.Count | Should Be 1
        (Get-XppBpStepStatus -ExitCode 0 -Errors $parsedWarn.Errors -Warnings $parsedWarn.Warnings -HasSummary $parsedWarn.HasSummary -FailOnWarnings $true) | Should Be 'Fail'
        (Get-XppBpStepStatus -ExitCode 0 -Errors $parsedWarn.Errors -Warnings $parsedWarn.Warnings -HasSummary $parsedWarn.HasSummary -FailOnWarnings $false) | Should Be 'Warn'

        $errOut = @(
            'BestPractices Error: Fatal rule failure.',
            'Warnings: 0',
            'Errors: 1'
        )
        $parsedErr = ConvertFrom-XppBpOutput -Lines $errOut
        (Get-XppBpStepStatus -ExitCode 0 -Errors $parsedErr.Errors -Warnings $parsedErr.Warnings -HasSummary $parsedErr.HasSummary -FailOnWarnings $false) | Should Be 'Fail'
    }

    It 'aggregates multiple models under the same X++ package and unions ModuleReferences without false self-cycles' {
        $meta = Join-Path $case 'MultiModelMeta'
        foreach ($item in @(
            @{ Pkg = 'FoundationPkg'; Model = 'FoundationModel'; Refs = @('ApplicationSuite') },
            @{ Pkg = 'SharedPkg'; Model = 'SharedModelA'; Refs = @('ApplicationSuite', 'SharedPkg') },
            @{ Pkg = 'SharedPkg'; Model = 'SharedModelB'; Refs = @('ApplicationSuite', 'FoundationPkg', 'SharedPkg') },
            @{ Pkg = 'ConsumerPkg'; Model = 'ConsumerModel'; Refs = @('SharedPkg') }
        )) {
            $descDir = Join-Path (Join-Path $meta $item.Pkg) 'Descriptor'
            New-Item -ItemType Directory -Path $descDir -Force | Out-Null
            $refXml = ($item.Refs | ForEach-Object { "<d2p1:string>$_</d2p1:string>" }) -join ''
            $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxModelInfo xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <ModelModule>$($item.Pkg)</ModelModule>
  <ModuleReferences xmlns:d2p1="http://schemas.microsoft.com/2003/10/Serialization/Arrays">$refXml</ModuleReferences>
  <Name>$($item.Model)</Name>
</AxModelInfo>
"@
            [System.IO.File]::WriteAllText((Join-Path $descDir "$($item.Model).xml"), $xml)
        }

        $order = @(Resolve-XppModelBuildOrder -CustomMetadata $meta)
        ($order | ForEach-Object { $_.Package }) -join '->' | Should Be 'FoundationPkg->SharedPkg->ConsumerPkg'

        $shared = $order | Where-Object { $_.Package -eq 'SharedPkg' }
        $shared.Model | Should Be 'SharedModelA'
        ($shared.Models -is [System.Collections.Generic.List[string]]) | Should Be $true
        ($shared.Models -join ',') | Should Be 'SharedModelA,SharedModelB'
        ($shared.References -join ',') | Should Be 'ApplicationSuite,FoundationPkg'
        ($shared.References -contains 'SharedPkg') | Should Be $false
    }

    It 'fails end-to-end when invoked as a script with unsafe custom metadata inside reference metadata' {
        $layout = New-FakeMetadataLayout -Root $case
        $insideRef = Join-Path $layout.Ref 'UnsafeCustom'
        New-Item -ItemType Directory -Path $insideRef -Force | Out-Null
        $badEnv = Join-Path $case 'unsafe.env'
        [System.IO.File]::WriteAllText($badEnv, @"
D365_REF_METADATA=$($layout.Ref)
D365_CUSTOM_METADATA=$insideRef
D365_PACKAGE=SamplePkg
D365_MODEL=SampleModel
"@)

        $savedRef = $env:D365_REF_METADATA
        $savedCustom = $env:D365_CUSTOM_METADATA
        $savedPkg = $env:D365_PACKAGE
        $savedModel = $env:D365_MODEL
        try {
            $env:D365_REF_METADATA = $null
            $env:D365_CUSTOM_METADATA = $null
            $env:D365_PACKAGE = $null
            $env:D365_MODEL = $null
            { & $scriptPath -EnvFile $badEnv } | Should Throw 'must not be equal to or inside'
        } finally {
            $env:D365_REF_METADATA = $savedRef
            $env:D365_CUSTOM_METADATA = $savedCustom
            $env:D365_PACKAGE = $savedPkg
            $env:D365_MODEL = $savedModel
        }
    }
}
