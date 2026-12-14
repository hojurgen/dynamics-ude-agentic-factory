---
name: bundle-tdds
description: Deprecated alias for create-release. Use /create-release to create a Release issue and release/<ReleaseId> branch with a dedicated Disposable UDE.
argument-hint: "[ReleaseId] [StoryIds]"
---
# Bundle TDDs (Deprecated)

> **Deprecated:** Implementation bundles have been replaced by **Releases** (`release/<ReleaseId>` + dedicated **Disposable UDE**). Use the `create-release` skill (`/create-release`) instead.

If invoked, immediately follow `.github/skills/create-release/SKILL.md`:
1. Select approved Specs (`tdd-request` issues) and/or merged Technical Design Documents (`docs/tdd/<StoryId>.md`).
2. Check for overlapping standard F&O elements or Dataverse tables.
3. Create the `[RELEASE] <ReleaseId>` issue (label `release`) and push branch `release/<ReleaseId>` from `main` to trigger `.github/workflows/provision-release-ude.yml`.
