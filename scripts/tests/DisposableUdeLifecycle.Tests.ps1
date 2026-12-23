$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$provisionScript = Join-Path $repoRoot 'scripts\Invoke-DisposableUdeProvision.ps1'
$teardownScript = Join-Path $repoRoot 'scripts\Invoke-DisposableUdeTeardown.ps1'
$provisionWorkflow = Join-Path $repoRoot '.github\workflows\provision-release-ude.yml'
$teardownWorkflow = Join-Path $repoRoot '.github\workflows\teardown-release-ude.yml'
$sweepWorkflow = Join-Path $repoRoot '.github\workflows\sweep-orphaned-udes.yml'

. $provisionScript
. $teardownScript

Describe 'Disposable UDE naming and branch sanitization' {
    It 'sanitizes release/R-2026.01 into ude-rel-r-2026-01 for display name and domain slug' {
        $result = ConvertTo-DisposableUdeName -ReleaseBranch 'release/R-2026.01'

        $result.DisplayName | Should Be 'ude-rel-r-2026-01'
        $result.DomainSlug | Should Be 'ude-rel-r-2026-01'
        $result.DomainSlug.Length -le 28 | Should Be $true
    }

    It 'keeps long release branch domain slugs deterministic and within 28 characters' {
        $longBranch = 'release/2026.Q4_Very_Long_Release_Candidate_Name'
        $first = ConvertTo-DisposableUdeName -ReleaseBranch $longBranch
        $second = ConvertTo-DisposableUdeName -ReleaseBranch $longBranch

        $first.DisplayName.StartsWith('ude-rel-') | Should Be $true
        $first.DomainSlug.StartsWith('ude-rel-') | Should Be $true
        $first.DomainSlug.Length -le 28 | Should Be $true
        $first.DomainSlug | Should Match '^[a-z0-9-]+$'
        $first.DomainSlug.EndsWith('-') | Should Be $false
        $first.DomainSlug | Should Be $second.DomainSlug
    }

    It 'sanitizes Story UDE sub-branches with collision-proof -s- boundary' {
        $story = ConvertTo-DisposableUdeName -ReleaseBranch 'release/R-2026-01/US-0010'
        $optIn = ConvertTo-DisposableUdeName -ReleaseBranch 'release/R-2026-01/feat/US-0012'

        $story.IsStoryBranch | Should Be $true
        $story.ParentSlug | Should Be 'r-2026-01'
        $story.StorySlug | Should Be 'us-0010'
        $story.DisplayName | Should Be 'ude-rel-r-2026-01-s-us-0010'
        $story.ChildPrefix | Should Be 'ude-rel-r-2026-01-s-'
        $story.DomainSlug.Length -le 28 | Should Be $true

        $optIn.IsStoryBranch | Should Be $true
        $optIn.DisplayName | Should Be 'ude-rel-r-2026-01-s-feat-us-0012'
        (Get-ExpectedDisposableUdeName -ReleaseBranch 'release/R-2026-01/US-0010') | Should Be 'ude-rel-r-2026-01-s-us-0010'
    }

    It 'rejects non-release branches and invalid prefixes' {
        { ConvertTo-DisposableUdeName -ReleaseBranch 'main' } | Should Throw "start with 'release/'"
        { ConvertTo-DisposableUdeName -ReleaseBranch 'feature/US-0042' } | Should Throw "start with 'release/'"
        { ConvertTo-DisposableUdeName -ReleaseBranch 'release/' } | Should Throw "start with 'release/'"
        { ConvertTo-DisposableUdeName -ReleaseBranch 'release/---' } | Should Throw 'empty sanitized slug'
        { ConvertTo-DisposableUdeName -ReleaseBranch 'release/R-2026-01/---' } | Should Throw 'empty sanitized slug'
        { ConvertTo-DisposableUdeName -ReleaseBranch 'release/R-2026-01' -Prefix 'BAD_PREFIX_' } | Should Throw 'Invalid Prefix'
    }
}

Describe 'Disposable UDE provision plan resolution' {
    It 'selects CopyFromBase with background-operations Disabled by default when BaseEnvironmentId is supplied' {
        $plan = Resolve-ProvisionPlan `
            -ReleaseBranch 'release/R-2026.01' `
            -BaseEnvironmentId 'synthetic-base-use-id'

        $plan.Mode | Should Be 'CopyFromBase'
        $plan.DisplayName | Should Be 'ude-rel-r-2026-01'
        $plan.DomainSlug | Should Be 'ude-rel-r-2026-01'
        $plan.PostCopyRuntimeState | Should Be 'Enabled'
        $plan.PostCopyBackgroundOps | Should Be 'Disabled'
        $plan.Commands.Count | Should Be 3
        $plan.Commands[0] | Should Match 'pac admin create .*--type Sandbox .*--enable-dev-tools'
        $plan.Commands[1] | Should Match 'pac admin copy .*--source-env "synthetic-base-use-id".*--type FullCopy --skip-audit-data'
        $plan.Commands[2] | Should Match 'pac admin set-runtime-state .*--runtime-state Enabled --background-operations Disabled'
    }

    It 'sets background-operations Enabled when -EnableBackgroundOps is passed' {
        $plan = Resolve-ProvisionPlan `
            -ReleaseBranch 'release/R-2026.02' `
            -BaseEnvironmentId 'synthetic-base-use-id' `
            -CopyType 'MinimalCopy' `
            -EnableBackgroundOps

        $plan.Mode | Should Be 'CopyFromBase'
        $plan.PostCopyRuntimeState | Should Be 'Enabled'
        $plan.PostCopyBackgroundOps | Should Be 'Enabled'
        $plan.Commands[1] | Should Match '--type MinimalCopy --skip-audit-data'
        $plan.Commands[2] | Should Match '--runtime-state Enabled --background-operations Enabled'
    }

    It 'falls back to CreateAndDeployMain when BaseEnvironmentId is empty' {
        $plan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026.03'

        $plan.Mode | Should Be 'CreateAndDeployMain'
        $plan.BaseEnvironmentId | Should BeNullOrEmpty
        $plan.Commands[0] | Should Match 'pac admin create .*--enable-dev-tools'
        ($plan.Commands -join "`n") | Should Match 'pac solution pack'
        ($plan.Commands -join "`n") | Should Match 'pac solution import'
        ($plan.Commands -join "`n") | Should Not Match 'pac admin copy'
    }

    It 'uses DataverseSandbox without --templates or --enable-dev-tools and selects Tier 2 BasePpEnvironmentId for CopyFromBase' {
        $plan = Resolve-ProvisionPlan `
            -ReleaseBranch 'release/R-2026.04' `
            -EnvironmentProfile 'DataverseSandbox' `
            -Template '' `
            -BaseFnoEnvironmentId 'synthetic-base-fno-id' `
            -BasePpEnvironmentId 'synthetic-base-pp-id'

        $plan.EnvironmentProfile | Should Be 'DataverseSandbox'
        $plan.Mode | Should Be 'CopyFromBase'
        $plan.BaseSelectionTier | Should Be 'WorkloadDefault'
        $plan.EffectiveBaseEnvironmentId | Should Be 'synthetic-base-pp-id'
        $plan.SourceDataProfile | Should Be 'SyntheticGolden'
        $plan.CopyType | Should Be 'FullCopy'
        $plan.Template | Should BeNullOrEmpty
        $plan.Commands[0] | Should Match 'pac admin create .*--type Sandbox .*--domain "ude-rel-r-2026-04"'
        $plan.Commands[0] | Should Not Match '--templates'
        $plan.Commands[0] | Should Not Match '--enable-dev-tools'
        $plan.Commands[1] | Should Match 'pac admin copy .*--source-env "synthetic-base-pp-id".*--type FullCopy --skip-audit-data'
        $plan.Commands[2] | Should Match 'pac admin set-runtime-state .*--runtime-state Enabled --background-operations Disabled'
    }

    It 'auto-selects MinimalCopy when SourceDataProfile is ProdLike' {
        $plan = Resolve-ProvisionPlan `
            -ReleaseBranch 'release/R-2026.05' `
            -EnvironmentProfile 'FnoUde' `
            -SourceDataProfile 'ProdLike' `
            -BaseFnoEnvironmentId 'synthetic-base-fno-id'

        $plan.Mode | Should Be 'CopyFromBase'
        $plan.BaseSelectionTier | Should Be 'WorkloadDefault'
        $plan.EffectiveBaseEnvironmentId | Should Be 'synthetic-base-fno-id'
        $plan.SourceDataProfile | Should Be 'ProdLike'
        $plan.CopyType | Should Be 'MinimalCopy'
        $plan.Commands[1] | Should Match 'pac admin copy .*--source-env "synthetic-base-fno-id".*--type MinimalCopy --skip-audit-data'
    }

    It 'prioritizes explicit -BaseEnvironmentId override over workload-matched defaults (Tier 1)' {
        $selection = Resolve-BaseEnvironmentSelection `
            -EnvironmentProfile 'DataverseSandbox' `
            -BaseEnvironmentId 'synthetic-explicit-override-id' `
            -BaseFnoEnvironmentId 'synthetic-base-fno-id' `
            -BasePpEnvironmentId 'synthetic-base-pp-id'

        $selection.Mode | Should Be 'CopyFromBase'
        $selection.BaseSelectionTier | Should Be 'ExplicitOverride'
        $selection.EffectiveBaseEnvironmentId | Should Be 'synthetic-explicit-override-id'

        $plan = Resolve-ProvisionPlan `
            -ReleaseBranch 'release/R-2026.06' `
            -EnvironmentProfile 'FnoUde' `
            -BaseEnvironmentId 'synthetic-explicit-override-id' `
            -BaseFnoEnvironmentId 'synthetic-base-fno-id' `
            -BasePpEnvironmentId 'synthetic-base-pp-id'

        $plan.BaseSelectionTier | Should Be 'ExplicitOverride'
        $plan.EffectiveBaseEnvironmentId | Should Be 'synthetic-explicit-override-id'
        $plan.Commands[1] | Should Match '--source-env "synthetic-explicit-override-id"'
    }

    It 'uses --macro-region instead of --region when -MacroRegion is specified (pac 2.13+)' {
        $plan = Resolve-ProvisionPlan `
            -ReleaseBranch 'release/R-2026.08' `
            -EnvironmentProfile 'FnoUde' `
            -MacroRegion 'eu-efta'

        $plan.RegionArgFlag | Should Be '--macro-region'
        $plan.RegionArgValue | Should Be 'eu-efta'
        $plan.Commands[0] | Should Match '--macro-region "eu-efta"'
        $plan.Commands[0] | Should Not Match '--region '
    }

    It 'uses --type Developer, forces CreateAndDeployMain with single-user/2 GB warning, and throws when a Base ID is supplied for PowerPlatformDeveloper' {
        $plan = Resolve-ProvisionPlan `
            -ReleaseBranch 'release/R-2026.07' `
            -EnvironmentProfile 'PowerPlatformDeveloper' `
            -Template '' `
            -BasePpEnvironmentId 'synthetic-base-pp-id'

        $plan.EnvironmentProfile | Should Be 'PowerPlatformDeveloper'
        $plan.Mode | Should Be 'CreateAndDeployMain'
        $plan.BaseSelectionTier | Should Be 'None'
        $plan.EffectiveBaseEnvironmentId | Should BeNullOrEmpty
        $plan.Warning | Should Match 'single-user'
        $plan.Warning | Should Match '2 GB'
        $plan.Warning | Should Match 'learn\.microsoft\.com/power-platform/developer/plan#faq'
        $plan.Commands[0] | Should Match 'pac admin create .*--type Developer .*--domain "ude-rel-r-2026-07"'
        $plan.Commands[0] | Should Not Match '--templates'
        $plan.Commands[0] | Should Not Match '--enable-dev-tools'
        ($plan.Commands -join "`n") | Should Not Match 'pac admin copy'

        {
            Resolve-ProvisionPlan `
                -ReleaseBranch 'release/R-2026.07' `
                -EnvironmentProfile 'PowerPlatformDeveloper' `
                -BaseEnvironmentId 'synthetic-explicit-base-id'
        } | Should Throw '2 GB'
    }
}

Describe 'Disposable UDE teardown safety guardrails' {
    It 'allows a matching prefixed Sandbox UDE not in ProtectedEnvironmentIds' {
        $ok = Assert-SafeToDeleteUde `
            -ReleaseBranch 'release/R-2026.01' `
            -EnvironmentName 'ude-rel-r-2026-01' `
            -EnvironmentType 'Sandbox' `
            -EnvironmentId 'synthetic-release-ude-id' `
            -ProtectedEnvironmentIds @('synthetic-base-use-id')

        $ok | Should Be $true
    }

    It 'allows a matching prefixed Developer disposable environment while blocking Trial, Production, Default, and ProtectedEnvironmentIds' {
        $ok = Assert-SafeToDeleteUde `
            -ReleaseBranch 'release/R-2026.07' `
            -EnvironmentName 'ude-rel-r-2026-07' `
            -EnvironmentType 'Developer' `
            -EnvironmentId 'synthetic-release-dev-id' `
            -ProtectedEnvironmentIds @('synthetic-base-pp-id')

        $ok | Should Be $true

        {
            Assert-SafeToDeleteUde `
                -ReleaseBranch 'release/R-2026.07' `
                -EnvironmentName 'ude-rel-r-2026-07' `
                -EnvironmentType 'Trial' `
                -EnvironmentId 'synthetic-trial-id'
        } | Should Throw 'protected type'

        {
            Assert-SafeToDeleteUde `
                -ReleaseBranch 'release/R-2026.07' `
                -EnvironmentName 'ude-rel-r-2026-07' `
                -EnvironmentType 'Developer' `
                -EnvironmentId 'synthetic-base-pp-id' `
                -ProtectedEnvironmentIds @('synthetic-base-pp-id')
        } | Should Throw 'ProtectedEnvironmentIds'
    }

    It 'blocks environments whose name does not start with the disposable prefix' {
        {
            Assert-SafeToDeleteUde `
                -ReleaseBranch 'release/R-2026.01' `
                -EnvironmentName 'ude-shared-sandbox' `
                -EnvironmentType 'Sandbox' `
                -EnvironmentId 'synthetic-other-id'
        } | Should Throw 'does not start with required disposable prefix'
    }

    It 'blocks Production and Default environment types even when prefixed' {
        {
            Assert-SafeToDeleteUde `
                -ReleaseBranch 'release/R-2026.01' `
                -EnvironmentName 'ude-rel-r-2026-01' `
                -EnvironmentType 'Production' `
                -EnvironmentId 'synthetic-prod-id'
        } | Should Throw 'protected type'

        {
            Assert-SafeToDeleteUde `
                -ReleaseBranch 'release/R-2026.01' `
                -EnvironmentName 'ude-rel-r-2026-01' `
                -EnvironmentType 'Default' `
                -EnvironmentId 'synthetic-default-id'
        } | Should Throw 'protected type'
    }

    It 'blocks environment IDs present in ProtectedEnvironmentIds (e.g. BASE_ENVIRONMENT_ID)' {
        {
            Assert-SafeToDeleteUde `
                -ReleaseBranch 'release/R-2026.01' `
                -EnvironmentName 'ude-rel-r-2026-01' `
                -EnvironmentType 'Sandbox' `
                -EnvironmentId 'synthetic-base-use-id' `
                -ProtectedEnvironmentIds @('synthetic-base-use-id')
        } | Should Throw 'ProtectedEnvironmentIds'
    }

    It 'blocks non-release branches during teardown' {
        {
            Assert-SafeToDeleteUde `
                -ReleaseBranch 'main' `
                -EnvironmentName 'ude-rel-main' `
                -EnvironmentType 'Sandbox' `
                -EnvironmentId 'synthetic-main-id'
        } | Should Throw "must start with 'release/'"
    }

    It 'resolves cascade teardown targets for parent Release UDE and child Story UDEs without colliding with sibling releases' {
        $envs = @(
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01';              EnvironmentId = 'id-parent';  Type = 'Sandbox' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01-s-us-0010';    EnvironmentId = 'id-story1';  Type = 'Sandbox' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01-s-pp-us-0012'; EnvironmentId = 'id-story2';  Type = 'Sandbox' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01-hotfix';       EnvironmentId = 'id-sibling'; Type = 'Sandbox' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-010';             EnvironmentId = 'id-other';   Type = 'Sandbox' },
            [pscustomobject]@{ DisplayName = 'base-golden-use';                 EnvironmentId = 'id-base';    Type = 'Sandbox' }
        )

        $targets = Resolve-CascadeTeardownTargets `
            -ReleaseBranch 'release/R-2026-01' `
            -Environments $envs `
            -ProtectedEnvironmentIds @('id-base')

        $targets.Count | Should Be 3
        ($targets.DisplayName -join ',') | Should Be 'ude-rel-r-2026-01,ude-rel-r-2026-01-s-us-0010,ude-rel-r-2026-01-s-pp-us-0012'
        ($targets | Where-Object Role -eq 'ReleaseUde').Count | Should Be 1
        ($targets | Where-Object Role -eq 'StoryUde').Count | Should Be 2

        { Get-StoryUdeChildPrefix -ReleaseBranch 'release/R-2026-01/US-0010' } | Should Throw 'top-level'

        {
            Resolve-CascadeTeardownTargets `
                -ReleaseBranch 'release/R-2026-01' `
                -Environments @([pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01-s-us-0010'; EnvironmentId = 'id-protected'; Type = 'Sandbox' }) `
                -ProtectedEnvironmentIds @('id-protected')
        } | Should Throw 'ProtectedEnvironmentIds'
    }
}

Describe 'Disposable UDE scripts end-to-end DryRun execution' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
    }

    It 'runs Invoke-DisposableUdeProvision.ps1 -DryRun and writes GITHUB_OUTPUT without calling pac' {
        $ghOut = Join-Path $case 'github-output-provision.txt'
        $savedOut = $env:GITHUB_OUTPUT
        try {
            $env:GITHUB_OUTPUT = $ghOut
            $result = & $provisionScript `
                -ReleaseBranch 'release/R-2026.01' `
                -BaseEnvironmentId 'synthetic-base-use-id' `
                -DryRun

            $result.Mode | Should Be 'CopyFromBase'
            $result.DisplayName | Should Be 'ude-rel-r-2026-01'
            $result.PostCopyBackgroundOps | Should Be 'Disabled'

            $content = Get-Content -LiteralPath $ghOut -Raw
            $content | Should Match 'UDE_ENVIRONMENT_NAME=ude-rel-r-2026-01'
            $content | Should Match 'UDE_ENVIRONMENT_ID=dry-run'
            $content | Should Match 'UDE_DATAVERSE_URL='
        } finally {
            $env:GITHUB_OUTPUT = $savedOut
        }
    }

    It 'runs Invoke-DisposableUdeTeardown.ps1 -DryRun and enforces protected IDs without calling pac' {
        $ghOut = Join-Path $case 'github-output-teardown.txt'
        $savedOut = $env:GITHUB_OUTPUT
        try {
            $env:GITHUB_OUTPUT = $ghOut
            $result = & $teardownScript `
                -ReleaseBranch 'release/R-2026.01' `
                -EnvironmentId 'synthetic-release-ude-id' `
                -ProtectedEnvironmentIds @('synthetic-base-use-id') `
                -CascadeChildren `
                -DryRun

            $result.DisplayName | Should Be 'ude-rel-r-2026-01'
            $result.CascadeChildren | Should Be $true
            $result.ChildPrefix | Should Be 'ude-rel-r-2026-01-s-'
            $result.GuardrailsPassed | Should Be $true
            $result.Commands[0] | Should Match 'pac admin delete --environment "synthetic-release-ude-id"'

            $content = Get-Content -LiteralPath $ghOut -Raw
            $content | Should Match 'UDE_ENVIRONMENT_NAME=ude-rel-r-2026-01'
            $content | Should Match 'UDE_TEARDOWN_STATUS=dry-run'

            {
                & $teardownScript `
                    -ReleaseBranch 'release/R-2026.01' `
                    -EnvironmentId 'synthetic-base-use-id' `
                    -ProtectedEnvironmentIds @('synthetic-base-use-id') `
                    -DryRun
            } | Should Throw 'ProtectedEnvironmentIds'
        } finally {
            $env:GITHUB_OUTPUT = $savedOut
        }
    }
}

Describe 'Disposable UDE duplicate DisplayName rejection and stateful resume recovery' {
    BeforeEach {
        $stateCase = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $stateCase -Force | Out-Null
    }

    It 'rejects ambiguous duplicate DisplayNames and lists all matching EnvironmentIds' {
        $dups = @(
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01'; EnvironmentId = 'env-dup-01'; Type = 'Sandbox'; EnvironmentUrl = 'https://dup1.example.invalid' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01'; EnvironmentId = 'env-dup-02'; Type = 'Sandbox'; EnvironmentUrl = 'https://dup2.example.invalid' }
        )

        { Resolve-UniquePacEnvironmentByName -Environments $dups -DisplayName 'ude-rel-r-2026-01' } | Should Throw 'env-dup-01, env-dup-02'

        $plan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-01' -BaseEnvironmentId 'synthetic-base-id'
        { Resolve-ExistingEnvironmentReuseAction -Plan $plan -MatchingEnvironments $dups -State $null } | Should Throw 'env-dup-01, env-dup-02'

        { Resolve-CascadeTeardownTargets -ReleaseBranch 'release/R-2026-01' -Environments $dups } | Should Throw 'env-dup-01, env-dup-02'
    }

    It 'round-trips provisioning state JSON via Save-ProvisionState and Get-ProvisionState' {
        $plan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-09' -BaseEnvironmentId 'synthetic-base-fno'
        $statePath = Join-Path $stateCase 'ude-state.json'
        $record = New-ProvisionStateRecord -Plan $plan -Stage 'Copied' -EnvironmentId 'env-09' -DataverseUrl 'https://env09.example.invalid' -LastError 'transient timeout'

        $saved = Save-ProvisionState -StateFile $statePath -State $record
        $loaded = Get-ProvisionState -StateFile $statePath

        $saved.Stage | Should Be 'Copied'
        $loaded.ReleaseBranch | Should Be 'release/R-2026-09'
        $loaded.DisplayName | Should Be 'ude-rel-r-2026-09'
        $loaded.EnvironmentId | Should Be 'env-09'
        $loaded.EnvironmentProfile | Should Be 'FnoUde'
        $loaded.EnvironmentType | Should Be 'Sandbox'
        $loaded.Mode | Should Be 'CopyFromBase'
        $loaded.EffectiveBaseEnvironmentId | Should Be 'synthetic-base-fno'
        $loaded.CopyType | Should Be 'FullCopy'
        $loaded.Stage | Should Be 'Copied'
        $loaded.LastError | Should Be 'transient timeout'
        $loaded.UpdatedAtUtc | Should Not BeNullOrEmpty
    }

    It 'reuses an existing Ready environment with non-empty EnvironmentUrl and healthy live state' {
        $plan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-10' -BaseEnvironmentId 'synthetic-base-fno'
        $envObj = [pscustomobject]@{
            DisplayName    = 'ude-rel-r-2026-10'
            EnvironmentId  = 'env-10'
            Type           = 'Sandbox'
            EnvironmentUrl = 'https://env10.example.invalid'
            State          = 'Ready'
        }
        $state = New-ProvisionStateRecord -Plan $plan -Stage 'Ready' -EnvironmentId 'env-10' -DataverseUrl 'https://env10.example.invalid'

        $decision = Resolve-ExistingEnvironmentReuseAction -Plan $plan -MatchingEnvironments @($envObj) -State $state
        $decision.Action | Should Be 'ReuseReady'
        $decision.NextStage | Should BeNullOrEmpty

        $unhealthy = [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-10'; EnvironmentId = 'env-10'; Type = 'Sandbox'; EnvironmentUrl = 'https://env10.example.invalid'; State = 'Preparing' }
        { Resolve-ExistingEnvironmentReuseAction -Plan $plan -MatchingEnvironments @($unhealthy) -State $state } | Should Throw 'Preparing'

        $noUrl = [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-10'; EnvironmentId = 'env-10'; Type = 'Sandbox'; EnvironmentUrl = ''; State = 'Ready' }
        { Resolve-ExistingEnvironmentReuseAction -Plan $plan -MatchingEnvironments @($noUrl) -State $state } | Should Throw 'EnvironmentUrl'
    }

    It 'resumes incomplete CopyFromBase and CreateAndDeployMain stages from the exact next step' {
        $copyPlan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-11' -BaseEnvironmentId 'synthetic-base-fno'
        $envObj = [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-11'; EnvironmentId = 'env-11'; Type = 'Sandbox'; EnvironmentUrl = 'https://env11.example.invalid' }

        $afterCreate = Resolve-ExistingEnvironmentReuseAction `
            -Plan $copyPlan `
            -MatchingEnvironments @($envObj) `
            -State (New-ProvisionStateRecord -Plan $copyPlan -Stage 'Created' -EnvironmentId 'env-11')
        $afterCreate.Action | Should Be 'ResumeFromStage'
        $afterCreate.NextStage | Should Be 'Copy'

        $afterCopy = Resolve-ExistingEnvironmentReuseAction `
            -Plan $copyPlan `
            -MatchingEnvironments @($envObj) `
            -State (New-ProvisionStateRecord -Plan $copyPlan -Stage 'Copied' -EnvironmentId 'env-11')
        $afterCopy.Action | Should Be 'ResumeFromStage'
        $afterCopy.NextStage | Should Be 'Runtime'

        $afterRuntime = Resolve-ExistingEnvironmentReuseAction `
            -Plan $copyPlan `
            -MatchingEnvironments @($envObj) `
            -State (New-ProvisionStateRecord -Plan $copyPlan -Stage 'RuntimeConfigured' -EnvironmentId 'env-11')
        $afterRuntime.Action | Should Be 'ResumeFromStage'
        $afterRuntime.NextStage | Should Be 'Finalize'

        $deployPlan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-11'
        $afterCreateDeploy = Resolve-ExistingEnvironmentReuseAction `
            -Plan $deployPlan `
            -MatchingEnvironments @($envObj) `
            -State (New-ProvisionStateRecord -Plan $deployPlan -Stage 'Created' -EnvironmentId 'env-11')
        $afterCreateDeploy.Action | Should Be 'ResumeFromStage'
        $afterCreateDeploy.NextStage | Should Be 'ImportSolutions'
    }

    It 'rejects EnvironmentType, EnvironmentProfile, and CopyFromBase source mismatches unless overridden appropriately' {
        $fnoPlan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-12' -EnvironmentProfile 'FnoUde' -BaseEnvironmentId 'synthetic-base-a'
        $devEnv = [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-12'; EnvironmentId = 'env-12'; Type = 'Developer'; EnvironmentUrl = 'https://env12.example.invalid' }

        # Type mismatch always throws (even with -ForceReconfigure)
        { Resolve-ExistingEnvironmentReuseAction -Plan $fnoPlan -MatchingEnvironments @($devEnv) -State $null -ForceReconfigure } | Should Throw 'type mismatch'

        $sandboxEnv = [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-12'; EnvironmentId = 'env-12'; Type = 'Sandbox'; EnvironmentUrl = 'https://env12.example.invalid' }
        $ppPlan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-12' -EnvironmentProfile 'DataverseSandbox' -Template '' -BaseEnvironmentId 'synthetic-base-a'
        $ppState = New-ProvisionStateRecord -Plan $ppPlan -Stage 'Ready' -EnvironmentId 'env-12' -DataverseUrl 'https://env12.example.invalid'

        # Profile mismatch throws without -ForceReconfigure
        { Resolve-ExistingEnvironmentReuseAction -Plan $fnoPlan -MatchingEnvironments @($sandboxEnv) -State $ppState } | Should Throw 'EnvironmentProfile mismatch'

        # Copy source mismatch throws without -ForceReconfigure
        $otherBasePlan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-12' -EnvironmentProfile 'FnoUde' -BaseEnvironmentId 'synthetic-base-b'
        $baseAState = New-ProvisionStateRecord -Plan $fnoPlan -Stage 'Ready' -EnvironmentId 'env-12' -DataverseUrl 'https://env12.example.invalid'
        { Resolve-ExistingEnvironmentReuseAction -Plan $otherBasePlan -MatchingEnvironments @($sandboxEnv) -State $baseAState } | Should Throw 'Base environment source mismatch'

        # With -ForceReconfigure, resumes from Copy
        $forced = Resolve-ExistingEnvironmentReuseAction -Plan $otherBasePlan -MatchingEnvironments @($sandboxEnv) -State $baseAState -ForceReconfigure
        $forced.Action | Should Be 'ResumeFromStage'
        $forced.NextStage | Should Be 'Copy'
    }

    It 'refuses to silently assume unmanaged existing environments are Ready without -AdoptExisting or -ForceReconfigure' {
        $plan = Resolve-ProvisionPlan -ReleaseBranch 'release/R-2026-13' -BaseEnvironmentId 'synthetic-base-fno'
        $unmanaged = [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-13'; EnvironmentId = 'env-13'; Type = 'Sandbox'; EnvironmentUrl = 'https://env13.example.invalid'; State = 'Ready' }

        { Resolve-ExistingEnvironmentReuseAction -Plan $plan -MatchingEnvironments @($unmanaged) -State $null } | Should Throw '-AdoptExisting'

        $adopted = Resolve-ExistingEnvironmentReuseAction -Plan $plan -MatchingEnvironments @($unmanaged) -State $null -AdoptExisting
        $adopted.Action | Should Be 'AdoptExisting'
    }

    It 'resolves unpacked solution PackFolder from factory.config.yaml preferring <sol>\src over <sol>' {
        # Verify against real repo layout (MyFactoryCore/src/Other/Solution.xml)
        $repoSolutions = @(Resolve-UnpackedSolutionFolders -RepoRoot $repoRoot)
        $repoSolutions.Count | Should Be 1
        $repoSolutions[0].Name | Should Be 'MyFactoryCore'
        $repoSolutions[0].PackFolder | Should Match 'MyFactoryCore[\\/]src$'

        # Verify custom solutions_root and fallback to <sol>\Other\Solution.xml
        $fakeRepo = Join-Path $stateCase 'fake-repo'
        $customRoot = Join-Path $fakeRepo 'custom-pp\sols'
        New-Item -ItemType Directory -Path (Join-Path $customRoot 'SolWithSrc\src\Other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $customRoot 'SolWithSrc\src\Other\Solution.xml') -Value '<ImportExportXml />'
        New-Item -ItemType Directory -Path (Join-Path $customRoot 'SolDirect\Other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $customRoot 'SolDirect\Other\Solution.xml') -Value '<ImportExportXml />'
        New-Item -ItemType Directory -Path (Join-Path $customRoot 'NotASolution') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $fakeRepo 'factory.config.yaml') -Value "power_platform:`n  solutions_root: custom-pp/sols`n"

        $resolved = @(Resolve-UnpackedSolutionFolders -RepoRoot $fakeRepo)
        $resolved.Count | Should Be 2
        ($resolved | Where-Object Name -eq 'SolWithSrc').PackFolder | Should Match 'SolWithSrc[\\/]src$'
        ($resolved | Where-Object Name -eq 'SolDirect').PackFolder | Should Match 'SolDirect$'
    }
}

Describe 'Best-effort cascade teardown and orphan UDE sweep' {
    BeforeEach {
        $sweepCase = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $sweepCase -Force | Out-Null
    }

    It 'continues deleting remaining validated targets when one target fails and reports per-target status' {
        $targets = @(
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01';           EnvironmentId = 'id-parent'; Type = 'Sandbox'; Role = 'ReleaseUde' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01-s-us-0010'; EnvironmentId = 'id-story1'; Type = 'Sandbox'; Role = 'StoryUde' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01-s-us-0011'; EnvironmentId = 'id-story2'; Type = 'Sandbox'; Role = 'StoryUde' }
        )

        $attempted = New-Object System.Collections.Generic.List[string]
        $summary = Invoke-BestEffortTeardownTargets `
            -Targets $targets `
            -ReleaseBranch 'release/R-2026-01' `
            -ProtectedEnvironmentIds @('id-base') `
            -DeleteAction {
                param($t)
                $attempted.Add($t.EnvironmentId)
                if ($t.EnvironmentId -eq 'id-story1') {
                    throw 'simulated 503 transient failure'
                }
            }

        ($attempted -join ',') | Should Be 'id-parent,id-story1,id-story2'
        $summary.Status | Should Be 'partial-failure'
        $summary.DeletedCount | Should Be 2
        $summary.FailedCount | Should Be 1
        $summary.Failed[0].EnvironmentId | Should Be 'id-story1'
        $summary.Failed[0].Error | Should Match 'simulated 503'
        $summary.Deleted[0].Status | Should Be 'deleted'
    }

    It 'blocks protected targets during best-effort sweep without invoking DeleteAction' {
        $targets = @(
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01'; EnvironmentId = 'id-protected'; Type = 'Sandbox'; Role = 'ReleaseUde' },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01-s-us-0010'; EnvironmentId = 'id-ok'; Type = 'Sandbox'; Role = 'StoryUde' }
        )
        $attempted = New-Object System.Collections.Generic.List[string]
        $summary = Invoke-BestEffortTeardownTargets `
            -Targets $targets `
            -ReleaseBranch 'release/R-2026-01' `
            -ProtectedEnvironmentIds @('id-protected') `
            -DeleteAction {
                param($t)
                $attempted.Add($t.EnvironmentId)
            }

        ($attempted -join ',') | Should Be 'id-ok'
        $summary.DeletedCount | Should Be 1
        $summary.FailedCount | Should Be 1
        $summary.Failed[0].Error | Should Match 'ProtectedEnvironmentIds'
    }

    It 'supports state-file lookup and explicit -AdditionalEnvironmentIds in cascade teardown' {
        $statePath = Join-Path $sweepCase 'state.json'
        @{ ReleaseBranch = 'release/R-2026-01'; EnvironmentId = 'id-from-state' } | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding UTF8

        (Get-TeardownEnvironmentIdFromStateFile -StateFile $statePath -ReleaseBranch 'release/R-2026-01') | Should Be 'id-from-state'
        (Get-TeardownEnvironmentIdFromStateFile -StateFile $statePath -ReleaseBranch 'release/R-2026-99') | Should BeNullOrEmpty

        $envs = @(
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-01';        EnvironmentId = 'id-parent'; Type = 'Sandbox' },
            [pscustomobject]@{ DisplayName = 'ude-rel-legacy-explicit';  EnvironmentId = 'id-extra';  Type = 'Sandbox' }
        )
        $targets = Resolve-CascadeTeardownTargets `
            -ReleaseBranch 'release/R-2026-01' `
            -Environments $envs `
            -AdditionalEnvironmentIds @('id-extra')
        $targets.Count | Should Be 2
        ($targets.EnvironmentId -join ',') | Should Be 'id-parent,id-extra'
    }

    It 'detects only aged orphaned disposable environments while preserving active releases, young UDEs, protected IDs, and Production' {
        $now = [datetime]::new(2026, 12, 23, 12, 0, 0, [System.DateTimeKind]::Utc)
        $envs = @(
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-active';              EnvironmentId = 'id-active';    Type = 'Sandbox';    CreatedTime = $now.AddHours(-72).ToString('o') },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-active-s-us-0010';    EnvironmentId = 'id-act-child'; Type = 'Sandbox';    CreatedTime = $now.AddHours(-72).ToString('o') },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-old-orphan';          EnvironmentId = 'id-orphan-1';  Type = 'Sandbox';    CreatedTime = $now.AddHours(-48).ToString('o') },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-dev-orphan';          EnvironmentId = 'id-orphan-2';  Type = 'Developer';  CreatedTime = $null },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-too-young';           EnvironmentId = 'id-young';     Type = 'Sandbox';    CreatedTime = $now.AddHours(-4).ToString('o') },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-protected';           EnvironmentId = 'id-base-fno';  Type = 'Sandbox';    CreatedTime = $now.AddHours(-96).ToString('o') },
            [pscustomobject]@{ DisplayName = 'ude-rel-r-2026-prod';                EnvironmentId = 'id-prod';      Type = 'Production'; CreatedTime = $now.AddHours(-96).ToString('o') },
            [pscustomobject]@{ DisplayName = 'shared-golden-sandbox';               EnvironmentId = 'id-unprefix';  Type = 'Sandbox';    CreatedTime = $now.AddHours(-96).ToString('o') }
        )

        $orphans = Resolve-OrphanedDisposableEnvironments `
            -Environments $envs `
            -ActiveReleaseBranches @('release/R-2026-active') `
            -Prefix 'ude-rel-' `
            -ProtectedEnvironmentIds @('id-base-fno') `
            -MinAgeHours 24 `
            -NowUtc $now

        $orphans.Count | Should Be 2
        ($orphans.EnvironmentId -join ',') | Should Be 'id-orphan-1,id-orphan-2'

        # End-to-end -SweepOrphans -DryRun writes GITHUB_OUTPUT without calling pac
        $ghOut = Join-Path $sweepCase 'github-output-sweep.txt'
        $savedOut = $env:GITHUB_OUTPUT
        try {
            $env:GITHUB_OUTPUT = $ghOut
            $res = & $teardownScript `
                -SweepOrphans `
                -ActiveReleaseBranches @('release/R-2026-active') `
                -ProtectedEnvironmentIds @('id-base-fno') `
                -MinAgeHours 24 `
                -Environments $envs `
                -DryRun

            $res.Status | Should Be 'dry-run'
            $res.OrphanCount | Should Be 2
            $content = Get-Content -LiteralPath $ghOut -Raw
            $content | Should Match 'UDE_TEARDOWN_STATUS=dry-run'
            $content | Should Match 'UDE_ORPHAN_COUNT=2'
            $content | Should Match 'ude-rel-r-2026-old-orphan'
        } finally {
            $env:GITHUB_OUTPUT = $savedOut
        }
    }
}

Describe 'Disposable UDE GitHub Actions workflow YAML sanity checks' {
    It 'parses all three workflow files as valid YAML with OIDC permissions, concurrency, and no hardcoded GUIDs' {
        $guidPattern = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
        $allWorkflows = @($provisionWorkflow, $teardownWorkflow, $sweepWorkflow)

        foreach ($wfPath in $allWorkflows) {
            Test-Path -LiteralPath $wfPath -PathType Leaf | Should Be $true
            $raw = Get-Content -LiteralPath $wfPath -Raw

            ($raw -match "`t") | Should Be $false
            ($raw -match $guidPattern) | Should Be $false
            $raw | Should Match 'id-token:\s*write'
            $raw | Should Match 'concurrency:'
            $raw | Should Match 'cancel-in-progress:\s*false'
            $raw | Should Match 'microsoft/powerplatform-actions/actions-install@v1'
            $raw | Should Match '--githubFederated'
            $raw | Should Match 'vars\.PP_APP_ID'
            $raw | Should Match 'vars\.PP_TENANT_ID'
        }

        $provRaw = Get-Content -LiteralPath $provisionWorkflow -Raw
        $provRaw | Should Match 'provision-ude'
        $provRaw | Should Match 'provision-pp-ude'
        $provRaw | Should Match 'types:\s*\[labeled\]'
        $provRaw | Should Match 'ude-provision-state:'
        $provRaw | Should Match 'if:\s*always\(\)'
        $provRaw | Should Match 'StateFile'

        $tearRaw = Get-Content -LiteralPath $teardownWorkflow -Raw
        $tearRaw | Should Match 'CascadeChildren'
        $tearRaw | Should Match 'provision-ude'
        $tearRaw | Should Match 'UDE_CASCADE_FAILED_COUNT'

        $sweepRaw = Get-Content -LiteralPath $sweepWorkflow -Raw
        $sweepRaw | Should Match "cron:\s*'0 4 \* \* 1'"
        $sweepRaw | Should Match 'workflow_dispatch:'
        $sweepRaw | Should Match 'default:\s*true'
        $sweepRaw | Should Match 'PP_AUTO_SWEEP_ORPHANS'
        $sweepRaw | Should Match "git ls-remote --heads origin 'release/\*'"
        $sweepRaw | Should Match 'SweepOrphans'

        foreach ($wfPath in $allWorkflows) {
            if (Get-Command 'python' -ErrorAction SilentlyContinue) {
                $pyCheck = @'
import sys, yaml
with open(sys.argv[1], 'r', encoding='utf-8') as f:
    doc = yaml.safe_load(f)
assert isinstance(doc, dict), 'Workflow root must be a mapping'
assert ('on' in doc or True in doc), 'Workflow must define triggers'
assert 'jobs' in doc and isinstance(doc['jobs'], dict) and len(doc['jobs']) > 0, 'Workflow must define jobs'
assert doc.get('permissions', {}).get('id-token') == 'write', 'Workflow must request id-token: write'
assert isinstance(doc.get('concurrency'), dict) and doc['concurrency'].get('cancel-in-progress') is False, 'Workflow must configure concurrency with cancel-in-progress: false'
print('OK')
'@
                $pyOut = $pyCheck | & python - $wfPath 2>&1
                $LASTEXITCODE | Should Be 0
                ($pyOut -join '') | Should Match 'OK'
            }
        }

        $provisionRaw = Get-Content -LiteralPath $provisionWorkflow -Raw
        $provisionRaw | Should Match 'environment_profile:'
        $provisionRaw | Should Match 'base_environment_id:'
        $provisionRaw | Should Match 'source_data_profile:'
        $provisionRaw | Should Match 'vars\.BASE_FNO_ENVIRONMENT_ID'
        $provisionRaw | Should Match 'vars\.BASE_PP_ENVIRONMENT_ID'

        $teardownRaw = Get-Content -LiteralPath $teardownWorkflow -Raw
        $teardownRaw | Should Match 'BASE_ENVIRONMENT_ID'
        $teardownRaw | Should Match 'ProtectedEnvironmentIds'
        $teardownRaw | Should Match 'teardown-ude'
        $teardownRaw | Should Match 'tag-release:'
        $teardownRaw | Should Match 'pull_request\.merged == true'
        $teardownRaw | Should Match 'TAG_NAME="rel/\$\{RELEASE_ID\}"'
        $teardownRaw | Should Match 'gh release create'
    }
}
