---
name: create-release
description: Create a Release issue and release/<ReleaseId> branch from approved Specs or Technical Design Documents (TDDs) to provision a dedicated Disposable UDE.
argument-hint: "[ReleaseId] [StoryIds]"
---
# Create Release

A **Release** groups one or more approved **Specs** (and their resulting Technical Design Documents) onto a single `release/<ReleaseId>` branch backed by a dedicated **Disposable UDE** for both Finance & Operations and Power Platform work.

1. List eligible **approved** items not yet assigned to an open Release (do **not** bundle un-designed `tdd-request` issues — run `/start-tdd` and get `tdd-approved` first so overlap checks work and Disposable UDEs run only during active build/test):
   - Approved **Technical Design Documents** (open `[TDD]` issues carrying the `tdd-approved` label, per ADR 0007), and/or
   - Approved **`config-only`** issues (open `[CONFIG]` issues carrying `config-only` with `spec-in-review` removed — zero code, verified by Playwright tests).
   Ask the developer for the `<ReleaseId>` (for example `R-2026-01`, or `pp-R-2026-01` for a `Power Platform`-only release), which `StoryId`s to include, the **Environment Profile**, and the **Source Data Profile** (plus any explicit Base override if needed):
   - **Environment Profile**:
     - `FnoUde` (default): for `F&O` or `Both` releases (provisions a Sandbox UDE with `--templates` and `--enable-dev-tools`).
     - `DataverseSandbox`: for `Power Platform`-only releases or tenants without F&O (provisions a standard Dataverse Sandbox without `--templates` or `--enable-dev-tools`; auto-selected on branch push when the branch starts with `release/pp-` or `disposable_ude.default_profile: DataverseSandbox` is set in `factory.config.yaml`).
     - `PowerPlatformDeveloper`: explicit solo / zero-capacity opt-in only (provisions `--type Developer`; single-user, 2 GB storage cap, never allows `CopyFromBase` — always forces `CreateAndDeployMain`; see https://learn.microsoft.com/power-platform/developer/plan#faq).
   - **3-tier Base Selection** (for `FnoUde` and `DataverseSandbox`):
     1. **Tier 1 (`ExplicitOverride`)**: explicit `-BaseEnvironmentId` / `base_environment_id` input overriding repository defaults.
     2. **Tier 2 (`WorkloadDefault`)**: workload-matched Golden Base — `BASE_FNO_ENVIRONMENT_ID` for `FnoUde`, `BASE_PP_ENVIRONMENT_ID` for `DataverseSandbox`.
     3. **Tier 3 (`None`)**: empty -> `CreateAndDeployMain` fallback (packs and imports unpacked solutions from `main`).
   - **Source Data Profile** (auto-resolves `--type` when `-CopyType` is omitted):
     - `SyntheticGolden` -> `FullCopy`
     - `ProdLike` -> `MinimalCopy` (truncates business/PII tables during copy)
2. Check for overlapping elements across the selected stories:
   - Inspect Section 4 (`4.1 Finance & Operations` and `4.2 Power Platform / Dataverse`) on each linked `[TDD]` GitHub issue (`gh issue view <n> --comments`), plus any configuration surfaces listed on included `config-only` issues.
   - Warn if two stories touch the same standard F&O element or the same Dataverse table, and ask whether to sequence them in this Release or split them across Releases.
3. Create the Release issue through the GitHub MCP server matching `.github/ISSUE_TEMPLATE/release.yml`:
   - Title: `[RELEASE] <ReleaseId>`
   - Label: `release`
   - Body: Release ID, base branch (`main`), included `StoryId`s with Target platform (`F&O` / `Power Platform` / `Both`) and links to each `[TDD]` or `[CONFIG]` GitHub issue (`#<n>`), Environment Profile (`FnoUde` / `DataverseSandbox` / `PowerPlatformDeveloper`), Source Data Profile (`SyntheticGolden` / `ProdLike`), Disposable UDE mode (`copy-from-base` or `deploy-main`), implementation order, and overlap/integration risks.
4. Create branch `release/<ReleaseId>` (use `release/pp-<ReleaseId>` for `Power Platform`-only releases so `on: create` auto-selects `DataverseSandbox`) from up-to-date `main` and push it to `origin`.
   - **Version-bump timing (avoids parallel Release merge conflicts):** Do **not** bump `<Version>` on initial branch creation; run `pwsh -NoProfile -File scripts\Set-ReleaseVersion.ps1 -ReleaseId <ReleaseId>` as the **pre-PR release-cut commit** right before opening the final Release PR (`release/*` → `main`).
5. Pushing `release/<ReleaseId>` triggers `.github/workflows/provision-release-ude.yml` (or dispatch it manually with `environment_profile`, `source_data_profile`, and optional `base_environment_id`), which provisions a dedicated **Disposable UDE** using the 3-tier Base Selection and posts the environment URL as a comment on the `[RELEASE] <ReleaseId>` issue. Never commit environment URLs or GUIDs to the repository.
6. When opening the final Release PR (`release/<ReleaseId>` → `main`), include `Closes #<release-issue>` and `Closes #<tdd-or-config-issue>` for every included story in the PR body (sub-PRs into `release/*` use `Refs #<n>` because GitHub auto-closes only on merge to `main`). Merging to `main` automatically creates annotated **Release tag** `rel/<ReleaseId>`, publishes a GitHub Release, closes linked issues, and tears down the Disposable UDE (`teardown-release-ude.yml`). Remember to deploy `rel/<ReleaseId>` to your Golden Base Sandbox before cutting the next `CopyFromBase` release.
