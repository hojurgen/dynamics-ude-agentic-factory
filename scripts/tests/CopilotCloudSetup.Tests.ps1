#requires -Version 5.1
<#
.SYNOPSIS
  Focused Pester tests verifying GitHub Copilot cloud agent setup and custom agent targeting (ADR 0005).
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

Describe 'GitHub Copilot cloud agent setup (copilot-setup-steps.yml & custom agents)' {
    It 'defines a valid copilot-setup-steps.yml workflow with exact job name copilot-setup-steps and zero hardcoded GUIDs' {
        $wfPath = Join-Path $repoRoot '.github\workflows\copilot-setup-steps.yml'
        if (-not (Test-Path -LiteralPath $wfPath)) { throw "Missing $wfPath" }

        $content = Get-Content -LiteralPath $wfPath -Raw
        if ($content -notmatch '(?m)^  copilot-setup-steps:\s*$') {
            throw 'Job must be named exactly copilot-setup-steps'
        }
        if ($content -notmatch '(?m)^\s+runs-on:\s+ubuntu-latest\s*$') {
            throw 'Expected default runs-on: ubuntu-latest per ADR 0005'
        }
        if ($content -notmatch 'microsoft/powerplatform-actions/actions-install@v1') {
            throw 'Expected Power Platform CLI installation step'
        }
        if ($content -match '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}') {
            throw 'Hardcoded GUID detected in copilot-setup-steps.yml'
        }

        # Validate YAML syntax via python if available (PyYAML or simple check)
        $py = Get-Command python -ErrorAction SilentlyContinue
        if ($py) {
            $check = & python -c "
import pathlib
p = pathlib.Path(r'$wfPath')
txt = p.read_text(encoding='utf-8')
assert '\t' not in txt, 'Tab character found in YAML'
try:
    import yaml
    doc = yaml.safe_load(txt)
    assert 'jobs' in doc and 'copilot-setup-steps' in doc['jobs']
except ImportError:
    pass
print('OK')
" 2>&1
            if ($LASTEXITCODE -ne 0) { throw "YAML validation failed: $check" }
        }
    }

    It 'scopes local-only agents to target: vscode and leaves cloud-capable agents open to both' {
        $agentsDir = Join-Path $repoRoot '.github\agents'
        $localOnly = @('tdd-author.agent.md', 'xpp-implementer.agent.md')
        $dualMode  = @('power-platform-implementer.agent.md', 'xpp-reviewer.agent.md', 'regression-test-author.agent.md')

        foreach ($f in $localOnly) {
            $raw = Get-Content -LiteralPath (Join-Path $agentsDir $f) -Raw
            if ($raw -notmatch '(?m)^target:\s*vscode\s*$') {
                throw "Expected 'target: vscode' in $f"
            }
        }
        foreach ($f in $dualMode) {
            $raw = Get-Content -LiteralPath (Join-Path $agentsDir $f) -Raw
            if ($raw -match '(?m)^target:\s*vscode\s*$') {
                throw "Did not expect 'target: vscode' in dual-mode agent $f"
            }
        }
    }

    It 'recommends GitHub Pull Requests extension in .vscode/extensions.json for VS Code cloud-agent steering' {
        $extPath = Join-Path $repoRoot '.vscode\extensions.json'
        $json = Get-Content -LiteralPath $extPath -Raw | ConvertFrom-Json
        if ($json.recommendations -notcontains 'GitHub.vscode-pull-request-github') {
            throw 'Expected GitHub.vscode-pull-request-github in .vscode/extensions.json'
        }
    }
}
