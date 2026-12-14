# Runbook

## One-time setup

1. Run `scripts\Test-Prerequisites.ps1` and fix what it reports.
2. Create or connect a Unified Developer Environment (UDE) of type Sandbox (Trial does not work) and download its metadata. See [Learn: inner loop](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-innerloop). To create one from the command line:

   ```powershell
   pac admin create --name "<name>" --domain "<domain>" --type Sandbox --templates "D365_FinOps_Finance" --macro-region <region> --enable-dev-tools --enable-demo-data --async
   ```

   Provisioning continues asynchronously; an accepted request is not a ready environment ([Learn](https://learn.microsoft.com/power-platform/admin/unified-experience/tutorial-deploy-new-environment-with-erp-template)). `pac admin status` may not find the operation; check the environment in the Power Platform admin center instead. When it is ready, put its finance and operations URL into `.env.local` (`FNO_BASE_URL`) and download the matching metadata:

   ```powershell
   az login
   scripts\Get-UdeMetadata.ps1 -DataverseUrl https://<org>.crm.dynamics.com
   ```

   The script reads the environment's application version, downloads `PackagesLocalDirectory.zip` (about 4 GB) to `%LOCALAPPDATA%\Microsoft\Dynamics365\<ApplicationVersion>`, unblocks and extracts it ([Learn](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-install-config-tools#extract-system-metadata)), and prints the folder for `D365_REF_METADATA`. Add `-IncludeCrossReference` and `-IncludeVsix` for the IDE assets. The Power Platform Tools in Visual Studio (**Download Dynamics 365 FinOps assets**) do the same. Set the custom metadata folder to `src\xpp\Metadata`. A folder with another version number does not match; check the version again after every environment update.

   Every run checks that **all archive files** exist with their expected lengths; a nonempty directory is not enough. Interrupted extractions resume by replacing only missing or truncated files through temporary files. Complete and unrelated files are preserved. This checks completeness, not content hashes; `-Force` replaces same-length files too.

   To verify an existing extraction without network access or changes:

   ```powershell
   pwsh -NoProfile -File scripts\Expand-UdeMetadata.ps1 -ArchivePath "<download-folder>\PackagesLocalDirectory.zip" -DestinationPath "<download-folder>\PackagesLocalDirectory" -VerifyOnly
   ```

   Omit `-VerifyOnly` to repair an incomplete extraction from the local archive. A corrupt archive or incomplete verification fails explicitly. The prerequisite script's folder inventory is not an integrity check.
3. No third-party VS Code X++ extension is required ([ADR 0006](adr/0006-standalone-fno-studio-canvas.md)). Use the built-in Agents-window **Dynamics UDE Studio** (`.github/extensions/dynamics-ude-studio/`), `scripts\Invoke-XppBuildValidate.ps1`, and `pac package` (`compile` / `deploy` / `db-sync`) for day-to-day F&O and Power Platform development. Keep only the allowed MCP servers active (`microsoft-learn`, `github`, `copilot-studio` in `.mcp.json`/`.vscode/mcp.json`, plus the official Microsoft `dataverse` MCP server registered locally via `dv-connect`). Visual Studio with Power Platform Tools (or an optional third-party editor extension, with any bundled MCP server disabled via `MCP: List Servers`) is only needed if you want live AOS step-through breakpoints, raw editor-tab LSP, or visual SSRS RDL layout editing.
4. Copy `.env.example` to `.env.local` and fill it in (including `DATAVERSE_URL` and Power Platform settings). Never commit `.env.local`.
5. Install the upstream Microsoft Power Platform & Dataverse Copilot plugins and register the local Dataverse MCP server with `dv-connect` (see [Power Platform & Dataverse plugin setup](#power-platform--dataverse-plugin-setup) below).
6. Verify your local X++ build with `pwsh -NoProfile -File scripts\Invoke-XppBuildValidate.ps1` (or from the **Dynamics UDE Studio** *Build & Gates* tab) and deploy/sync to your UDE with `pac package compile`, `pac package deploy`, and `pac package db-sync`. `.rnrproj` and `.sln` files are not required for this workflow; if you optionally open the models in Visual Studio, let the IDE create them and never hand-write them.
7. Provision the intake site and story list: create a dedicated SharePoint site for intake (the test tenant used Graph `POST /sites`, see [security-review.md](security-review.md)), put its URL into `.env.local` (`SHAREPOINT_SITE_URL`), then run `copilot-studio\story-list\provision.ps1 -SiteUrl <url> -AccessToken <token>` (needs a token with permission to create lists).
8. Configure GitHub OIDC/FIC for automated Disposable UDE provisioning and teardown on `release/*` branches (see [Disposable UDE & GitHub OIDC/FIC setup](#disposable-ude--github-oidcfic-setup) below).
9. Configure Azure App Testing Playwright Workspaces for developer-triggered regression testing (see [Playwright Workspaces setup](#playwright-workspaces-setup) below).

## Dynamics UDE Studio (Agents window)

This workspace includes a standalone, on-demand Copilot Extension Canvas at `.github/extensions/dynamics-ude-studio/` (`canvasId: "dynamics-ude-studio"`, shared `instanceId: "ude-studio"`, starts on first use via `extension.json`) that unifies Dynamics 365 F&O X++ and Microsoft Power Platform visual tools in the same UDE, replacing the former third-party `MNazmi.xpp-vscode` prerequisite ([ADR 0006](adr/0006-standalone-fno-studio-canvas.md)) while preserving [ADR 0001](adr/0001-local-first-agents-fno-studio-editor-only.md)'s zero-third-party-X++-MCP rule:

- **AOT Explorer** (Model View & Classic View across `D365_CUSTOM_METADATA`, with visual Table, Form Layout, Data Entity / Virtual Table, Enum, EDT, and syntax-highlighted CoC/SysTest Class views, plus optional *"Open in VS Code"* jump when supported by the host).
- **Ref Metadata** (bounded read-only lookup over `D365_REF_METADATA` via `scripts/Get-XppMetadataView.ps1` and excluded `rg`).
- **Labels** (searchable custom label explorer with live AOT usage links).
- **Power Platform** (Power Platform Explorer across unpacked and live Dataverse solutions, highlighting `mserp_*` Virtual Tables, custom tables, visual Model-Driven App Form/View designers, SiteMaps, Environment Variables, least-privilege Security Roles, FetchXML query runner, and human-triggered PAC ALM operations).
- **Build & Gates** (one-click `scripts/Invoke-XppBuildValidate.ps1` and `scripts/Invoke-PowerPlatformValidateDeploy.ps1` execution with structured Pass/Fail reporting).

Ask Copilot to *"Open Dynamics UDE Studio"* (or invoke `open_canvas` with `canvasId: "dynamics-ude-studio"`, `instanceId: "ude-studio"`). Panel state persists per workspace under `<copilot-home>/extension-data/dynamics-ude-studio/`.

## Power Platform & Dataverse plugin setup

Power Platform and Dynamics 365 Customer Engagement customizations live alongside X++ in the same UDE under `src/power-platform/` as the unpacked solution `MyFactoryCore` (publisher `MyFactory`, prefix `myf`). Rather than vendoring skills, this factory uses the official MIT-licensed Microsoft plugin repositories:

1. Install both upstream Copilot plugins in VS Code / Copilot CLI following their repository instructions:
   - [`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills)
   - [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills)
2. Register the official Microsoft Dataverse MCP server locally against your active UDE's `DATAVERSE_URL` using `dv-connect` from `microsoft/Dataverse-skills`.
   - **Why `.mcp.json` and `.vscode/mcp.json` list only 3 servers**: those committed files intentionally keep only `microsoft-learn`, `github`, and `copilot-studio` so they remain valid JSON with zero tenant or environment URLs. `dv-connect` registers your user-local `dataverse` MCP server with your current UDE URL whenever you switch environments (such as a new Release's Disposable UDE).
3. Authenticate `pac` to the same UDE (`pac auth create --environment <DATAVERSE_URL>`), keep solutions unpacked in `src/power-platform/MyFactoryCore`, and run `pac solution check` before opening a pull request.

## Disposable UDE & GitHub OIDC/FIC setup

Per [ADR 0004](adr/0004-power-platform-releases-and-disposable-udes.md), GitHub Actions are enabled **only** for Disposable UDE provisioning (`provision-release-ude.yml`) and teardown (`teardown-release-ude.yml`) — never for X++ builds or Playwright runs.

1. Follow [Learn: Configure GitHub Actions with OIDC and federated identity credentials (FIC)](https://learn.microsoft.com/power-platform/alm/tutorials/github-actions-oidc-fic):
   - Create a Microsoft Entra app registration with federated credentials scoped to this GitHub repository (and protected GitHub Environment if configured). Do **not** create a client secret.
   - Register the app as a Power Platform management application (`pac admin application register`) so it can create, copy, configure runtime state, and delete Sandbox UDEs.
2. Set the non-committed GitHub Actions repository/environment variables (never commit IDs or URLs to git):
   - Tenant ID and Entra application (client) ID for OIDC login.
   - `BASE_ENVIRONMENT_ID` (optional): environment ID of your protected **Base environment** (a Unified Sandbox Environment containing strictly synthetic/demo data). Leave unset to use the `deploy-main` fallback mode.
3. **Provisioning (`provision-release-ude.yml`)**: triggered when a `release/<ReleaseId>` branch is created or via manual workflow dispatch.
   - **Primary mode (`copy-from-base`)**: creates a Sandbox UDE with developer tools (`pac admin create --type Sandbox --enable-dev-tools`), runs a Transactionless `FullCopy` from `BASE_ENVIRONMENT_ID` ([Learn: Copy an environment](https://learn.microsoft.com/power-platform/admin/copy-environment), [Learn: copy or restore scenarios](https://learn.microsoft.com/power-platform/admin/unified-experience/tutorial-copy-lifecycle-services-environment-unified-environment#different-copy-or-restore-scenarios)), and sets runtime state to `--runtime-state Enabled --background-operations Disabled`.
   - **Fallback mode (`deploy-main`)**: if `BASE_ENVIRONMENT_ID` is unset, creates a Sandbox UDE with `--enable-dev-tools` and deploys `main`'s Power Platform solution and X++ packages ([Learn: Finance and Operations pipelines](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-pipelines)).
4. **Post-copy developer steps**: once provisioning completes, update `.env.local` (`FNO_BASE_URL`, `DATAVERSE_URL`), run `scripts\Get-UdeMetadata.ps1` if the application version changed, reconnect `dv-connect` to the Disposable UDE's `DATAVERSE_URL`, and re-bind any Power Platform Connection References and environment variables before testing flows.
5. **Teardown (`teardown-release-ude.yml`)**: triggered automatically when the Release pull request merges (or manually by applying the `teardown-ude` label). The workflow enforces the `ude-rel-*` naming prefix and refuses to delete `BASE_ENVIRONMENT_ID`.

## Playwright Workspaces setup

Playwright regression tests are triggered locally by a developer (never in GitHub Actions CI) and execute on [Azure App Testing Playwright Workspaces](https://learn.microsoft.com/azure/app-testing/playwright-workspaces/overview-what-is-microsoft-playwright-workspaces) ([Learn: quickstart](https://learn.microsoft.com/azure/app-testing/playwright-workspaces/quickstart-run-end-to-end-tests)). Interactive form exploration uses VS Code's built-in integrated browser tools — do not install or enable `@playwright/mcp`.

1. Create a Playwright workspace in your target Azure region (for example, Switzerland North) with a linked Azure Storage account for test reporting.
2. Assign the **Storage Blob Data Contributor** RBAC role on the linked Azure Storage account to developers who run regression tests, so `@azure/playwright/reporter` can upload HTML reports, traces and screenshots with Microsoft Entra ID (no storage keys needed).
3. Add a Blob service CORS rule on the linked Azure Storage account allowing origin `https://trace.playwright.dev` (methods `GET`, `HEAD`, `OPTIONS`) so traces open directly in Playwright Trace Viewer from the Azure portal.
4. Add the workspace's regional endpoint URL to git-ignored `.env.local` as `PLAYWRIGHT_SERVICE_URL` (never commit it).
5. Sign in with `az login` (`DefaultAzureCredential` authenticates to both the workspace and linked storage) and capture the git-ignored F&O auth state (`FNO_STORAGE_STATE`) under `tests/playwright/.auth/`.
6. From `tests/playwright/`, run `npm run test:cloud:smoke` or `npm run test:cloud` and inspect the uploaded HTML reports, traces and screenshots in the Azure portal ([Learn: Azure Playwright SDK & reporter](https://learn.microsoft.com/javascript/api/overview/azure/playwright-readme?view=azure-node-latest)).
7. For interactive F&O exploration while authoring tests, open the signed-in F&O tab in VS Code's integrated browser and click **Share with Agent** ([VS Code documentation](https://code.visualstudio.com/docs/agents/run/browser-tools)). If Entra ID Conditional Access blocks cross-IP `FNO_STORAGE_STATE` replay on cloud browsers, switch to a dedicated test user with Azure Key Vault certificate authentication ([Learn: Power Platform Playwright CI/CD](https://learn.microsoft.com/power-platform/developer/playwright-samples/cicd)).

## GitHub Copilot cloud agents & VS Code steering (ADR 0005)

1. **Install the GitHub Pull Requests extension** (`GitHub.vscode-pull-request-github`, listed in `.vscode/extensions.json`) alongside `GitHub.copilot-chat` ([GitHub Docs: Using Copilot cloud agent in your IDE](https://docs.github.com/en/copilot/how-tos/copilot-in-your-ide/use-copilot-agents/use-cloud-agent-in-your-ide)).
2. **Enable Copilot cloud agent on the repository** (GitHub **Settings → Copilot → Coding agent**). The repository's `.github/workflows/copilot-setup-steps.yml` preinstalls Node 22, `tests/playwright` npm dependencies, Pester, and the Power Platform CLI (`pac`) on `ubuntu-latest`.
3. **Configure cloud MCP servers & firewall allowlist** (GitHub **Settings → Copilot → Coding agent**):
   - Add `microsoft-learn` to the repository MCP configuration (any secrets/variables referenced by MCP servers must live in the **`copilot`** GitHub environment and start with `COPILOT_MCP_`; see [GitHub Docs: Extend cloud agent with MCP](https://docs.github.com/copilot/how-tos/copilot-on-github/customize-copilot/customize-cloud-agent/extend-cloud-agent-with-mcp)):

     ```json
     {
       "mcpServers": {
         "microsoft-learn": {
           "type": "http",
           "url": "https://learn.microsoft.com/api/mcp",
           "tools": ["*"]
         }
       }
     }
     ```

   - Keep Copilot's integrated firewall enabled on `ubuntu-latest` and add `learn.microsoft.com`, `dynamics.com`, `powerplatform.com`, and `playwright.microsoft.com` to the custom allowlist (GitHub's firewall rejects `*.` wildcards; bare domains automatically include all subdomains) if cloud sessions call Microsoft services.
4. **Delegate and steer from VS Code:**
   - Open the **Agent Sessions** sidebar or Copilot Chat, choose **Cloud** (or click **Delegate to Cloud Agent**), and pick a cloud-capable custom agent (`power-platform-implementer`, `xpp-reviewer`, or `regression-test-author`). Keep `tdd-author` and `xpp-implementer` local in VS Code (`target: vscode`) while on `ubuntu-latest`.
   - Always target the Release branch `release/<ReleaseId>` (sub-PR into `release/<ReleaseId>`, never directly into `main`) so the Release's Disposable UDE stays active across parallel cloud sessions.
   - Monitor live session logs, send follow-up steering prompts or `@copilot` PR comments, or check out the PR branch locally from the VS Code sidebar.
5. **Optional upgrade to cloud X++ compilation (`xppc.exe`/`xppbp.exe`):** Register a self-hosted Windows 64-bit runner (Azure VM / Managed DevOps Pool / Dev Box) with `10.0.2790.127` `PackagesLocalDirectory` pre-extracted, switch `runs-on` in `.github/workflows/copilot-setup-steps.yml`, disable Copilot's integrated firewall in repo settings (enforcing egress controls via Azure VNet/NSG per [GitHub Docs](https://docs.github.com/copilot/how-tos/use-copilot-agents/coding-agent/customize-the-agent-environment)), and remove `target: vscode` from `xpp-implementer.agent.md`.

## Daily flow

1. Open the `tdd-request` issue (the spec flow creates it once a spec is approved, with **Target platform**: `F&O`, `Power Platform`, or `Both`) and group approved specs into a `[RELEASE] <ReleaseId>` issue using the `release` template.
2. Cut the `release/<ReleaseId>` branch from `main` so `provision-release-ude.yml` provisions the Release's Disposable UDE (`ude-rel-*`). Once ready, point `.env.local` (`FNO_BASE_URL`, `DATAVERSE_URL`) and `dv-connect` to the Disposable UDE.
3. Run the start command skill locally in VS Code: `start-tdd`, then `start-implementation` (covering `src/xpp/` and/or `src/power-platform/MyFactoryCore`), `start-review`, `start-regression-tests`.
4. To compile and run best-practice checks locally for X++ against the downloaded UDE metadata (main model and companion SysTest model, cleaning up temp output and `Resources\` automatically), run:

   ```powershell
   pwsh -NoProfile -File scripts\Invoke-XppBuildValidate.ps1
   ```

   Pass `-Incremental` for incremental `xppc` builds or `-SkipTestModel` to check only the main model. For Power Platform changes, pack/validate `src\power-platform\MyFactoryCore` with `pac solution pack` and `pac solution check`.
5. Run developer-triggered Playwright regression tests (`npm run test:cloud`) against the Disposable UDE, review the Release pull request against `xpp-quality-gates`, and merge. Merging automatically triggers `teardown-release-ude.yml` to delete the `ude-rel-*` Disposable UDE.

### Bounded X++ metadata discovery

Inspect standard elements in `D365_REF_METADATA` via bounded progressive disclosure (`Outline` → `Schema`/`Methods`/`Controls` → single `Method` body; 150-line / 12 KB cap) instead of reading large XML files directly (never full-file `view` or `view_range` > 150 lines; combine with two-tier excluded `rg` per `xpp-metadata-discovery`, and use an `explore` subagent ≤ 60-line fact sheet when a story spans 3+ large standard elements):

```powershell
pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Outline|Schema|Methods|Method|Controls|Extensions -Element <Name> [-Type <AxType>]
```

Run its synthetic Pester test suite (`scripts\tests\Get-XppMetadataView.Tests.ps1`) with:

```powershell
pwsh -NoProfile -Command '$result = Invoke-Pester -Script .\scripts\tests\Get-XppMetadataView.Tests.ps1 -PassThru; if ($result.FailedCount -gt 0) { exit 1 }'
```

## Intake agent

Use `create-intake-agent`, `sync-intake-agent` and `run-intake-evals`. Authoring goes through the `copilot-studio` MCP server (`manage_agents`, `manage_workflows`). Drafts are never published without a human.

Connections are created with the MCP server's connection setup where it supports them (Microsoft Learn Docs MCP Server, GitHub, Work IQ SharePoint, agent node) ([Learn](https://learn.microsoft.com/microsoft-copilot-studio/agents-experience/copilot-studio-mcp#use-connector-connections)). The agent and both flows read and write the `Stories` list through Work IQ SharePoint, so no classic SharePoint connector connection is needed. A `use_platform_setup` result does not mean a connection was created; do not automate the portal or collect credentials to bypass it.

After any change to the agent, check the list state independently (for example with a Graph read): a preview turn can report a final answer that is only interim narration.

## Flows

Two cloud flows run beside the agent: the [spec flow](../copilot-studio/spec-flow/flow-design.md) and the [status sync](../copilot-studio/status-sync/flow-design.md). Their definitions are `definition.template.json` in each folder.

To rebuild a flow:

1. Copy the template and fill the placeholders in its `Config` action: `<SITE_ID>` (the Graph site id of the intake site), `<LIST_ID>` (the `Stories` list id), `<GITHUB_OWNER>`, `<GITHUB_REPO>`. Optionally add names to the spec flow's `nameBlocklist`. Keep the filled copy out of the repository.
2. Create the draft with the `copilot-studio` MCP server (`manage_workflows`). Bind these connection keys: `shared_workiqsharepoint` and `shared_github` (both flows) and `shared_agentnode` (spec flow). Bind the agent node through a connection reference (`connectionReferenceLogicalName`); an embedded connection failed to publish. Later changes use `update` with the current revision.
3. Test on a copy with a Manual trigger and a synthetic story (`US-9xxx`). Spec flow: `Submitted` → `Spec ready`; set `Spec approved` → `[TDD]` issue with the `tdd-request` label and `TDD requested`; a second run must not create a second issue. Status sync: open and merge `tdd/<StoryId>` and `impl/<StoryId>` pull requests against a temporary base branch, never `main`, and check each status.
4. Delete the copy, the synthetic list item, issue and branches. Pull requests cannot be deleted; that is why they target a temporary branch.
5. Publish or enable only with the developer's approval. Both run every 15 minutes, and the spec flow's agent node consumes Copilot Credits for each `Submitted` story ([Learn](https://learn.microsoft.com/microsoft-copilot-studio/workflows-experience/agent-node-workflow)).

The flows run with the connection owner's credentials. A run fails, instead of skipping items, when the list read returns a next-page cursor.

## Troubleshooting

- Compile fails: rerun `xppc` with `-writeAsts` off and read the first error; fix the root cause, do not suppress.
- Skill not found: check the folder name equals the `name` in `SKILL.md`.

## Metadata extraction regression tests

The focused Pester tests use synthetic ZIP files, with no network calls or reference-metadata changes:

```powershell
pwsh -NoProfile -Command '$result = Invoke-Pester -Script .\scripts\tests\Expand-UdeMetadata.Tests.ps1 -PassThru; if ($result.FailedCount -gt 0) { exit 1 }'
```
