$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$gatesScript = Join-Path $repoRoot 'scripts\Test-FactoryGovernanceGates.ps1'
$workflowPath = Join-Path $repoRoot '.github\workflows\verify-governance.yml'

. $gatesScript

Describe 'Factory governance gate: Test-ForbiddenArtifactPaths' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'passes when scoped files contain only allowed evergreen paths' {
        $res = Test-ForbiddenArtifactPaths -RepoRoot $case -Files @(
            'src/xpp/Metadata/MyFactory/Descriptor/MyFactory.xml',
            'src/xpp/Metadata/MyFactory/MyFactory/AxClass/CustTable_MYF_Extension.xml',
            'src/power-platform/solutions/MyFactoryCore/src/Other/Solution.xml',
            'docs/adr/0007-issue-hosted-tdds-and-evergreen-main.md',
            'GLOSSARY.md'
        )

        $res.Passed | Should Be $true
        $res.Status | Should Be 'Pass'
        $res.Errors.Count | Should Be 0
    }

    It 'fails on .rnrproj, .sln, src/*.zip, .env.local, XppMetadata/, playwright .auth/, and docs/tdd or docs/specs' {
        $badFiles = @(
            'src/xpp/MyFactory.rnrproj',
            'MyFactory.sln',
            'src/power-platform/solutions/MyFactoryCore.zip',
            '.env.local',
            'src/xpp/Metadata/MyFactory/XppMetadata/MyFactory/AxClass/CustTable_MYF_Extension.xml',
            'tests/playwright/.auth/user.json',
            'docs/tdd/US-0042.md',
            'docs/specs/US-0042.md'
        )

        $res = Test-ForbiddenArtifactPaths -RepoRoot $case -Files $badFiles

        $res.Passed | Should Be $false
        $res.Status | Should Be 'Fail'
        $res.Errors.Count | Should Be $badFiles.Count
        ($res.Errors.Rule -contains 'LegacyProjectFile') | Should Be $true
        ($res.Errors.Rule -contains 'PackedZipUnderSrc') | Should Be $true
        ($res.Errors.Rule -contains 'LocalEnvSecretFile') | Should Be $true
        ($res.Errors.Rule -contains 'GeneratedXppMeta') | Should Be $true
        ($res.Errors.Rule -contains 'PlaywrightAuthState') | Should Be $true
        ($res.Errors.Rule -contains 'CommittedSpecOrTdd') | Should Be $true
    }
}

Describe 'Factory governance gate: Test-XppExtensionNamingAndRules' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'passes for valid _Extension CoC classes, non-CoC test classes, and DoNotAllow descriptors (including brownfield path override)' {
        [System.IO.File]::WriteAllText((Join-Path $case 'factory.config.yaml'), @'
version: 1
xpp:
  custom_metadata_path: CustomMeta
'@)
        $descDir = Join-Path $case 'CustomMeta\ContosoExt\Descriptor'
        $classDir = Join-Path $case 'CustomMeta\ContosoExt\ContosoExt\AxClass'
        New-Item -ItemType Directory -Path $descDir, $classDir -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $descDir 'ContosoExt.xml'), @'
<AxModelInfo>
  <Customization>DoNotAllow</Customization>
  <Name>ContosoExt</Name>
  <Publisher>Contoso</Publisher>
</AxModelInfo>
'@)
        [System.IO.File]::WriteAllText((Join-Path $classDir 'CustTable_CNT_Extension.xml'), @'
<AxClass>
  <Name>CustTable_CNT_Extension</Name>
  <SourceCode>
    <Declaration><![CDATA[
/// <summary>
/// The <c>CustTable_CNT_Extension</c> class extends <c>CustTable</c>.
/// </summary>
[ExtensionOf(tableStr(CustTable))]
public final class CustTable_CNT_Extension
{
}
]]></Declaration>
  </SourceCode>
</AxClass>
'@)
        [System.IO.File]::WriteAllText((Join-Path $classDir 'CNTHelperClass.xml'), @'
<AxClass>
  <Name>CNTHelperClass</Name>
  <SourceCode>
    <Declaration><![CDATA[
public class CNTHelperClass
{
}
]]></Declaration>
  </SourceCode>
</AxClass>
'@)

        $res = Test-XppExtensionNamingAndRules -RepoRoot $case
        $res.Passed | Should Be $true
        $res.Errors.Count | Should Be 0
        $res.Checked | Should Be 3
    }

    It 'fails when a [ExtensionOf(...)] CoC class filename or class name does not end in _Extension' {
        $classDir = Join-Path $case 'src\xpp\Metadata\MyFactory\MyFactory\AxClass'
        New-Item -ItemType Directory -Path $classDir -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $classDir 'CustTable_MYF_CoC.xml'), @'
<AxClass>
  <Name>CustTable_MYF_CoC</Name>
  <SourceCode>
    <Declaration><![CDATA[
[ExtensionOf(tableStr(CustTable))]
public final class CustTable_MYF_CoC
{
}
]]></Declaration>
  </SourceCode>
</AxClass>
'@)

        $res = Test-XppExtensionNamingAndRules -RepoRoot $case
        $res.Passed | Should Be $false
        ($res.Errors.Rule -contains 'CoCFilenameSuffix') | Should Be $true
        ($res.Errors.Rule -contains 'CoCXmlNameSuffix') | Should Be $true
        ($res.Errors.Rule -contains 'CoCClassNameSuffix') | Should Be $true
    }

    It 'fails on <Customization>Allow</Customization> and modified standard Microsoft model descriptors' {
        $customDesc = Join-Path $case 'src\xpp\Metadata\MyFactory\Descriptor'
        $stdDesc = Join-Path $case 'src\xpp\Metadata\ApplicationSuite\Descriptor'
        New-Item -ItemType Directory -Path $customDesc, $stdDesc -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $customDesc 'MyFactory.xml'), @'
<AxModelInfo>
  <Customization>Allow</Customization>
  <Name>MyFactory</Name>
  <Publisher>MyFactory</Publisher>
</AxModelInfo>
'@)
        [System.IO.File]::WriteAllText((Join-Path $stdDesc 'ApplicationSuite.xml'), @'
<AxModelInfo>
  <Customization>DoNotAllow</Customization>
  <Name>ApplicationSuite</Name>
  <Publisher>Microsoft Corporation</Publisher>
</AxModelInfo>
'@)

        $res = Test-XppExtensionNamingAndRules -RepoRoot $case
        $res.Passed | Should Be $false
        ($res.Errors.Rule -contains 'OverlayeringForbidden') | Should Be $true
        ($res.Errors.Rule -contains 'StandardModelDescriptorForbidden') | Should Be $true
    }
}

Describe 'Factory governance gate: Test-SecretAndUrlHygiene' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'passes with zero GUID, standard XML schema URIs, Dataverse component GUIDs, and clean MCP config' {
        $xppDir = Join-Path $case 'src\xpp\Metadata\MyFactory\MyFactory\AxClass'
        $roleDir = Join-Path $case 'src\power-platform\solutions\MyFactoryCore\src\Roles'
        $vsDir = Join-Path $case '.vscode'
        New-Item -ItemType Directory -Path $xppDir, $roleDir, $vsDir -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $xppDir 'CleanClass.xml'), @'
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>CleanClass</Name>
  <SourceCode>
    <Declaration><![CDATA[
// Placeholder GUID: 00000000-0000-0000-0000-000000000000
public class CleanClass {}
]]></Declaration>
  </SourceCode>
</AxClass>
'@)
        [System.IO.File]::WriteAllText((Join-Path $roleDir 'CleanRole.xml'), @'
<Role id="{c77d5c07-57f5-f111-a5ed-70a8a505d7b8}" name="CleanRole" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <RolePrivileges />
</Role>
'@)
        [System.IO.File]::WriteAllText((Join-Path $case '.mcp.json'), @'
{ "mcpServers": { "microsoft-learn": { "type": "http", "url": "https://learn.microsoft.com/api/mcp" } } }
'@)
        [System.IO.File]::WriteAllText((Join-Path $vsDir 'mcp.json'), @'
{ "servers": { "github": { "type": "http", "url": "https://api.githubcopilot.com/mcp/" } } }
'@)

        $res = Test-SecretAndUrlHygiene -RepoRoot $case
        $res.Passed | Should Be $true
        $res.Errors.Count | Should Be 0
    }

    It 'fails on hardcoded dynamics.com / sharepoint.com URLs, leaked client secrets/tokens, and non-zero tenant/environment GUIDs' {
        $evDir = Join-Path $case 'src\power-platform\solutions\MyFactoryCore\src\environmentvariabledefinitions\myf_Url'
        $xppDir = Join-Path $case 'src\xpp\Metadata\MyFactory\MyFactory\AxClass'
        New-Item -ItemType Directory -Path $evDir, $xppDir -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $evDir 'environmentvariabledefinition.xml'), @'
<environmentvariabledefinition schemaname="myf_Url">
  <defaultvalue>https://contoso-prod.crm4.dynamics.com</defaultvalue>
</environmentvariabledefinition>
'@)
        [System.IO.File]::WriteAllText((Join-Path $xppDir 'LeakyClass.xml'), @'
<AxClass>
  <SourceCode>
    <Declaration><![CDATA[
// https://contoso.sharepoint.com/sites/finance
// client_secret = "SuperSecretValue987654321"
// tenantId = "11111111-2222-3333-4444-555555555555"
]]></Declaration>
  </SourceCode>
</AxClass>
'@)
        [System.IO.File]::WriteAllText((Join-Path $case '.mcp.json'), @'
{
  "mcpServers": {
    "dataverse": {
      "url": "https://org12345.crm.dynamics.com/api/mcp",
      "tenantId": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    }
  }
}
'@)

        $res = Test-SecretAndUrlHygiene -RepoRoot $case
        $res.Passed | Should Be $false
        ($res.Errors.Rule -contains 'HardcodedEnvironmentUrl') | Should Be $true
        ($res.Errors.Rule -contains 'ClientSecret') | Should Be $true
        ($res.Errors.Rule -contains 'NonZeroGuidLeak') | Should Be $true
    }
}

Describe 'Factory governance gate: Test-PowerPlatformRoleLeastPrivilege' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'passes when custom table write/delete privileges use Local (Business Unit) or Basic scope' {
        $roleDir = Join-Path $case 'src\power-platform\solutions\MyFactoryCore\src\Roles'
        New-Item -ItemType Directory -Path $roleDir -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $roleDir 'LeastPrivilegeRole.xml'), @'
<Role id="{00000000-0000-0000-0000-000000000000}" name="MYF Field Auditor">
  <RolePrivileges>
    <RolePrivilege name="prvReadmyf_SustainabilityAudit" level="Global" />
    <RolePrivilege name="prvWritemyf_SustainabilityAudit" level="Local" />
    <RolePrivilege name="prvDeletemyf_SustainabilityAudit" level="Basic" />
  </RolePrivileges>
</Role>
'@)

        $res = Test-PowerPlatformRoleLeastPrivilege -RepoRoot $case -FailOnRoleWarnings
        $res.Passed | Should Be $true
        $res.Findings.Count | Should Be 0
    }

    It 'detects Global Delete as an error and Global Write as a warning (error with -FailOnRoleWarnings)' {
        $roleDir = Join-Path $case 'src\power-platform\solutions\MyFactoryCore\src\Roles'
        New-Item -ItemType Directory -Path $roleDir -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $roleDir 'WriteRole.xml'), @'
<Role id="{00000000-0000-0000-0000-000000000000}" name="MYF Broad Writer">
  <RolePrivileges>
    <RolePrivilege name="prvWritemyf_SustainabilityAudit" level="Global" />
  </RolePrivileges>
</Role>
'@)

        $warnRes = Test-PowerPlatformRoleLeastPrivilege -RepoRoot $case
        $warnRes.Passed | Should Be $true
        $warnRes.Warnings.Count | Should Be 1
        $warnRes.Warnings[0].Rule | Should Be 'GlobalWriteOnCustomTable'

        $strictRes = Test-PowerPlatformRoleLeastPrivilege -RepoRoot $case -FailOnRoleWarnings
        $strictRes.Passed | Should Be $false
        $strictRes.Errors.Count | Should Be 1
        $strictRes.Errors[0].Rule | Should Be 'GlobalWriteOnCustomTable'

        [System.IO.File]::WriteAllText((Join-Path $roleDir 'DeleteRole.xml'), @'
<Role id="{00000000-0000-0000-0000-000000000000}" name="MYF Broad Deleter">
  <RolePrivileges>
    <RolePrivilege name="prvDeletemyf_SustainabilityVisit" level="Global" />
  </RolePrivileges>
</Role>
'@)

        $delRes = Test-PowerPlatformRoleLeastPrivilege -RepoRoot $case
        $delRes.Passed | Should Be $false
        ($delRes.Errors.Rule -contains 'GlobalDeleteOnCustomTable') | Should Be $true
    }
}

Describe 'Factory governance gate: Test-ShaBoundApprovalMarker' {
    It 'returns Valid when structured HTML approval comment matches HEAD SHA (full or prefix)' {
        $head = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678'
        $comment = "LGTM!`n<!-- factory-approval: sha=a1b2c3d4e5f60718293a4b5c6d7e8f9012345678 reviewer=alice scope=release -->"

        $res = Test-ShaBoundApprovalMarker -HeadSha $head -Comments @($comment) -Scope 'release' -Required
        $res.ApprovalStatus | Should Be 'Valid'
        $res.Status | Should Be 'Valid'
        $res.Passed | Should Be $true
        $res.Reviewer | Should Be 'alice'
        $res.Scope | Should Be 'release'

        # Short SHA prefix and alternate attribute order
        $shortComment = '<!-- factory-approval: scope=tdd reviewer=bob sha=a1b2c3d -->'
        $shortRes = Test-ShaBoundApprovalMarker -HeadSha $head -Comments @($shortComment) -Scope 'tdd' -Required
        $shortRes.ApprovalStatus | Should Be 'Valid'
        $shortRes.Passed | Should Be $true
    }

    It 'returns Valid when a GitHub PR review commit_id matches HEAD SHA' {
        $head = 'deadbeef1234567890abcdef1234567890abcdef'
        $res = Test-ShaBoundApprovalMarker -HeadSha $head -ReviewCommitIds @('1111111', $head) -Required
        $res.ApprovalStatus | Should Be 'Valid'
        $res.Passed | Should Be $true
    }

    It 'returns Stale and fails when new commits landed after the approved SHA' {
        $oldSha = '1111111111111111111111111111111111111111'
        $newSha = '2222222222222222222222222222222222222222'
        $comment = "<!-- factory-approval: sha=$oldSha reviewer=alice scope=release -->"

        $res = Test-ShaBoundApprovalMarker -HeadSha $newSha -Comments @($comment)
        $res.ApprovalStatus | Should Be 'Stale'
        $res.Status | Should Be 'Stale'
        $res.Passed | Should Be $false
        $res.ApprovedSha | Should Be $oldSha
        $res.HeadSha | Should Be $newSha
        $res.Errors[0].Rule | Should Be 'ApprovalMarkerStale'
    }

    It 'returns Missing when no matching approval exists (advisory by default, failing when -Required)' {
        $head = 'abcdef1234567890abcdef1234567890abcdef12'

        $advisory = Test-ShaBoundApprovalMarker -HeadSha $head -Comments @('Looks interesting, still reviewing.')
        $advisory.ApprovalStatus | Should Be 'Missing'
        $advisory.Passed | Should Be $true

        $required = Test-ShaBoundApprovalMarker -HeadSha $head -Comments @('<!-- factory-approval: sha=abcdef1 reviewer=alice scope=tdd -->') -Scope 'release' -Required
        $required.ApprovalStatus | Should Be 'Missing'
        $required.Passed | Should Be $false
        $required.Errors[0].Rule | Should Be 'ApprovalMarkerMissing'
    }
}

Describe 'Factory governance orchestrator & verify-governance.yml workflow' {
    It 'runs Invoke-FactoryGovernanceGates cleanly in ChangedFiles mode and returns ExitCode 0 on Pass / 1 on Fail' {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $classDir = Join-Path $case 'src\xpp\Metadata\MyFactory\MyFactory\AxClass'
        New-Item -ItemType Directory -Path $classDir -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $classDir 'SalesTable_MYF_Extension.xml'), @'
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>SalesTable_MYF_Extension</Name>
  <SourceCode>
    <Declaration><![CDATA[
[ExtensionOf(tableStr(SalesTable))]
public final class SalesTable_MYF_Extension {}
]]></Declaration>
  </SourceCode>
</AxClass>
'@)

        $head = '9999999999999999999999999999999999999999'
        $passSummary = Invoke-FactoryGovernanceGates `
            -RepoRoot $case `
            -ChangedFiles @('src/xpp/Metadata/MyFactory/MyFactory/AxClass/SalesTable_MYF_Extension.xml') `
            -HeadSha $head `
            -ApprovalComments @("<!-- factory-approval: sha=$head reviewer=lead scope=release -->") `
            -RequireApproval

        $passSummary.Passed | Should Be $true
        $passSummary.ExitCode | Should Be 0
        $passSummary.Mode | Should Be 'ChangedFiles'
        $passSummary.Gates.Count | Should Be 5

        $failSummary = Invoke-FactoryGovernanceGates `
            -RepoRoot $case `
            -ChangedFiles @('docs/tdd/US-0099.md') `
            -HeadSha $head

        $failSummary.Passed | Should Be $false
        $failSummary.ExitCode | Should Be 1
        $failSummary.ErrorCount | Should Be 1
    }

    It 'defines a valid verify-governance.yml workflow with YAML parse verification, stale-approval invalidation, and zero X++ build or Playwright steps' {
        (Test-Path -LiteralPath $workflowPath -PathType Leaf) | Should Be $true
        $raw = Get-Content -LiteralPath $workflowPath -Raw

        $raw | Should Match 'Test-FactoryGovernanceGates\.ps1'
        $raw | Should Match 'tdd-approved'
        $raw | Should Match 'review-approved'
        $raw | Should Match 'synchronize'
        $raw | Should Not Match '\bxppc\b'
        $raw | Should Not Match '\bxppbp\b'
        $raw | Should Not Match 'Invoke-XppBuildValidate'
        $raw | Should Not Match '(?i)\bplaywright\b'
        $raw | Should Not Match '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'

        $py = Get-Command python -ErrorAction SilentlyContinue
        $py | Should Not BeNullOrEmpty

        $yamlOut = & python -c "
import pathlib, yaml
p = pathlib.Path(r'$workflowPath')
txt = p.read_text(encoding='utf-8')
assert '\t' not in txt, 'Tab character found in YAML'
doc = yaml.safe_load(txt)
assert isinstance(doc, dict)
on_cfg = doc.get('on') or doc.get(True)
assert 'pull_request' in on_cfg
pr = on_cfg['pull_request']
for t in ('opened', 'synchronize', 'reopened', 'labeled'):
    assert t in pr['types'], f'Missing trigger type {t}'
assert 'main' in pr['branches']
assert any(str(b).startswith('release/') for b in pr['branches'])
assert 'governance-gates' in doc['jobs']
assert 'invalidate-stale-approvals' in doc['jobs']
print('YAML_OK')
" 2>&1

        $LASTEXITCODE | Should Be 0
        ($yamlOut -join "`n") | Should Match 'YAML_OK'
    }
}
