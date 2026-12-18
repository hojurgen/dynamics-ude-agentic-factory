---
name: configure-factory
description: Interactive once-per-repository setup and customization wizard for Greenfield template clones and Brownfield Dynamics 365 F&O / Power Platform repositories — detects existing models/solutions, configures branching strategy, stack scope, Disposable UDE / Story UDE policy, optional modules, and GitHub labels without disrupting existing brownfield code.
argument-hint: ""
---
# Configure Factory (Greenfield & Brownfield Repository Wizard)

Use this skill **once per repository** (or whenever a team wants to adjust its branching strategy, stack scope, or optional modules). It configures **tracked repository files** (`factory.config.yaml`, `.erp/xpp.json`, `.github/workflows/`, `AGENTS.md`, `.github/CODEOWNERS`, and GitHub labels).

> **Separation of concerns:** `/configure-factory` configures the **shared Git repository**. Each developer still runs `/setup-workspace` once on their own workstation to create their git-ignored `.env.local`, verify local CLIs, download matching UDE metadata, and install user-local Microsoft Copilot plugins.

## Step 1 — Auto-Discover the Repository (Read-Only)

Run the non-destructive inventory script first and show the developer a concise summary of what was detected:

```powershell
pwsh -NoProfile -File scripts\Get-FactoryRepoInventory.ps1 -Json
```

Summarize:
- **Detected mode:** `Greenfield` (fresh clone with `MyFactoryCore`/`myf` template placeholders) vs. `Brownfield` (existing X++ models, `.rnrproj`/`.sln` files, or custom Dataverse solutions found).
- **Detected paths & components:** X++ metadata root(s), X++ model(s), legacy `.rnrproj`/`.sln` count, Dataverse solution root(s), solution names, publishers/prefixes, current Git branch (`main` vs. `master`), and existing workflows/`AGENTS.md`.

**Brownfield Golden Rule:** Never move, rename, or delete existing X++ models, Dataverse solution folders, or `.rnrproj`/`.sln` files unless the developer explicitly asks to restructure. Adapt `factory.config.yaml` and `.erp/xpp.json` to the discovered existing paths instead.

## Step 2 — Walk Through Architectural Options Interactively

Use `ask_user` in focused rounds (proposing detected defaults for every choice) to settle these 4 axes:

### Axis A — Adoption Mode, Target Stack & Identity
1. **Adoption mode:** `Greenfield` (rename template placeholders via `scripts\Initialize-FactoryIdentity.ps1`) vs. `Brownfield` (keep existing folders & identity in place; optionally unpack a live Dataverse solution via `pac solution unpack` per [Learn: Power Platform ALM](https://learn.microsoft.com/power-platform/alm/basics-alm#source-control)).
2. **Target stack:**
   - `both` — Dynamics 365 F&O (X++) + Microsoft Power Platform / CE on the same UDE
   - `power-platform` — Power Platform / Dynamics 365 CE / Copilot Studio only (defaults `Test-Prerequisites.ps1` to `-Profile PowerPlatformOnly` and `disposable_ude.default_profile` to `DataverseSandbox`)
   - `fno` — Dynamics 365 F&O X++ extensions only
3. **Identity & paths:**
   - *Greenfield:* Ask for `FactoryName` (e.g. `ContosoFactory`), 2–5 lowercase `Prefix` (e.g. `cnt`), and `DisposablePrefix` (e.g. `cnt-rel-`).
   - *Brownfield:* Confirm the discovered `xpp.custom_metadata_path`, `power_platform.solutions_root`, ordered `power_platform.solutions`, publisher/prefix, and `DisposablePrefix` (if using disposable environments).

### Axis B — Branching & Environment Strategy (4 Presets)
Present the 4 presets clearly and ask which fits the team's workflow:

| Preset | Branch Model | Disposable Environments | Best For |
| :--- | :--- | :--- | :--- |
| **`release-branches`** *(Default)* | `main` + `release/<ReleaseId>` (+ optional `release/<ReleaseId>/<slug>` sub-branches) | **Release UDE** per `release/*` + optional **Story UDE** per sub-branch or `provision-ude` PR label; cascade teardown on merge to `main` | Teams shipping bundled multi-story Releases with isolated integration UDEs |
| **`trunk-based`** | Short-lived `feat/<StoryId>` / `fix/<StoryId>` PRs directly into `main` | No automatic `release/*` UDE on branch create; opt-in per PR via `provision-ude` / `provision-pp-ude` labels; tag directly on `main` | Small/fast teams or Power Platform-first teams shipping continuously |
| **`gitflow`** | `main` + long-lived `develop` integration branch + `feat/*` → `develop` + `release/*` → `main` | **Release UDE** on `release/*` stabilization branches + optional **Story UDE** via `provision-ude` label on PRs targeting `develop` or `release/*` | Existing enterprise / brownfield Dynamics teams already running GitFlow |
| **`shared-dev`** | Keep team's existing branch flow (e.g. `main` + `feat/*` or `develop`) | **No automated disposable UDE workflows** (`provision-release-ude.yml` and `teardown-release-ude.yml` disabled/removed); uses existing long-lived Dev/UAT/Prod sandboxes | Brownfield teams adopting agents, skills, Dynamics UDE Studio, and quality gates first without changing environment provisioning |

### Axis C — Disposable UDE & Story UDE Policy *(skip if `shared-dev`)*
- **Default environment profile:** `FnoUde` (F&O / Both) | `DataverseSandbox` (~60s Power Platform-only) | `PowerPlatformDeveloper` (solo 2 GB opt-in)
- **Source data profile:** `SyntheticGolden` (`FullCopy` from synthetic Base) | `ProdLike` (`MinimalCopy` truncating business/PII tables)
- **Story UDE policy:** `hybrid` (`release/<ReleaseId>/<slug>` auto + `provision-ude`/`provision-pp-ude` PR labels) | `naming-only` | `label-only` | `disabled`

### Axis D — Optional Modules & Governance
- **Copilot Studio `Story Intake` agent:** `Enabled` (keep `copilot-studio/intake-agent/`) vs. `Direct GitHub Issues only`
- **Azure App Testing Playwright Workspaces:** `Enabled` (keep `tests/playwright/`) vs. `Disabled`
- **GitHub Copilot Cloud Coding Agents:** `Enabled` (keep `.github/workflows/copilot-setup-steps.yml`) vs. `Local VS Code only`
- **Governance:** Update `.github/CODEOWNERS` team handle, run `-SyncGitHubLabels` (`gh label create --force` for the 9 canonical labels), and check `main` branch protection status (`gh api repos/:owner/:repo/rulesets`).

## Step 3 — Mandatory Preview & Confirmation Gate

Before writing or deleting a single file, print a clear **Configuration Plan** listing:
1. Every key being written to `factory.config.yaml` and `.erp/xpp.json`.
2. Any workflow adjustments (`provision-release-ude.yml`, `teardown-release-ude.yml`, `copilot-setup-steps.yml`), `AGENTS.md` branching note updates, and `.github/CODEOWNERS` edits.
3. Any optional scaffolding to prune (only if the developer explicitly asked to remove unused folders; never touch existing brownfield code).
4. Explicit confirmation: *"Apply this repository configuration?"*

## Step 4 — Apply Configuration & Verify

Only after explicit confirmation:
1. **Greenfield identity:** Run `pwsh -NoProfile -File scripts\Initialize-FactoryIdentity.ps1 -FactoryName <Name> -Prefix <Prefix> -DisposablePrefix <DispPrefix>` (adding `-SyncGitHubLabels` if confirmed).
2. **Brownfield / shared config:** Update `factory.config.yaml` with:
   - `mode`, `target_stack`
   - `branching:` (`strategy`, `main_branch`, `integration_branch`, `feature_prefix`)
   - `power_platform:` (`solutions_root`, `solution`, `solutions`, `solution_path`, `publisher`, `prefix`)
   - `xpp:` (`custom_metadata_path`, `multi_model_dag`)
   - `disposable_ude:` (`name_prefix`, `default_profile`, `source_data_profile`, `story_ude_policy`)
   - `modules:` (`intake_agent`, `playwright_workspaces`, `cloud_coding_agents`)
   Update `.erp/xpp.json` `sourceRoot` and `models` to match discovered X++ models (when `target_stack` includes F&O).
3. **Adapt workflows to the chosen branching strategy:**
   - `release-branches`: keep `provision-release-ude.yml` and `teardown-release-ude.yml` as configured (adjusting `story_ude_policy` triggers if `naming-only`, `label-only`, or `disabled`).
   - `trunk-based`: remove the `create:` `release/*` branch trigger from `provision-release-ude.yml` so provisioning happens only on `provision-ude`/`provision-pp-ude` PR labels targeting `main_branch` (or `workflow_dispatch`), and update `teardown-release-ude.yml` to match labeled PRs targeting `main_branch` without `release/*` naming requirements.
   - `gitflow`: allow `provision-ude`/`provision-pp-ude` PR labels targeting either `integration_branch` (`develop`) or `release/*`, while keeping `release/*` → `main_branch` for Release UDEs and `rel/<ReleaseId>` tags.
   - `shared-dev`: remove (or move to `.github/workflows/disabled/`) `provision-release-ude.yml` and `teardown-release-ude.yml` so zero automated environment creation/deletion can ever fire.
4. **Update `AGENTS.md` and `.github/CODEOWNERS`** so every custom agent follows the team's chosen branching strategy, paths, and review owners.
5. **Sync GitHub labels** (if confirmed and not already run via `Initialize-FactoryIdentity.ps1`).
6. **Verify:** Run `Invoke-Pester -Path .\scripts` (skipping or updating any greenfield-only test expectations cleanly if `shared-dev` removed lifecycle workflows), report `git status --short`, and tell the team that each developer can now run **`/setup-workspace`** on their machine.
