# Step-by-Step Setup & Operating Guide

This guide walks you through **everything you need to install (and where)**, **how to configure this repository for your organization**, and **how to operate the factory day-to-day** for **Dynamics 365 Finance & Operations (X++)** and **Microsoft Power Platform / Dataverse** inside the same **Unified Developer Environment (UDE)**.

> **Terminology note:** Throughout this repository, **TDD** always means **Technical Design Document** (never test-driven development). See [GLOSSARY.md](../GLOSSARY.md) for all factory terms.

---

## Table of Contents

1. [Part 1 — Prerequisites: What to Install and Where](#part-1--prerequisites-what-to-install-and-where)
2. [Part 2 — Customize This Template for Your Organization (5 Minutes)](#part-2--customize-this-template-for-your-organization-5-minutes)
3. [Part 3 — Local Developer Machine Setup](#part-3--local-developer-machine-setup)
4. [Part 4 — Optional Cloud & Automation Setup](#part-4--optional-cloud--automation-setup)
   - [4A. Copilot Studio Intake Agent (GitHub-Native, Zero SharePoint, Zero Polling)](#4a-copilot-studio-intake-agent-github-native-zero-sharepoint-zero-polling--adr-0008)
   - [4B. Automated Disposable UDEs via GitHub Actions (Secretless OIDC/FIC)](#4b-automated-disposable-udes-via-github-actions-secretless-oidcfic)
   - [4C. GitHub Copilot Cloud Coding Agents + VS Code Steering](#4c-github-copilot-cloud-coding-agents--vs-code-steering)
   - [4D. Azure App Testing Playwright Workspaces](#4d-azure-app-testing-playwright-workspaces)
5. [Part 5 — How to Handle the Repository Day-to-Day](#part-5--how-to-handle-the-repository-day-to-day)
6. [Part 6 — Hard Rules, Security Boundaries & Troubleshooting](#part-6--hard-rules-security-boundaries--troubleshooting)

---

## Part 1 — Prerequisites: What to Install and Where

### 1.1 Local Developer Machine — All Users (Power Platform / CE & Full Stack)

| Component | Version / Source | Required? | Purpose |
| :--- | :--- | :--- | :--- |
| **Visual Studio Code** | `1.101+` | **Required** | Primary IDE and Copilot Agents window (hosts **Dynamics UDE Studio**). |
| **GitHub Copilot + Copilot Chat** | VS Code extension (`GitHub.copilot-chat`) + active GitHub Copilot license | **Required** | Runs the custom agents, skills, MCP servers, and **Dynamics UDE Studio**. |
| **GitHub Pull Requests** | VS Code extension (`GitHub.vscode-pull-request-github`) | Recommended | Monitor and steer GitHub Copilot Cloud Agent sessions from VS Code. |
| **Git** | `2.45+` | **Required** | Version control, worktrees, and one-commit-per-element workflow. |
| **PowerShell 7 (`pwsh`)** | `7.4+` | **Required** | Runs setup, metadata discovery, build, and validation scripts (`scripts\*.ps1`). |
| **Pester** | PowerShell module `5.x` (`Install-Module Pester -Scope CurrentUser`) | Recommended | Runs local script unit tests (`Invoke-Pester -Path .\scripts`). |
| **ripgrep (`rg`)** | `14+` (`winget install BurntSushi.ripgrep.MSVC`) | **Required** | Bounded progressive-disclosure metadata search across X++ and solution files. |
| **GitHub CLI (`gh`)** | `2.50+` (`winget install GitHub.cli`) | **Required** | Creating/reading issues, bootstrapping labels, Releases, and PRs (`gh auth login`). |
| **Azure CLI (`az`)** | Latest (`winget install Microsoft.AzureCLI`) | **Required** | Entra ID authentication for `Get-UdeMetadata.ps1`, Dynamics UDE Studio live OData/FetchXML/Debugger, and Playwright Workspaces (`az login`). |
| **.NET SDK** | `.NET 8+` (`winget install Microsoft.DotNet.SDK.8`) | **Required for `pac` / `.cdsproj`** | Needed to install `pac` as a global tool and build `.cdsproj` / C# Dataverse plug-ins. |
| **Power Platform CLI (`pac`)** | Latest (`dotnet tool install --global Microsoft.PowerApps.CLI.Tool`) | **Required** | Environment administration, `pac package compile/deploy/db-sync`, `pac solution pack/unpack/import/check`, and `pac tool xpp install`. |
| **Node.js** | `22.18+` LTS (`winget install OpenJS.NodeJS.LTS`) | **Required** | Runs `@microsoft/copilot-studio-mcp`, **Dynamics UDE Studio**, and Playwright TypeScript tests. |
| **Upstream Microsoft Copilot Plugins** | [`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) (`--include-dataverse` installs [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills)) | **Required for Power Platform** | Official Microsoft skills and MCP tools (`dv-connect`, `flowagent`, `canvas-authoring`) for Dataverse, Model-Driven Apps, Power Automate, Canvas Apps, Power Pages, and PCF. |

### 1.2 Additional Local Prerequisites — F&O X++ Only (`-Profile All`)

*(Skipped automatically when running `scripts\Test-Prerequisites.ps1 -Profile PowerPlatformOnly` for Power Platform / CE-only work.)*

| Component | Version / Source | Required? | Purpose |
| :--- | :--- | :--- | :--- |
| **Windows 10/11 (64-bit)** | Current | **Required (F&O)** | Runs Microsoft's native `xppc.exe` / `xppbp.exe` X++ compiler and SQL LocalDB. |
| **SQL Server Express LocalDB** | `MSSQLLocalDB` | **Required (F&O)** | Used locally by `xppc` / `xppbp` during X++ compilation and best-practice checks. |
| **Free Disk Space** | `>= 16 GB` | **Required (F&O)** | Downloaded & extracted UDE `PackagesLocalDirectory` (~4 GB zip + ~10 GB extracted). |
| **C# Dev Kit / C#** | VS Code extension (`ms-dotnettools.csharp`) | Optional (Debugging) | Required only if you attach F5 remote X++ breakpoints to your UDE via `.vscode/launch.json`. |

> **What you do NOT need to install:**
> - **No third-party VS Code X++ extension** (such as `MNazmi.xpp-vscode`) — replaced by the built-in Agents-window **Dynamics UDE Studio** (`.github/extensions/dynamics-ude-studio/`), `scripts\Invoke-XppBuildValidate.ps1`, and `pac package` ([ADR 0006](adr/0006-standalone-fno-studio-canvas.md)).
> - **No `@playwright/mcp`** — interactive F&O and Power Apps UI exploration uses VS Code's built-in integrated browser tools ([ADR 0002](adr/0002-playwright-workspaces-and-vscode-browser.md)).
> - **Visual Studio 2022** is **optional** (only needed if you want visual SSRS RDL report layout editing or Visual Studio Test Explorer).

### 1.3 Cloud Services, Environments & Licenses

| Platform / Service | What Gets Configured There | Required or Optional? |
| :--- | :--- | :--- |
| **Power Platform / Dynamics 365 Tenant** | For **F&O / cross-platform**: at least one **Sandbox-type Unified Developer Environment (UDE)** (`D365_FinOps_Finance`, `--enable-dev-tools`; Trial UDEs do not work). For **Power Platform-only**: a `DataverseSandbox` or `PowerPlatformDeveloper` environment. Optionally a protected **Base environment** for copying Disposable UDEs. | **Required** (at least 1 dev environment) |
| **GitHub Repository & Copilot License** | Your repository created from this template, active **GitHub Copilot** license, canonical workflow labels (bootstrapped via `Initialize-FactoryIdentity.ps1 -SyncGitHubLabels`), plus optional GitHub Environment `power-platform-ude` (OIDC Disposable UDEs) and `copilot` (Cloud Coding Agents). | **Required** (Actions / Cloud Agents optional) |
| **Microsoft Copilot Studio** | GitHub-native **`Story Intake`** agent (`copilot-studio/intake-agent/`) and any custom business agents under `src/power-platform/agents/`, authored via `@microsoft/copilot-studio-mcp` (zero SharePoint lists, zero polling flows — [ADR 0008](adr/0008-github-native-intake-and-zero-polling.md)). | Optional (you can also open `[TDD]` GitHub issues directly) |
| **Microsoft Azure** | **Azure App Testing Playwright Workspace** + Entra-only linked Azure Storage account (for cloud regression test runs and HTML/trace reporting). | Optional (only needed for cloud Playwright regression runs) |

### 1.4 Official Microsoft MCP Server Policy

Only official Microsoft / GitHub MCP servers are permitted (see [docs/mcp-catalog.md](mcp-catalog.md)):

1. **Committed in `.mcp.json` & `.vscode/mcp.json`:** `microsoft-learn`, `github`, and `copilot-studio`.
2. **Registered locally per developer machine (never committed with tenant URLs):**
   - `dataverse` (registered against local `DATAVERSE_URL` via `dv-connect` from `microsoft/Dataverse-skills`)
   - `flowagent` & `canvas-authoring` (provided by `microsoft/power-platform-skills`)
   - Optional **Dynamics 365 ERP MCP** (for live verification of custom `[McpAiDescriptionProviderAttribute]` providers and `AxSkills`)
   - Optional **Work IQ MCP plugin** (`microsoft/work-iq`, opt-in read-only Teams/email context during `/start-tdd`)

---

## Part 2 — Customize This Template for Your Organization (Greenfield or Brownfield — 5 Minutes)

### Recommended: Run `/configure-factory` in VS Code Copilot Chat

Run **`/configure-factory`** once per repository (re-runnable anytime your team changes strategy). It runs the read-only `scripts\Get-FactoryRepoInventory.ps1` scanner first and walks you through:

1. **Greenfield vs. Brownfield detection:**
   - **Greenfield:** Renames `MyFactory` / `MyFactoryCore` / `myf` / `ude-rel-` placeholders, scaffolds X++ models, and bootstraps all 9 GitHub workflow labels.
   - **Brownfield (non-destructive):** Discovers your existing X++ `Metadata/` models, `.rnrproj`/`.sln` files, and unpacked Dataverse solutions (supporting both `<Sol>/src/Other/Solution.xml` and `<Sol>/Other/Solution.xml`) and points `factory.config.yaml`, `.erp/xpp.json`, scripts, and **Dynamics UDE Studio** directly at your existing folders without moving or rewriting code.
2. **Branching & environment strategy preset:**
   - `release-branches` *(default)* — `main` + `release/<ReleaseId>` **Release UDE**s + optional **Story UDE**s (`release/<ReleaseId>/<slug>` or `provision-ude` / `provision-pp-ude` PR labels) + cascade teardown.
   - `trunk-based` — short-lived `feat/*` / `fix/*` PRs into `main` with opt-in `provision-ude` / `provision-pp-ude` PR labels.
   - `gitflow` — `main` + `develop` integration branch + `feat/*` → `develop` + `release/*` → `main`.
   - `shared-dev` — keep existing long-lived Dev/UAT/Prod sandboxes and disable automated disposable UDE workflows.
3. **Target stack & optional modules:** `both` | `power-platform` | `fno`, Disposable UDE & Story UDE policies, Copilot Studio `Story Intake`, Azure Playwright Workspaces, GitHub Cloud Coding Agents, and `.github/CODEOWNERS`.

### Manual CLI Alternative (Greenfield Quick Start)

1. **Create your repository** from this template (click **Use this template** on GitHub, or via `gh`) and clone it locally:

   ```powershell
   gh repo create <your-org>/<your-repo> --template hojurgen/dynamics-ude-agentic-factory --private
   git clone https://github.com/<your-org>/<your-repo>.git
   cd <your-repo>
   ```

2. **Run the one-command identity & GitHub label bootstrapper** (renames `MyFactoryCore`, updates tokens across `factory.config.yaml` and solution/test files, scaffolds your extension-only X++ custom + SysTest model descriptors and `.erp/xpp.json`, and creates all 9 canonical GitHub workflow labels via `gh label create --force`):

   ```powershell
   pwsh -NoProfile -File scripts\Initialize-FactoryIdentity.ps1 `
     -FactoryName ContosoFactory `
     -Prefix cnt `
     -DisposablePrefix cnt-rel- `
     -SyncGitHubLabels
   ```

   *(Optional: add customer/vendor blocklist terms under `sanitization.name_blocklist` in [factory.config.yaml](../factory.config.yaml).)*

3. **Update [.github/CODEOWNERS](../.github/CODEOWNERS)** with your team's GitHub reviewer group (e.g. `* @your-org/dynamics-reviewers`) and enable a branch protection ruleset on `main` (require pull requests, block direct pushes and force-pushes).

---

## Part 3 — Local Developer Machine Setup

Follow these steps once on each developer workstation (or simply run **`/setup-workspace`** in VS Code Copilot Chat to walk through them interactively).

### Step 1: Verify Local Prerequisites

```powershell
# Full stack (F&O X++ + Power Platform)
pwsh -NoProfile -File scripts\Test-Prerequisites.ps1

# Or Power Platform / Dynamics 365 CE only (skips SQL LocalDB, 16 GB disk & F&O metadata checks)
pwsh -NoProfile -File scripts\Test-Prerequisites.ps1 -Profile PowerPlatformOnly
```

Fix any item marked `Fail` (install missing CLIs, Node 22.18+, or SQL LocalDB for F&O) and re-run until every check passes.

### Step 2: Sign In to CLIs

```powershell
gh auth login
az login --tenant <your-entra-tenant-id>
pac auth create --environment https://<your-ude>.crm.dynamics.com
```

### Step 3: Create (or Connect to) a Sandbox UDE

If you do not already have a Sandbox-type UDE (Trial environments do **not** work for developer tooling), provision one:

```powershell
pac admin create `
  --name "<your-ude-name>" `
  --domain "<your-ude-domain>" `
  --type Sandbox `
  --templates "D365_FinOps_Finance" `
  --macro-region <region> `
  --enable-dev-tools `
  --enable-demo-data `
  --async
```

Wait until the environment shows **Ready** in the Power Platform Admin Center ([Microsoft Learn: Unified Developer Experience inner loop](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-innerloop)).

### Step 4: Download & Extract Matching Reference Metadata

```powershell
pwsh -NoProfile -File scripts\Get-UdeMetadata.ps1 -DataverseUrl https://<your-ude>.crm.dynamics.com
```

Add `-IncludeVsix` if you also want Microsoft's `Microsoft.Dynamics.AX.DebuggerProxy.exe` for VS Code F5 UDE remote X++ debugging.

Then register the extracted `PackagesLocalDirectory` for `pac package` commands:

```powershell
pac tool xpp install
```

Verify extraction integrity anytime without network access:

```powershell
pwsh -NoProfile -File scripts\Expand-UdeMetadata.ps1 `
  -ArchivePath "$env:LOCALAPPDATA\Microsoft\Dynamics365\<AppVersion>\PackagesLocalDirectory.zip" `
  -DestinationPath "$env:LOCALAPPDATA\Microsoft\Dynamics365\<AppVersion>\PackagesLocalDirectory" `
  -VerifyOnly
```

### Step 5: Configure Local `.env.local` (Git-Ignored)

Either run `/setup-workspace` in VS Code Copilot Chat (interactive guided wizard), or copy `.env.example` → `.env.local` and fill in your local machine values:

```powershell
Copy-Item .env.example .env.local
```

Key fields in `.env.local` (never committed):
- `D365_REF_METADATA` — extracted `%LOCALAPPDATA%\Microsoft\Dynamics365\<AppVersion>\PackagesLocalDirectory`
- `D365_CUSTOM_METADATA` — `<repo-root>\src\xpp\Metadata`
- `D365_PACKAGE`, `D365_MODEL`, `D365_PREFIX`, `D365_LABEL_FILE` — your custom X++ model identity
- `DATAVERSE_URL` — `https://<your-ude>.crm.dynamics.com`
- `FNO_BASE_URL` — `https://<your-ude>.operations.dynamics.com`
- `PP_PUBLISHER`, `PP_PREFIX`, `PP_SOLUTION` — matching `factory.config.yaml`

### Step 6: Bootstrap Your First Custom X++ Model (Extension-Only)

This starter repository intentionally contains **zero demo X++ code**. To scaffold your clean custom package/model and companion SysTest model without hand-writing `.rnrproj` or `.sln` files:

1. In VS Code Copilot Chat, invoke the `xpp-model-creation` skill (e.g. *"Use xpp-model-creation to create my custom model `<YourPackage>` and companion test model `<YourPackage>Test` with prefix `<YOURPREFIX>`"*).
2. Add your model names to `.erp/xpp.json`:
   ```json
   {
     "models": ["<YourPackage>", "<YourPackage>Test"],
     "sourceRoot": "./src/xpp/Metadata"
   }
   ```
3. Verify compilation and best-practice checks cleanly:
   ```powershell
   pwsh -NoProfile -File scripts\Invoke-XppBuildValidate.ps1
   ```

### Step 7: Install Upstream Microsoft Power Platform Plugins & Local Dataverse MCP

1. Install both official Microsoft Copilot plugins ([`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) + [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills)) with one command:
   ```powershell
   iwr https://raw.githubusercontent.com/microsoft/power-platform-skills/main/scripts/install.js -OutFile install.js; node install.js --include-dataverse; del install.js
   ```
2. Register the official Microsoft Dataverse MCP server locally against your `DATAVERSE_URL` using `dv-connect` from `microsoft/Dataverse-skills`.
3. *(Optional)* Install the official Microsoft **Work IQ plugin** in GitHub Copilot CLI (`/plugin marketplace add microsoft/work-iq` → `/plugin install workiq@work-iq`; see [docs/mcp-catalog.md](mcp-catalog.md)) so `/start-tdd` (`tdd-author`) can perform opt-in, read-only lookups of Teams meeting transcripts, chats, and emails to capture post-intake stakeholder clarifications and propose sanitized **Spec amendments** (never committed to `.mcp.json`).
4. Verify Power Platform solution hygiene and packing locally:
   ```powershell
   pwsh -NoProfile -File scripts\Invoke-PowerPlatformValidateDeploy.ps1
   ```
5. Run the local PowerShell Pester suite to confirm everything works out of the box:
   ```powershell
   Invoke-Pester -Path .\scripts
   ```

### Step 8: Open **Dynamics UDE Studio**

Open the repository in VS Code's Agents window and ask Copilot:
> **"Open Dynamics UDE Studio"**

You immediately get the unified standalone workbench:
- **Workflow Cockpit** (Morning Doctor 6-point health check, paginated Git Graph, open GitHub issues/PRs, smart Next Action)
- **AOT Explorer** (your custom models + all 170+ read-only standard Microsoft reference models, Model/Classic views, per-EDT-type icons, visual F&O Form/Table/Data Entity previews, CoC Where-Used, `AxSkills` Business Skills & AI Descriptions)
- **Reference Metadata** (bounded progressive-disclosure inspector via `Get-XppMetadataView.ps1`)
- **Labels** (live searchable label editor & usage tracker)
- **Live Data Browser** (live F&O OData + Dataverse Web API via Entra ID)
- **X++ UDE Remote Debugger** (clickable breakpoints + UDE DAP tunnel check + F5 attach via `.vscode/launch.json`)
- **Power Platform Studio** (**MDA Designer & ERD** with white UCI Form Preview, **Flows (Cloud & Agent)** with unpacked solution source, live drift & visual Trigger → Action step graph, **Copilot Studio Agents**, **Metadata Browser**, **FetchXML / SQL Studio**, **Live Explorer**, **Cloud Flow Runs**, **Security Role Matrix**, **Env Vars & Connections**, and human-confirmed **Solution ALM**)
- **Build & Gates** (one-click X++ compile/BP + Power Platform hygiene/pack + human-confirmed UDE deploy & Full DB sync)

---

## Part 4 — Optional Cloud & Automation Setup

You can adopt the factory locally with just Parts 1–3, and layer on any of the following optional capabilities when ready.

### 4A. Copilot Studio Intake Agent (GitHub-Native, Zero SharePoint, Zero Polling — ADR 0008)

1. Connect the `shared_github` connector in your Copilot Studio environment (`pac` / Copilot Studio UI or `copilot_studio_prepare_connection`).
2. In VS Code Copilot Chat (with the `copilot-studio` MCP server authenticated), run `/create-intake-agent` to create the draft **Story Intake** agent from `copilot-studio/intake-agent/` (`Microsoft Learn Docs MCP` + `shared_github` `GetIssues` / `CreateIssue` / `UpdateIssueNum`).
3. Run `/run-intake-evals` to evaluate against synthetic test cases, preview in Copilot Studio, and manually publish when satisfied.
4. Business users submit ideas in M365 Copilot / Teams → `Story Intake` creates a sanitized `[TDD]` GitHub issue with label **`spec-in-review`** → Product Owner approves by swapping the label to **`tdd-request`**. *(No SharePoint site and zero 15-minute polling flows needed!)*

### 4B. Automated Disposable UDEs via GitHub Actions (Secretless OIDC/FIC)

Per [ADR 0004](adr/0004-power-platform-releases-and-disposable-udes.md), GitHub Actions are strictly scoped to Disposable UDE lifecycle (`provision-release-ude.yml`, `teardown-release-ude.yml`), cloud-agent setup (`copilot-setup-steps.yml`), and issue labeling (`label-tdd-request.yml`).

1. Follow [Microsoft Learn: GitHub Actions with OIDC/FIC for Power Platform](https://learn.microsoft.com/power-platform/alm/tutorials/github-actions-oidc-fic):
   - Create an Entra ID App Registration (no client secret!) with a Federated Identity Credential scoped to `repo:<your-org>/<your-repo>:environment:power-platform-ude`.
   - Register it as a Power Platform management application: `pac admin application register --application-id <app-id>`.
2. In GitHub **Settings → Environments**, create environment `power-platform-ude` and set repository/environment variables (never commit these!):
   - `PP_TENANT_ID` — your Entra tenant ID
   - `PP_APP_ID` — your OIDC Entra App Registration client ID
   - `PP_MACRO_REGION` (or `PP_REGION` on older `pac` builds) — e.g. `eu-efta`, `unitedstates`
   - `PP_FNO_TEMPLATE` — `D365_FinOps_Finance`
   - `PP_UDE_PREFIX` — must match `factory.config.yaml` (e.g. `ude-rel-`)
   - `BASE_ENVIRONMENT_ID` *(optional)* — protected golden Unified Sandbox Environment ID for Transactionless `FullCopy` (if omitted, workflows fall back to fresh creation + deploy from `main`).

### 4C. GitHub Copilot Cloud Coding Agents + VS Code Steering

Per [ADR 0005](adr/0005-github-cloud-agents-and-vscode-steering.md), `tdd-author` and `xpp-implementer` stay local in VS Code (`target: vscode`), while `power-platform-implementer`, `xpp-reviewer`, and `regression-test-author` work both locally and as delegated GitHub Cloud Agent sessions:

1. Enable Copilot coding agent in GitHub **Settings → Copilot → Coding agent**.
2. Create GitHub environment `copilot` and configure the `microsoft-learn` MCP server JSON (see [docs/runbook.md](runbook.md#github-copilot-cloud-agents--vs-code-steering-adr-0005)).
3. Always target `release/<ReleaseId>` (never `main` directly) when delegating cloud agent tasks for a Release.

### 4D. Azure App Testing Playwright Workspaces

Per [ADR 0002](adr/0002-playwright-workspaces-and-vscode-browser.md), Playwright regression tests are developer-triggered locally and execute on cloud browsers:

1. Create an **Azure App Testing Playwright Workspace** linked to an Entra-only Azure Storage account (`allowSharedKeyAccess: false`, `allowBlobPublicAccess: false`).
2. Assign **Storage Blob Data Contributor** RBAC to developers running tests and add Blob CORS for `https://trace.playwright.dev` (`GET`, `HEAD`, `OPTIONS`).
3. Put `PLAYWRIGHT_SERVICE_URL` and `FNO_STORAGE_STATE` into `.env.local`.
4. Install and run from `tests\playwright\`:
   ```powershell
   cd tests\playwright
   npm ci
   npm run typecheck
   npm run test:cloud:smoke
   ```

---

## Part 5 — How to Handle the Repository Day-to-Day

Every change moves through **explicit human-gated stages** — nothing starts unattended.

### End-to-End Story Lifecycle

| Stage | Who / Command | Branch | Output & Human Gate |
| :--- | :--- | :--- | :--- |
| **1. Intake & Spec** | Business user talks to Copilot Studio `Story Intake` agent (or opens a `tdd-request` issue directly) | — | Sanitized spec written to the `[TDD] <StoryId>` GitHub issue (`Target platform`: `F&O`, `Power Platform`, or `Both`). **Gate:** Human approves spec. |
| **2. Technical Design (TDD)** | Developer runs `/start-tdd` locally in VS Code (`tdd-author` agent via interactive `grill-with-docs`) | *(Issue-hosted; optional `adr/<StoryId>` PR only if Glossary/ADR changed)* | Lean unified TDD posted directly on the `[TDD] <StoryId>` GitHub issue + label `tdd-in-review` (keeps `main` strictly evergreen: **Code, Tests, Glossaries & ADRs only**, per [ADR 0007](adr/0007-issue-hosted-tdds-and-evergreen-main.md)). **Gate:** Human applies `tdd-approved` label on the issue. |
| **3. Release & Disposable UDE** | Developer runs `/create-release` | `release/<ReleaseId>` | GitHub `[RELEASE] <ReleaseId>` issue + `release/<ReleaseId>` branch → `provision-release-ude.yml` provisions a dedicated Disposable UDE. |
| **4. Implementation** | Developer runs `/start-implementation` (`xpp-implementer` locally; `power-platform-implementer` locally or via GitHub Cloud Agent into `release/<ReleaseId>`) | `release/<ReleaseId>` (or sub-branch per story) | **One git commit per logical X++ element or Power Platform component**, compiled/validated after each (`Invoke-XppBuildValidate.ps1`, `Invoke-PowerPlatformValidateDeploy.ps1`). Inspect visually in **Dynamics UDE Studio**. |
| **5. Deploy & Sync to UDE** | Developer deploys from **Dynamics UDE Studio** (*Build & Gates*) or CLI (`pac package compile/deploy/db-sync` + `Invoke-PowerPlatformValidateDeploy.ps1 -Deploy`) | `release/<ReleaseId>` | Live F&O X++ + Power Platform solution running side by side in the Disposable UDE (including live `mserp_*` Virtual Tables if applicable). |
| **6. Automated Quality Review** | Developer runs `/start-review` (`xpp-reviewer`, read-only — local or Cloud Agent) | PR targeting `main` | Structured quality-gate report covering extension-only compliance, security, labels, performance, environment portability, and tests. |
| **7. UI Regression Tests** | Developer runs `/start-regression-tests` (`regression-test-author` — local or Cloud Agent) and executes `npm run test:cloud` | PR targeting `release/<ReleaseId>` or `main` | Playwright specs under `tests/playwright/specs/<StoryId>.spec.ts`; HTML report, traces, and screenshots uploaded to Azure Playwright Workspaces. |
| **8. Merge & Auto-Teardown** | Human approves & merges the Release PR to `main` | `main` | Merging `release/<ReleaseId>` automatically runs `teardown-release-ude.yml` to delete the Disposable UDE (strictly guarded by `ude-rel-*` prefix and protected `BASE_ENVIRONMENT_ID`). |

### Branch & Commit Conventions

- **Branch naming:**
  - Optional evergreen Glossary / Domain ADR update: `adr/<StoryId>` (e.g. `adr/US-0042` — only when durable domain terms or an ADR are added; TDDs live on `[TDD] <StoryId>` GitHub issues)
  - Release implementation: `release/<ReleaseId>` (e.g. `release/R-2026-01` → provisions the parent **Release UDE**)
  - Parallel isolated **Story UDE** sub-branch: `release/<ReleaseId>/<slug>` (e.g. `release/R-2026-01/US-0010` or `release/R-2026-01/pp-US-0012` for a ~60s `DataverseSandbox`), or opt in on any `feat/*` PR targeting `release/<ReleaseId>` by applying label `provision-ude` / `provision-pp-ude`. Story UDEs copy from the **Base environment**, tear down automatically when their sub-PR merges into `release/<ReleaseId>`, and are cascade-swept when `release/<ReleaseId>` merges into `main`.
- **Commit discipline:**
  - One logical X++ element or Power Platform component per commit.
  - Reference the `StoryId` (e.g. `feat(xpp): add MYFHoldReason EDT (US-0042)`).
  - Never commit `.env.local`, `.auth/` files, compiled `XppMetadata/`, `bin/` artifacts, `.rnrproj`/`.sln` files, or packed `.zip` solution archives.

---

## Part 6 — Hard Rules, Security Boundaries & Troubleshooting

### Non-Negotiable Repository Rules (from [AGENTS.md](../AGENTS.md))

1. **Zero secrets or tenant data in git:** No tenant/environment GUIDs, subscription IDs, environment URLs, tokens, or customer names anywhere in tracked files. All test data is synthetic.
2. **Extension-only X++:** Chain of Command (`[ExtensionOf(...)]`, class & XML filename ending in `_Extension`), event handlers, and extension metadata only. Never modify `D365_REF_METADATA`.
3. **Bounded metadata discovery:** Always inspect reference metadata via `scripts\Get-XppMetadataView.ps1` and excluded `rg` (≤ 150 lines per read). Never read whole standard XML files.
4. **No CI X++ builds or automatic Playwright CI:** GitHub Actions are strictly limited to Disposable UDE lifecycle, cloud-agent sandbox setup, and issue labeling.
5. **Rework circuit-breaker:** If an agent task fails after 1 rework cycle, stop and mark it `blocked` for human triage.
6. **Human-confirmed writes in Dynamics UDE Studio:** Live UDE deployments, Full DB Syncs, Virtual Table refreshes, `pac solution` exports/imports, and in-canvas file edits are strictly human-UI actions with explicit confirmation — never agent-callable actions.

### Common Troubleshooting

| Symptom | Cause & Fix |
| :--- | :--- |
| `xppc` fails or writes into `PackagesLocalDirectory` | Verify `D365_CUSTOM_METADATA` in `.env.local` points to `<repo>\src\xpp\Metadata` and is strictly outside `D365_REF_METADATA`. Always run via `scripts\Invoke-XppBuildValidate.ps1`. |
| `pac package deploy --db-sync Module` throws `System.FormatException` | Known preview CLI quirk; deploy with `--db-sync None` and run `pac package db-sync --db-sync Full` afterward. |
| **Dynamics UDE Studio** shows `Ref Metadata: Disconnected` | Check `D365_REF_METADATA` in `.env.local` points to an extracted `PackagesLocalDirectory` folder matching your UDE's application version. |
| **Live Explorer / FetchXML / OData** returns auth error | Run `az login` in a terminal so `az account get-access-token` can mint an Entra ID token for `DATAVERSE_URL` / `FNO_BASE_URL`. |
| **UDE Remote Debugger** returns HTTP `401` | Ensure `DATAVERSE_URL` is set in `.env.local` (the UDE remote debugger WebSocket authenticates with the Dataverse token, not the F&O URL token) and `Microsoft.Dynamics.FinOps.ToolsVS2022.vsix` was downloaded via `Get-UdeMetadata.ps1 -IncludeVsix`. |
| `pac solution pack` fails on hygiene check | Remove any hardcoded `.dynamics.com` URLs, non-zero environment/connection GUIDs, or secrets from `src\power-platform\solutions\`, and use Environment Variables + Connection References instead. |

---

### Further Reading

- [docs/architecture.md](architecture.md) — System architecture & component boundaries
- [docs/mcp-catalog.md](mcp-catalog.md) — Official Microsoft Dynamics 365 & Power Platform MCP Catalog (Dev-Loop vs. Business-Runtime MCPs)
- [docs/runbook.md](runbook.md) — Detailed operational commands & setup reference
- [docs/security-review.md](security-review.md) — Threat model & security controls
- [docs/data-boundary.md](data-boundary.md) — Data classification & sanitization rules
- [docs/adr/](adr) — All Architecture Decision Records (`0001`–`0008`)
