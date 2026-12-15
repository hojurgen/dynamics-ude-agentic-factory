# Interactive grill-with-docs rounds, lean Technical Design Document briefs, and a bounded-context domain glossary

> **Amendment ([ADR 0007](0007-issue-hosted-tdds-and-evergreen-main.md)):** Point-in-time Technical Design Documents and Specs are now hosted directly on their **`[TDD] <StoryId>` GitHub Issue** (`tdd-in-review` → `tdd-approved` labels) instead of being committed to `docs/tdd/` or `docs/specs/`, keeping `main` strictly evergreen (Code, Tests, Glossaries, and ADRs only). Interactive `grill-with-docs`, the multi-context glossary, and selective domain ADRs remain unchanged.

`/start-tdd` runs interactive `grill-with-docs` design rounds before drafting the Technical Design Document. The `tdd-author` agent first researches all verifiable facts — checking standard Dynamics 365 Finance & Operations fit on Microsoft Learn and searching `D365_REF_METADATA` with `rg` — so the developer is never asked for facts the agent can look up. It then walks the remaining open decision-tree frontier with the developer in numbered rounds (`❓ Q1`, `➡️ recommended answer`), sharpening fuzzy business-domain terms into `src/xpp/GLOSSARY.md` inline (mapped alongside the root workflow glossary in `GLOSSARY-MAP.md`).

Architecture Decision Records under `src/xpp/docs/adr/` are written selectively — only when a settled decision meets all three ADR criteria: hard to reverse, surprising without context, and a real trade-off. Once the frontier is settled, `tdd-author` writes a lean Technical Design Document brief at `docs/tdd/<StoryId>.md` containing the functional need and canonical domain terms, standard-fit verdict with Learn links, settled decisions and any ADR links, an `rg`-verified X++ element table, security and data impact, `TC-*` test cases, and an S/M/L size hint.

## Considered Options

- **Monological 8-section classical Technical Design Document without interactive grilling**: rejected. Produces verbose prose full of unverified assumptions and long open-questions lists that force slow PR-comment back-and-forth before implementation can start.
- **Per-story ADR-only with no `docs/tdd/` file**: rejected. Dilutes `docs/adr/` signal with routine extension choices, breaks `status-sync` `TddPath` tracking, and drops the structured X++ element table and `TC-*` test-case handoff required by downstream agents (`xpp-implementer`, `xpp-reviewer`, `regression-test-author`).
- **Single merged `GLOSSARY.md`**: rejected. Mixing F&O business-domain concepts with software-factory workflow terms pollutes both vocabularies and blurs bounded-context ownership.

## Consequences

- Faster, sharper design reviews: ambiguities are resolved interactively with recommended answers before a pull request is opened, leaving a concise decision-backed brief.
- Full compatibility with `status-sync` (`TddPath` -> `docs/tdd/<StoryId>.md`) and downstream agents (`xpp-implementer`, `xpp-reviewer`, `regression-test-author`), which continue reading the `rg`-verified element table and `TC-*` test cases from `docs/tdd/<StoryId>.md`.
- High-signal ADRs: `docs/adr/` stays focused on system-wide factory decisions and `src/xpp/docs/adr/` captures only durable, non-obvious extension-domain trade-offs.
- Clean bounded-context glossaries: both `GLOSSARY.md` and `src/xpp/GLOSSARY.md` remain strictly terms-only with zero implementation details.
