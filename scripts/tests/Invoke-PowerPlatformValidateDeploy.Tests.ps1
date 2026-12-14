$scriptPath = Join-Path $PSScriptRoot '..\Invoke-PowerPlatformValidateDeploy.ps1'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$realSolutionsRoot = Join-Path $repoRoot 'src\power-platform\solutions'
. $scriptPath

function New-FakeUnpackedSolution {
    param(
        [Parameter(Mandatory)][string]$Root,
        [string]$SolutionName = 'SampleSolution',
        [switch]$OmitSolutionXml
    )

    $solutionsRoot = Join-Path $Root 'solutions'
    $otherDir = Join-Path $solutionsRoot "$SolutionName\src\Other"
    New-Item -ItemType Directory -Path $otherDir -Force | Out-Null

    if (-not $OmitSolutionXml) {
        [System.IO.File]::WriteAllText((Join-Path $otherDir 'Solution.xml'), @'
<?xml version="1.0" encoding="utf-8"?>
<ImportExportXml version="9.1.0.643" SolutionPackageVersion="9.1" languagecode="1033" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <SolutionManifest>
    <UniqueName>SampleSolution</UniqueName>
    <Version>1.0.0.0</Version>
    <Managed>0</Managed>
    <Publisher>
      <UniqueName>MyFactory</UniqueName>
      <CustomizationPrefix>myf</CustomizationPrefix>
      <CustomizationOptionValuePrefix>89600</CustomizationOptionValuePrefix>
    </Publisher>
    <RootComponents />
    <MissingDependencies />
  </SolutionManifest>
</ImportExportXml>
'@)
    }

    [System.IO.File]::WriteAllText((Join-Path $otherDir 'Customizations.xml'), @'
<?xml version="1.0" encoding="utf-8"?>
<ImportExportXml xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <Entities />
  <Languages><Language>1033</Language></Languages>
</ImportExportXml>
'@)

    [System.IO.File]::WriteAllText((Join-Path $otherDir 'Relationships.xml'), @'
<?xml version="1.0" encoding="utf-8"?>
<EntityRelationships xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" />
'@)

    return [pscustomobject]@{
        SolutionsRoot = $solutionsRoot
        SolutionSrc   = (Join-Path $solutionsRoot "$SolutionName\src")
    }
}

Describe 'Invoke-PowerPlatformValidateDeploy validation, hygiene, and packing' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'passes hygiene scan on canonical solution XML including standard schema URIs and zero GUIDs' {
        $fake = New-FakeUnpackedSolution -Root $case
        $metaFile = Join-Path $fake.SolutionSrc 'Other\Neutral.json'
        [System.IO.File]::WriteAllText($metaFile, '{"schema":"http://www.w3.org/2001/XMLSchema-instance","environmentId":"00000000-0000-0000-0000-000000000000"}')

        $findings = @(Test-SolutionSourceHygiene -SolutionSrc $fake.SolutionSrc)

        $findings.Count | Should Be 0
    }

    It 'detects hard-coded Dynamics 365 and SharePoint URLs in unpacked solution files' {
        $fake = New-FakeUnpackedSolution -Root $case
        $wfDir = Join-Path $fake.SolutionSrc 'Workflows'
        New-Item -ItemType Directory -Path $wfDir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $wfDir 'Flow.json'), @'
{
  "properties": {
    "fnoEndpoint": "https://synthetic-dev.operations.dynamics.com/data/Customers",
    "listUrl": "https://synthetic.sharepoint.com/sites/factory"
  }
}
'@)

        $findings = @(Test-SolutionSourceHygiene -SolutionSrc $fake.SolutionSrc)

        $findings.Count | Should Be 2
        ($findings | Where-Object { $_.Rule -eq 'HardcodedEnvironmentUrl' }).Count | Should Be 2
    }

    It 'detects secret values and non-zero environment or connection GUID leaks' {
        $fake = New-FakeUnpackedSolution -Root $case
        $wfDir = Join-Path $fake.SolutionSrc 'Workflows'
        New-Item -ItemType Directory -Path $wfDir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $wfDir 'LeakyFlow.json'), @'
{
  "client_secret": "synthetic-leaked-secret-value-12345",
  "tenantId": "11111111-2222-3333-4444-555555555555",
  "connectionPath": "/environments/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/connections/99999999-8888-7777-6666-555555555555"
}
'@)

        $findings = @(Test-SolutionSourceHygiene -SolutionSrc $fake.SolutionSrc)

        ($findings | Where-Object { $_.Rule -eq 'SecretOrCredentialLeak' }).Count | Should Be 1
        ($findings | Where-Object { $_.Rule -eq 'EnvironmentOrConnectionGuidLeak' }).Count | Should Be 3
    }

    It 'rejects missing solution folder or missing Other\Solution.xml' {
        $fakeMissingRoot = Join-Path $case 'does-not-exist'
        {
            Resolve-PowerPlatformConfig `
                -SolutionName 'MyFactoryCore' `
                -SolutionsRoot $fakeMissingRoot `
                -PackageType 'Unmanaged' `
                -PacExecutable 'pac' `
                -ProcessEnv @{}
        } | Should Throw 'Solutions root folder does not exist'

        $fakeNoSrc = New-FakeUnpackedSolution -Root (Join-Path $case 'no-src') -SolutionName 'OtherSol'
        {
            Resolve-PowerPlatformConfig `
                -SolutionName 'MissingSol' `
                -SolutionsRoot $fakeNoSrc.SolutionsRoot `
                -PackageType 'Unmanaged' `
                -PacExecutable 'pac' `
                -ProcessEnv @{}
        } | Should Throw 'Unpacked solution source folder not found'

        $fakeNoManifest = New-FakeUnpackedSolution -Root (Join-Path $case 'no-manifest') -OmitSolutionXml
        {
            Resolve-PowerPlatformConfig `
                -SolutionName 'SampleSolution' `
                -SolutionsRoot $fakeNoManifest.SolutionsRoot `
                -PackageType 'Unmanaged' `
                -PacExecutable 'pac' `
                -ProcessEnv @{}
        } | Should Throw 'Solution manifest not found'
    }

    It 'rejects -Deploy when DATAVERSE_URL is missing or not an HTTPS URL' {
        $fake = New-FakeUnpackedSolution -Root $case
        $emptyEnv = Join-Path $case '.env.empty'
        [System.IO.File]::WriteAllText($emptyEnv, "# no dataverse url`n")

        {
            Resolve-PowerPlatformConfig `
                -SolutionName 'SampleSolution' `
                -SolutionsRoot $fake.SolutionsRoot `
                -PackageType 'Unmanaged' `
                -EnvFilePath $emptyEnv `
                -DeployMode `
                -PacExecutable 'pac' `
                -ProcessEnv @{}
        } | Should Throw 'Deployment requires a Dataverse environment URL'

        {
            Resolve-PowerPlatformConfig `
                -SolutionName 'SampleSolution' `
                -SolutionsRoot $fake.SolutionsRoot `
                -PackageType 'Unmanaged' `
                -EnvFilePath $emptyEnv `
                -ExplicitDataverseUrl 'http://insecure.example.local' `
                -DeployMode `
                -PacExecutable 'pac' `
                -ProcessEnv @{}
        } | Should Throw 'Invalid Dataverse URL'

        $cfg = Resolve-PowerPlatformConfig `
            -SolutionName 'SampleSolution' `
            -SolutionsRoot $fake.SolutionsRoot `
            -PackageType 'Unmanaged' `
            -EnvFilePath $emptyEnv `
            -ExplicitDataverseUrl 'https://synthetic-ude.crm.dynamics.com' `
            -DeployMode `
            -PacExecutable 'pac' `
            -ProcessEnv @{}
        $cfg.DataverseUrl | Should Be 'https://synthetic-ude.crm.dynamics.com'
    }

    It 'smoke-validates and packs MyFactoryCore cleanly with real pac CLI and cleans up temp zip' {
        $tempZip = Join-Path $env:TEMP 'pp-pack-MyFactoryCore.zip'

        & pwsh -NoProfile -File $scriptPath -SolutionName 'MyFactoryCore' -SolutionsRoot $realSolutionsRoot -PackageType 'Unmanaged' | Out-Null
        $LASTEXITCODE | Should Be 0
        (Test-Path -LiteralPath $tempZip) | Should Be $false
        (@(Get-ChildItem -LiteralPath $realSolutionsRoot -Recurse -Filter '*.zip' -File)).Count | Should Be 0
    }
}
