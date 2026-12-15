---
name: power-platform-patterns
description: Factory conventions for Power Platform and Dataverse customizations under src/power-platform/ - upstream Microsoft skills, solution layout, publisher/prefix, Environment Variables, Connection References, and F&O cross-platform integration on the same UDE.
---
# Power Platform patterns

Thin factory convention layer on top of the official upstream Microsoft skill plugins. Do not duplicate upstream authoring guidance; delegate component-specific mechanics to those plugins and enforce the repository rules below.

## Upstream Microsoft plugins
Install both plugins locally via `/setup-workspace` (or `microsoft/power-platform-skills` with `--include-dataverse`):
- **[`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills)**: `model-apps`, `canvas-apps`, `power-automate`, `pcf`, `power-pages`.
- **[`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills)**: `dv-connect`, `dv-metadata`, `dv-solution`, `dv-data`, `dv-security`.

## Repository layout & naming
- **Solution path:** `src/power-platform/solutions/<SolutionName>/src/` (default `src/power-platform/solutions/MyFactoryCore/src/`). Multiple solutions are supported under `src/power-platform/solutions/` (list deployment order in `factory.config.yaml` under `power_platform.solutions:` and pass `-AllSolutions` or `-Solutions` to `scripts/Invoke-PowerPlatformValidateDeploy.ps1`).
- **Pro-code solution projects (`.cdsproj`):** For declarative Dataverse customizations (tables, forms, views, apps, flows, security roles), unpacked XML + `pac solution pack` is sufficient. When a solution includes **C# Dataverse Plug-ins (`.csproj`)** or **PCF Controls (`.pcfproj`)**, initialize a Power Platform Solution Project with `pac solution init --publisher-name <Publisher> --publisher-prefix <Prefix>` and wire code projects via `pac solution add-reference --path <ProjectPath>` ([Learn: `pac solution init`](https://learn.microsoft.com/power-platform/developer/cli/reference/solution#pac-solution-init)). `scripts/Invoke-PowerPlatformValidateDeploy.ps1` automatically detects `*.cdsproj` with `<ProjectReference>` and builds/bundles via `dotnet build`.
- **Publisher & prefix:** Publisher `MyFactory` (`PP_PUBLISHER`), customization prefix `myf` (`PP_PREFIX`), solution `MyFactoryCore` (`PP_SOLUTION`). Prefix every custom table, column, choice, app, flow, custom API, and web resource with `myf_`.
- **Source-only in git:** Commit unpacked solution source via `pac solution unpack` (or `dv-solution`). Never commit `.zip` archives or export artifacts.

## Unified deployment & promotion packages
- **Inner-loop UDE deployment:** Power Platform solutions (`src/power-platform/`) and X++ extensions (`src/xpp/`) deploy into the **same Disposable UDE** provisioned for the Release (`release/<ReleaseId>`). Never deploy to the protected Base environment or a shared environment without a human.
- **Validation & packing:** Run `pwsh scripts/Invoke-PowerPlatformValidateDeploy.ps1` (single solution) or `-AllSolutions` (all solutions in order).
- **UAT / Prod Unified Deployable Package:** Use `pwsh scripts/Invoke-UnifiedPackageBuild.ps1 -ReleaseId <ReleaseId>` (`-DryRun` previews the ordered plan) to assemble both F&O X++ packages and Dataverse solutions into a single Microsoft Package Deployer (`pac package init` / `add-solution` / `add-external-package`) release artifact outside the repository.

## Environment portability
Sources: [Environment variables overview](https://learn.microsoft.com/power-apps/maker/data-platform/environmentvariables), [Use a connection reference in a solution](https://learn.microsoft.com/power-apps/maker/data-platform/create-connection-reference).
- Every external endpoint, feature flag, site/list identifier, or F&O target parameter must be a Dataverse **Environment Variable** (with no environment-specific current value committed).
- Every Power Automate flow or app connector must bind through a **Connection Reference** in the solution — never raw connection IDs.
- Zero hard-coded environment URLs, tenant/environment GUIDs, host names, or secrets in solution XML/JSON.

## Unified deployment (same Disposable UDE)
- Power Platform solutions under `src/power-platform/` and X++ extensions under `src/xpp/` deploy into the **same Disposable UDE** provisioned for the Release (`release/<ReleaseId>`). Never deploy to the protected Base environment or a shared environment without a human.
- Pack, run Solution Checker, and optionally deploy using `pwsh scripts/Invoke-PowerPlatformValidateDeploy.ps1`.

## Cross-platform integration (`Target platform = Both`)
Pick the lightest supported integration pattern between F&O and Dataverse on the shared UDE and record it in Section 4.3 of the Technical Design Document (TDD):
- **F&O Virtual Tables in Dataverse** — real-time CRUD over F&O public data entities without duplicating storage ([Learn: Virtual entities overview](https://learn.microsoft.com/dynamics365/fin-ops-core/dev-itpro/power-platform/virtual-entities-overview)).
- **Dual-write** — tightly coupled, near-real-time bidirectional sync between F&O tables and Dataverse tables when offline/native Dataverse relationships are required ([Learn: Dual-write overview](https://learn.microsoft.com/dynamics365/fin-ops-core/dev-itpro/data-entities/dual-write/dual-write-home-page)).
- **Business Events + Power Automate** — asynchronous, decoupled notifications from F&O into Power Automate or Dataverse ([Learn: Business events overview](https://learn.microsoft.com/dynamics365/fin-ops-core/dev-itpro/business-events/home-page)).

## Extended Power Platform Surface
- **Copilot Studio business agents (`src/power-platform/agents/`):** Use skill `copilot-studio-authoring` with the official `@microsoft/copilot-studio-mcp` server (`manage_agents`, `manage_workflows`, `get_consumption`, `get_copilot_studio_skills`) and `pac copilot clone / pull / push` for source control. Always verify identity & target environment first and never publish drafts without human approval.
- **Power Apps Code Apps (`pac code`), Power Pages (`pac pages`), Custom/MCP Connectors (`pac connector`), AI Builder Custom Prompts (`msdyn_aimodels`), and Power Fx Low-Code Plug-ins (`fxexpressions`):** Inspect live status, Table Permissions security audits, DLP policies, and Power Platform Pipelines in **Dynamics UDE Studio** (`PP` zones).
- **Configuration / Reference Seed Data (`src/power-platform/seed-data/*.seed.json`):** Keep synthetic/non-secret reference records in JSON seed files (exported/upserted via Dynamics UDE Studio) so fresh Disposable UDEs (`deploy-main`) boot with required lookup/config rows.

## Process
Author or unpack one logical component at a time under `src/power-platform/solutions/<SolutionName>/src/`, run `pwsh scripts/Invoke-PowerPlatformValidateDeploy.ps1`, and commit referencing `<StoryId>`.
