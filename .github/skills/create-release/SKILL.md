---
name: create-release
description: Create a Release issue and release/<ReleaseId> branch from approved Specs or Technical Design Documents (TDDs) to provision a dedicated Disposable UDE.
argument-hint: "[ReleaseId] [StoryIds]"
---
# Create Release

A **Release** groups one or more approved **Specs** (and their resulting Technical Design Documents) onto a single `release/<ReleaseId>` branch backed by a dedicated **Disposable UDE** for both Finance & Operations and Power Platform work.

1. List eligible items not yet assigned to an open Release:
   - Approved **Specs** (open `tdd-request` issues) and/or
   - Approved **Technical Design Documents** (open `[TDD] <StoryId>` issues carrying the `tdd-approved` label, per ADR 0007).
   Ask the developer for the `<ReleaseId>` (for example `R-2026-01`), which `StoryId`s to include, and the Disposable UDE mode (`copy-from-base` or `deploy-main`).
2. Check for overlapping elements across the selected stories:
   - Inspect Section 4 (`4.1 Finance & Operations` and `4.2 Power Platform / Dataverse`) on each linked `[TDD] <StoryId>` GitHub issue (`gh issue view <n> --comments`).
   - Warn if two stories touch the same standard F&O element or the same Dataverse table, and ask whether to sequence them in this Release or split them across Releases.
3. Create the Release issue through the GitHub MCP server matching `.github/ISSUE_TEMPLATE/release.yml`:
   - Title: `[RELEASE] <ReleaseId>`
   - Label: `release`
   - Body: Release ID, base branch (`main`), included `StoryId`s with Target platform (`F&O` / `Power Platform` / `Both`) and links to each `[TDD]` GitHub issue (`#<n>`), Disposable UDE mode (`copy-from-base` or `deploy-main`), implementation order, and overlap/integration risks.
4. Create branch `release/<ReleaseId>` from up-to-date `main`, synchronize the 4-part version across all unpacked Dataverse `Solution.xml` files and custom F&O `AxModelInfo` descriptors using `pwsh -NoProfile -File scripts\Set-ReleaseVersion.ps1 -ReleaseId <ReleaseId>`, commit that version bump (`chore(release): set <ReleaseId> version to <M.m.b.r>`), and push `release/<ReleaseId>` to `origin`.
5. Pushing `release/<ReleaseId>` triggers `.github/workflows/provision-release-ude.yml`, which provisions a dedicated **Disposable UDE** (copied from the Base environment or built from `main`) and posts the Disposable UDE URL as a comment on the `[RELEASE] <ReleaseId>` issue. Never commit environment URLs or GUIDs to the repository.
6. Return the Release issue link, branch name, synchronized 4-part version, and expected **Release tag** (`rel/<ReleaseId>`, created automatically along with a GitHub Release by `.github/workflows/teardown-release-ude.yml` when the Release PR merges into `main`).
