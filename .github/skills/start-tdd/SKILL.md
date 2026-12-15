---
name: start-tdd
description: Start the TDD step - pick an open tdd-request issue and run the tdd-author agent to write the Technical Design Document (not test-driven development).
argument-hint: "[issue number]"
---
# Start Technical Design Document (TDD)

1. If no issue number was given, list open issues labelled `tdd-request` with the GitHub MCP server and ask the developer which one.
2. Show the StoryId, title and the sanitized spec; confirm it is the right story and that its status is "TDD requested". If canvas tools are available, open **Dynamics UDE Studio** (`canvasId: "dynamics-ude-studio"`, `instanceId: "ude-studio"`, skill `dynamics-ude-studio`) so the developer sees discovered reference metadata and Power Platform components live beside the grilling questions.
3. Hand over to the `tdd-author` agent with the issue number to run the interactive `grill-with-docs` design flow:
   - Research facts first (Microsoft Learn standard-fit + `rg` over `D365_REF_METADATA`).
   - Walk the open decision frontier in numbered rounds (`❓ Q1`, `➡️ recommended answer`), updating `src/xpp/GLOSSARY.md` inline for new or sharpened F&O domain terms.
   - Create selective ADRs under `src/xpp/docs/adr/` only when a decision is hard to reverse, surprising without context, and a real trade-off.
   - Post the lean Technical Design Document brief directly onto the `[TDD] <StoryId>` GitHub Issue and apply label `tdd-in-review` (never commit `docs/tdd/` files to `main`, per ADR 0007).
4. When `tdd-author` finishes, report the updated `[TDD]` GitHub issue link (ready for human `tdd-approved` label), plus any optional `adr/<StoryId>` PR if durable terms were added to `src/xpp/GLOSSARY.md` or an ADR was created under `src/xpp/docs/adr/`.
