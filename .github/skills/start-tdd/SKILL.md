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
   - Write the lean Technical Design Document brief to `docs/tdd/<StoryId>.md` only after the frontier is settled.
4. When `tdd-author` finishes, report the pull request link, any domain terms added to `src/xpp/GLOSSARY.md`, and any ADRs created under `src/xpp/docs/adr/`.
