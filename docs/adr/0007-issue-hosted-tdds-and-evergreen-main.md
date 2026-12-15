# Store Technical Design Documents on GitHub Issues; keep `main` evergreen (Code, Tests, Glossaries, and ADRs only)

The repository's `main` branch holds **only evergreen sources of truth**: **Code and Tests** (`src/xpp/`, `src/power-platform/`, `tests/playwright/`), **Glossaries** (`GLOSSARY.md`, `src/xpp/GLOSSARY.md`), and **Architecture Decision Records** (`docs/adr/`, `src/xpp/docs/adr/`). Point-in-time **Functional Specs** and **Technical Design Documents (TDDs)** are **never committed to `main`**; they live on their **`[TDD] <StoryId>` GitHub Issue** and move through human approval via issue labels (`tdd-request` → `tdd-in-review` → `tdd-approved`).

- Spec Flow writes the sanitized Functional Spec into the body of the `[TDD] <StoryId>` GitHub Issue (`tdd-request`).
- `/start-tdd` (`tdd-author`) runs interactive `grill-with-docs` rounds locally, posts the lean **Technical Design Document** directly onto that `[TDD] <StoryId>` issue (updating the issue or adding a structured `## Technical Design Document` comment), and applies label `tdd-in-review`.
- If — and only if — design settles durable domain vocabulary or a hard-to-reverse architectural trade-off, `tdd-author` commits **only** `src/xpp/GLOSSARY.md` and/or `src/xpp/docs/adr/NNNN-*.md` on an `adr/<StoryId>` PR. Routine stories need no TDD-only git branch or PR.
- A human approves the TDD on the issue by applying the **`tdd-approved`** label (removing `tdd-in-review`). `Status sync` maps `tdd-in-review` → `TDD in review` and `tdd-approved` → `TDD approved` (storing the GitHub Issue URL in `TddPath`).
- `[RELEASE] <ReleaseId>` issues reference approved `[TDD]` issue numbers (`#5`, `#6`). Implementation, review, and regression-test agents read the approved TDD via `gh issue view <n> --comments` and include `Closes #<n>` in the Release PR so issues close automatically on merge as a permanent, timestamped audit trail.

This supersedes the `docs/tdd/<StoryId>.md` and `docs/specs/<StoryId>.md` file storage defined in [ADR 0003](0003-grill-with-docs-lean-tdd-and-domain-glossary.md) while retaining interactive `grill-with-docs` rounds, lean TDD briefs, glossaries, and selective ADRs.

## Considered Options

- **Commit Specs and TDDs into `docs/specs/` and `docs/tdd/` on `main` (prior design):** Rejected. Specs and TDDs are point-in-time change proposals; once later stories modify the same X++ extensions or Dataverse tables, old files in `main` become stale and actively mislead AI coding agents searching the repository.
- **Draft Implementation PR description:** Rejected as the primary home because pre-release TDD authoring happens before stories are bundled onto a `release/<ReleaseId>` branch.
- **GitHub Discussions (RFC category):** Rejected because it adds a second GitHub surface, requires GraphQL instead of simple `gh issue view`, and complicates `Status sync` polling.
- **GitHub Issue-hosted TDDs with label gates (`tdd-in-review` / `tdd-approved`):** Chosen. Reuses the existing `[TDD] <StoryId>` issue created by Spec Flow, preserves full comment/edit audit history, keeps `main` strictly evergreen, and prevents agent search pollution.

## Consequences

- Future agent searches (`grep`, `semantic_search`) over `main` see only live Code, live Tests, canonical Glossaries, and current ADRs — never obsolete story designs.
- Routine stories no longer require a ceremony `tdd/<StoryId>` branch/PR solely to merge a markdown file before starting implementation.
- Trade-off: TDD review happens via issue comments rather than line-anchored PR diff comments; acceptable because `grill-with-docs` TDDs are concise 1-page briefs.
- All implementation, review, and regression-test agents require GitHub issue read access (`gh issue view` / GitHub MCP `issue_read`) to load approved TDDs.
