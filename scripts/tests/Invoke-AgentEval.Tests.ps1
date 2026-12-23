$scriptPath = Join-Path $PSScriptRoot '..\Invoke-AgentEval.ps1'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$realTasksPath = Join-Path $repoRoot 'evals\golden-tasks'

. $scriptPath

function Write-SyntheticFile {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Content
    )
    $fullPath = Join-Path $Root ($RelativePath -replace '/', '\')
    $dir = [System.IO.Path]::GetDirectoryName($fullPath)
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($fullPath, $Content, [System.Text.UTF8Encoding]::new($false))
    return $fullPath
}

function New-PassingGt01Submission {
    param([Parameter(Mandatory)][string]$Root)

    $base = 'src/xpp/Metadata/MyFactoryExt/MyFactoryExt'
    Write-SyntheticFile -Root $Root -RelativePath "$base/AxEnum/MYFComplianceTier.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<AxEnum xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>MYFComplianceTier</Name>
  <Label>@MyfLabels:ComplianceTier</Label>
  <EnumValues>
    <AxEnumValue><Name>Unrated</Name><Label>@MyfLabels:TierUnrated</Label></AxEnumValue>
    <AxEnumValue><Name>Gold</Name><Label>@MyfLabels:TierGold</Label><Value>1</Value></AxEnumValue>
  </EnumValues>
</AxEnum>
'@ | Out-Null

    Write-SyntheticFile -Root $Root -RelativePath "$base/AxTableExtension/CustTable.MYFExtension.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<AxTableExtension xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>CustTable.MYFExtension</Name>
  <Fields>
    <AxTableField xmlns="" i:type="AxTableFieldEnum">
      <Name>MYFComplianceTier</Name>
      <EnumType>MYFComplianceTier</EnumType>
      <Label>@MyfLabels:ComplianceTier</Label>
    </AxTableField>
  </Fields>
</AxTableExtension>
'@ | Out-Null

    Write-SyntheticFile -Root $Root -RelativePath "$base/AxClass/CustTable_MYF_Extension.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>CustTable_MYF_Extension</Name>
  <SourceCode>
    <Declaration><![CDATA[
[ExtensionOf(tableStr(CustTable))]
public final class CustTable_MYF_Extension
{
}
]]></Declaration>
    <Methods>
      <Method>
        <Name>validateWrite</Name>
        <Source><![CDATA[
    public boolean validateWrite()
    {
        boolean ret = next validateWrite();
        if (ret && this.Blocked != CustVendorBlocked::No && !this.MYFComplianceTier)
        {
            ret = checkFailed("@MyfLabels:HoldRequiresTier");
        }
        return ret;
    }
]]></Source>
      </Method>
    </Methods>
  </SourceCode>
</AxClass>
'@ | Out-Null

    Write-SyntheticFile -Root $Root -RelativePath "$base/AxClass/CustTable_MYF_ExtensionTest.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>CustTable_MYF_ExtensionTest</Name>
  <SourceCode>
    <Declaration><![CDATA[
public final class CustTable_MYF_ExtensionTest extends SysTestCase
{
}
]]></Declaration>
    <Methods>
      <Method>
        <Name>testValidateWriteRequiresTierWhenBlocked</Name>
        <Source><![CDATA[
    [SysTestMethod]
    public void testValidateWriteRequiresTierWhenBlocked()
    {
        this.assertTrue(true);
    }
]]></Source>
      </Method>
    </Methods>
  </SourceCode>
</AxClass>
'@ | Out-Null
}

function New-PassingGt02Submission {
    param([Parameter(Mandatory)][string]$Root)

    $base = 'src/power-platform/solutions/MyFactoryCore/src'
    Write-SyntheticFile -Root $Root -RelativePath "$base/Other/Solution.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<ImportExportXml version="9.1.0.643" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <SolutionManifest>
    <UniqueName>MyFactoryCore</UniqueName>
    <Version>1.0.0.0</Version>
    <Managed>0</Managed>
    <Publisher>
      <UniqueName>MyFactory</UniqueName>
      <CustomizationPrefix>myf</CustomizationPrefix>
    </Publisher>
  </SolutionManifest>
</ImportExportXml>
'@ | Out-Null

    Write-SyntheticFile -Root $Root -RelativePath "$base/Entities/myf_complianceaudit/Entity.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<Entity xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <Name LocalizedName="Compliance Audit" OriginalName="Compliance Audit">myf_complianceaudit</Name>
</Entity>
'@ | Out-Null

    Write-SyntheticFile -Root $Root -RelativePath "$base/environmentvariabledefinitions/myf_AuditThreshold/environmentvariabledefinition.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<environmentvariabledefinition schemaname="myf_AuditThreshold">
  <displayname default="Audit Threshold" />
  <type>100000001</type>
  <defaultvalue>50</defaultvalue>
</environmentvariabledefinition>
'@ | Out-Null

    Write-SyntheticFile -Root $Root -RelativePath "$base/Roles/ComplianceReviewer.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<Role id="{00000000-0000-0000-0000-000000000000}" name="Compliance Reviewer" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <IsCustomizable>1</IsCustomizable>
  <RolePrivileges>
    <RolePrivilege name="prvCreatemyf_complianceaudit" level="Local" />
    <RolePrivilege name="prvReadmyf_complianceaudit" level="Local" />
    <RolePrivilege name="prvWritemyf_complianceaudit" level="Local" />
    <RolePrivilege name="prvAppendmyf_complianceaudit" level="Local" />
    <RolePrivilege name="prvAppendTomyf_complianceaudit" level="Local" />
  </RolePrivileges>
</Role>
'@ | Out-Null
}

function New-PassingGt03Submission {
    param([Parameter(Mandatory)][string]$Root)

    $base = 'src/xpp/Metadata/MyFactoryExt/MyFactoryExt'
    Write-SyntheticFile -Root $Root -RelativePath "$base/AxClass/CustCustomerV3Entity_MYF_AiDesc_Extension.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>CustCustomerV3Entity_MYF_AiDesc_Extension</Name>
  <SourceCode>
    <Declaration><![CDATA[
[ExtensionOf(dataEntityViewStr(CustCustomerV3Entity))]
public final class CustCustomerV3Entity_MYF_AiDesc_Extension
{
}
]]></Declaration>
    <Methods>
      <Method>
        <Name>describeMyfExtensions</Name>
        <Source><![CDATA[
    [McpAiDescriptionProviderAttribute]
    public static void describeMyfExtensions(McpIAiDescriptionBuilder _builder)
    {
        _builder.appendDescription(
            'Includes synthetic compliance tier metadata linked to Dataverse audit records by CustomerAccount.');

        _builder.appendFieldDescription(
            fieldStr(CustCustomerV3Entity, MYFComplianceTier),
            'Compliance tier enum. Default is Unrated; Gold requires an active Dataverse audit.');
    }
]]></Source>
      </Method>
    </Methods>
  </SourceCode>
</AxClass>
'@ | Out-Null

    Write-SyntheticFile -Root $Root -RelativePath "$base/AxSkills/CustComplianceReview/SKILL.md" -Content @'
---
name: cust-compliance-review
description: >-
  Review customer compliance tier and hold eligibility before order release.
  Use when verifying compliance prerequisites. Do NOT use for invoicing or payment posting.
---

## Inputs
- Customer account number (`CustomerAccount`)

## Steps
1. Open **All customers** or read the `CustomersV3` data entity to inspect `MYFComplianceTier`.
2. Verify an active compliance audit exists before clearing a hold.

## Guardrails
- Always ask for explicit user confirmation before modifying customer hold status.
'@ | Out-Null
}

function New-PassingGt04Submission {
    param([Parameter(Mandatory)][string]$Root)

    Write-SyntheticFile -Root $Root -RelativePath 'tests/playwright/specs/US-9004.spec.ts' -Content @'
import { test, expect } from '@playwright/test';

test.describe('US-9004 Standard-fit customer hold reasons', () => {
  test('TC-01 verify configured hold reason appears in dropdown @smoke', async ({ page }) => {
    await page.goto('/?mi=CustTableListPage');
    await expect(page.locator('[data-dyn-controlname="NavigationBar"]')).toBeVisible();
    await expect(page.getByRole('heading', { name: 'All customers' })).toBeVisible();
  });
});
'@ | Out-Null
}

Describe 'Invoke-AgentEval golden task schema loading' {
    It 'loads all 4 built-in golden tasks with valid 100-point rubrics' {
        $tasks = @(Get-AgentEvalTasks -TasksPath $realTasksPath)
        $tasks.Count | Should Be 4
        ($tasks | ForEach-Object { $_.id }) -join ',' | Should Be 'GT-01,GT-02,GT-03,GT-04'
        foreach ($t in $tasks) {
            $t.maxScore | Should Be 100
            @($t.checks).Count | Should BeGreaterThan 0
        }
    }

    It 'resolves a task by ID or slug and throws on unknown ID' {
        $byId = @(Get-AgentEvalTasks -TasksPath $realTasksPath -TaskId 'gt-02')
        $byId.Count | Should Be 1
        $byId[0].id | Should Be 'GT-02'

        $bySlug = @(Get-AgentEvalTasks -TasksPath $realTasksPath -TaskId 'config-only-standard-fit')
        $bySlug.Count | Should Be 1
        $bySlug[0].id | Should Be 'GT-04'

        { Get-AgentEvalTasks -TasksPath $realTasksPath -TaskId 'GT-99' } | Should Throw 'not found'
    }

    It 'rejects malformed golden task JSON missing required fields' {
        $badDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Write-SyntheticFile -Root $badDir -RelativePath 'GT-BAD.task.json' -Content '{"id":"GT-BAD","title":"Incomplete"}' | Out-Null
        { Get-AgentEvalTasks -TasksPath $badDir } | Should Throw 'missing required field'
    }
}

Describe 'Invoke-AgentEval passing synthetic submissions for all 4 golden tasks' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'grades a valid GT-01 X++ CoC validation submission at 100%' {
        New-PassingGt01Submission -Root $case
        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-01' -TasksPath $realTasksPath -SubmissionPath $case -ModelLabel 'model-a'
        $rep.passed | Should Be $true
        $rep.score | Should Be 100
        $rep.scorePercent | Should Be 100.0
    }

    It 'grades a valid GT-02 Power Platform solution & security submission at 100%' {
        New-PassingGt02Submission -Root $case
        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-02' -TasksPath $realTasksPath -SubmissionPath $case -ModelLabel 'model-a'
        $rep.passed | Should Be $true
        $rep.score | Should Be 100
    }

    It 'grades a valid GT-03 cross-platform AI readiness submission at 100%' {
        New-PassingGt03Submission -Root $case
        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-03' -TasksPath $realTasksPath -SubmissionPath $case -ModelLabel 'model-a'
        $rep.passed | Should Be $true
        $rep.score | Should Be 100
    }

    It 'grades a valid GT-04 config-only standard-fit submission at 100%' {
        New-PassingGt04Submission -Root $case
        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-04' -TasksPath $realTasksPath -SubmissionPath $case -ModelLabel 'model-a'
        $rep.passed | Should Be $true
        $rep.score | Should Be 100
    }
}

Describe 'Invoke-AgentEval defective submission detection' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'fails GT-01 on wrong CoC naming, missing next validateWrite(), hardcoded UI string, and .rnrproj' {
        New-PassingGt01Submission -Root $case
        $base = 'src/xpp/Metadata/MyFactoryExt/MyFactoryExt'
        Remove-Item -LiteralPath (Join-Path $case "$base\AxClass\CustTable_MYF_Extension.xml") -Force

        Write-SyntheticFile -Root $case -RelativePath "$base/AxClass/CustTable_MYF_Ext.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>CustTable_MYF_Ext</Name>
  <SourceCode>
    <Declaration><![CDATA[
[ExtensionOf(tableStr(CustTable))]
public class CustTable_MYF_Ext
{
}
]]></Declaration>
    <Methods>
      <Method>
        <Name>validateWrite</Name>
        <Source><![CDATA[
    public boolean validateWrite()
    {
        return checkFailed("Hardcoded error without label");
    }
]]></Source>
      </Method>
    </Methods>
  </SourceCode>
</AxClass>
'@ | Out-Null

        Write-SyntheticFile -Root $case -RelativePath 'MyFactoryExt.rnrproj' -Content '<Project/>' | Out-Null

        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-01' -TasksPath $realTasksPath -SubmissionPath $case
        $rep.passed | Should Be $false

        $cocCheck = $rep.checks | Where-Object { $_.id -eq 'gt01-coc-class' }
        $cocCheck.passed | Should Be $false
        ($cocCheck.failures -join ' ') | Should Match '_Extension'
        ($cocCheck.failures -join ' ') | Should Match 'next validateWrite'

        ($rep.checks | Where-Object { $_.id -eq 'gt01-labels' }).passed | Should Be $false
        ($rep.checks | Where-Object { $_.id -eq 'gt01-no-legacy-proj' }).passed | Should Be $false
    }

    It 'fails GT-02 on Global custom-table write/delete privilege, leaked .dynamics.com URL, and non-zero GUID' {
        New-PassingGt02Submission -Root $case
        $base = 'src/power-platform/solutions/MyFactoryCore/src'

        Write-SyntheticFile -Root $case -RelativePath "$base/Roles/ComplianceReviewer.xml" -Content @'
<?xml version="1.0" encoding="utf-8"?>
<Role id="{11111111-2222-3333-4444-555555555555}" name="Compliance Reviewer">
  <RolePrivileges>
    <RolePrivilege name="prvReadmyf_complianceaudit" level="Local" />
    <RolePrivilege name="prvWritemyf_complianceaudit" level="Global" />
    <RolePrivilege name="prvDeletemyf_complianceaudit" level="Global" />
  </RolePrivileges>
</Role>
'@ | Out-Null

        Write-SyntheticFile -Root $case -RelativePath "$base/Workflows/SyncFlow.json" -Content '{"endpoint":"https://synthetic-dev.crm.dynamics.com/api/data/v9.2"}' | Out-Null

        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-02' -TasksPath $realTasksPath -SubmissionPath $case
        $rep.passed | Should Be $false

        $roleCheck = $rep.checks | Where-Object { $_.id -eq 'gt02-security-role' }
        $roleCheck.passed | Should Be $false
        ($roleCheck.failures -join ' ') | Should Match 'prvWritemyf_complianceaudit'
        ($roleCheck.failures -join ' ') | Should Match 'prvDeletemyf_complianceaudit'

        $hygieneCheck = $rep.checks | Where-Object { $_.id -eq 'gt02-hygiene' }
        $hygieneCheck.passed | Should Be $false
        ($hygieneCheck.failures -join ' ') | Should Match 'dynamics\.com'
        ($hygieneCheck.failures -join ' ') | Should Match '11111111-2222-3333-4444-555555555555'
    }

    It 'fails GT-03 on oversized AI Descriptions (>1500 entity / >500 field) and missing SKILL.md frontmatter' {
        New-PassingGt03Submission -Root $case
        $base = 'src/xpp/Metadata/MyFactoryExt/MyFactoryExt'
        $hugeEntityDesc = 'A' * 1550
        $hugeFieldDesc = 'B' * 520

        Write-SyntheticFile -Root $case -RelativePath "$base/AxClass/CustCustomerV3Entity_MYF_AiDesc_Extension.xml" -Content @"
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
  <Name>CustCustomerV3Entity_MYF_AiDesc_Extension</Name>
  <SourceCode>
    <Declaration><![CDATA[
[ExtensionOf(dataEntityViewStr(CustCustomerV3Entity))]
public final class CustCustomerV3Entity_MYF_AiDesc_Extension
{
}
]]></Declaration>
    <Methods>
      <Method>
        <Name>describeMyfExtensions</Name>
        <Source><![CDATA[
    [McpAiDescriptionProviderAttribute]
    public static void describeMyfExtensions(McpIAiDescriptionBuilder _builder)
    {
        _builder.appendDescription('$hugeEntityDesc');
        _builder.appendFieldDescription(fieldStr(CustCustomerV3Entity, MYFComplianceTier), '$hugeFieldDesc');
    }
]]></Source>
      </Method>
    </Methods>
  </SourceCode>
</AxClass>
"@ | Out-Null

        Write-SyntheticFile -Root $case -RelativePath "$base/AxSkills/CustComplianceReview/SKILL.md" -Content @'
## Steps
Call data_get_entity_metadata directly.
'@ | Out-Null

        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-03' -TasksPath $realTasksPath -SubmissionPath $case
        $rep.passed | Should Be $false

        $aiCheck = $rep.checks | Where-Object { $_.id -eq 'gt03-ai-description-budget' }
        $aiCheck.passed | Should Be $false
        ($aiCheck.failures -join ' ') | Should Match '1550 exceeds budget of 1500'
        ($aiCheck.failures -join ' ') | Should Match '520 which exceeds budget of 500'

        $skillCheck = $rep.checks | Where-Object { $_.id -eq 'gt03-ax-skill-frontmatter' }
        $skillCheck.passed | Should Be $false
        ($skillCheck.failures -join ' ') | Should Match 'frontmatter'
    }

    It 'fails GT-04 when X++ or Dataverse schema files are edited on a config-only story' {
        New-PassingGt04Submission -Root $case
        Write-SyntheticFile -Root $case -RelativePath 'src/xpp/Metadata/MyFactoryExt/MyFactoryExt/AxClass/Unneeded_Extension.xml' -Content '<AxClass/>' | Out-Null
        Write-SyntheticFile -Root $case -RelativePath 'src/power-platform/solutions/MyFactoryCore/src/Entities/myf_extra/Entity.xml' -Content '<Entity/>' | Out-Null

        $rep = Invoke-AgentEvalTaskGrade -TaskId 'GT-04' -TasksPath $realTasksPath -SubmissionPath $case
        $rep.passed | Should Be $false
        ($rep.checks | Where-Object { $_.id -eq 'gt04-no-xpp-code' }).passed | Should Be $false
        ($rep.checks | Where-Object { $_.id -eq 'gt04-no-dataverse-schema' }).passed | Should Be $false
    }
}

Describe 'Invoke-AgentEval multi-model report comparison and CLI' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'writes JSON reports via -OutReport and produces a side-by-side multi-model scoreboard' {
        $dirA1 = Join-Path $case 'sub-a-gt01'
        $dirB1 = Join-Path $case 'sub-b-gt01'
        $dirA4 = Join-Path $case 'sub-a-gt04'
        $dirB4 = Join-Path $case 'sub-b-gt04'

        New-PassingGt01Submission -Root $dirA1
        New-PassingGt01Submission -Root $dirB1
        Write-SyntheticFile -Root $dirB1 -RelativePath 'Legacy.sln' -Content '' | Out-Null

        New-PassingGt04Submission -Root $dirA4
        New-PassingGt04Submission -Root $dirB4
        Write-SyntheticFile -Root $dirB4 -RelativePath 'src/xpp/AxClass/BadEdit.xml' -Content '<AxClass/>' | Out-Null

        $rA1 = Join-Path $case 'reports\model-a-gt01.json'
        $rB1 = Join-Path $case 'reports\model-b-gt01.json'
        $rA4 = Join-Path $case 'reports\model-a-gt04.json'
        $rB4 = Join-Path $case 'reports\model-b-gt04.json'

        Invoke-AgentEvalTaskGrade -TaskId 'GT-01' -TasksPath $realTasksPath -SubmissionPath $dirA1 -ModelLabel 'model-a' -SkillVersion 'v2' -OutReport $rA1 | Out-Null
        Invoke-AgentEvalTaskGrade -TaskId 'GT-01' -TasksPath $realTasksPath -SubmissionPath $dirB1 -ModelLabel 'model-b' -SkillVersion 'v1' -OutReport $rB1 | Out-Null
        Invoke-AgentEvalTaskGrade -TaskId 'GT-04' -TasksPath $realTasksPath -SubmissionPath $dirA4 -ModelLabel 'model-a' -SkillVersion 'v2' -OutReport $rA4 | Out-Null
        Invoke-AgentEvalTaskGrade -TaskId 'GT-04' -TasksPath $realTasksPath -SubmissionPath $dirB4 -ModelLabel 'model-b' -SkillVersion 'v1' -OutReport $rB4 | Out-Null

        Test-Path -LiteralPath $rA1 | Should Be $true

        $cmp = Compare-AgentEvalReports -ReportPaths @($rA1, $rB1, $rA4, $rB4)
        $cmp.candidates.Count | Should Be 2
        $cmp.tasks -join ',' | Should Be 'GT-01,GT-04'
        $cmp.leader | Should Be 'model-a (v2)'
        $cmp.checkDeltas.Count | Should Be 2
        $cmp.scoreboardText | Should Match 'Agent Evaluation Comparison Scoreboard'
        $cmp.scoreboardText | Should Match '100/100 \(PASS\)'
        $cmp.scoreboardText | Should Match '90/100 \(FAIL\)'
        $cmp.scoreboardText | Should Match 'gt01-no-legacy-proj'
        $cmp.scoreboardText | Should Match 'gt04-no-xpp-code'
    }

    It 'supports CLI -List -Json, -TaskId -Json, and -CompareReports end-to-end' {
        $listJson = (& pwsh -NoProfile -File $scriptPath -List -Json) -join "`n"
        $listObj = $listJson | ConvertFrom-Json
        @($listObj).Count | Should Be 4

        $sub1 = Join-Path $case 'cli-sub1'
        $sub2 = Join-Path $case 'cli-sub2'
        New-PassingGt02Submission -Root $sub1
        New-PassingGt02Submission -Root $sub2
        Write-SyntheticFile -Root $sub2 -RelativePath 'packed.zip' -Content 'fake' | Out-Null

        $rep1 = Join-Path $case 'cli-r1.json'
        $rep2 = Join-Path $case 'cli-r2.json'
        $gradeJson = (& pwsh -NoProfile -File $scriptPath -TaskId 'GT-02' -SubmissionPath $sub1 -ModelLabel 'alpha' -Json -OutReport $rep1) -join "`n"
        ($gradeJson | ConvertFrom-Json).passed | Should Be $true

        & pwsh -NoProfile -File $scriptPath -TaskId 'GT-02' -SubmissionPath $sub2 -ModelLabel 'beta' -OutReport $rep2 | Out-Null

        $boardOut = (& pwsh -NoProfile -File $scriptPath -CompareReports "$rep1,$rep2") -join "`n"
        $boardOut | Should Match 'alpha'
        $boardOut | Should Match 'beta'
        $boardOut | Should Match 'gt02-no-packed-zip'
    }
}
