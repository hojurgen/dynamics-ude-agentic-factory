# Bootstrap prompt (interactive, revised)

Use this to recreate or extend the scaffold with a coding agent. It replaces the original one-shot prompt.

## Behaviour

- Interactive: ask in rounds, with a recommended answer per question, and wait before acting.
- Look up Microsoft facts on Microsoft Learn (MCP). Cite the URL. Mark anything not confirmed as UNVERIFIED.
- Treat `C:\XPP_Scaffold` as reference only.
- Create and edit files only; no hidden side effects. Local git commits are fine, never push without asking.

## Decisions already made

- Local VS Code agent mode against a UDE (Sandbox). No cloud agent, no CI build.
- Start commands are skills, not prompt files.
- F&O Studio is editor, build and debug only. Its MCP tools are not used.
- MCP allow list: microsoft-learn, github, copilot-studio (pinned), playwright (pinned).
- Metadata discovery uses `rg` over reference metadata.
- Agents write metadata directly into the custom model, one commit per element; never hand-write `.rnrproj` or `.sln`.
- Intake agent matches duplicates by model judgement with a configurable strictness; no numeric thresholds.
- Story lifecycle has 11 statuses (see `copilot-studio/status-sync/status-mapping.yaml`).
- TDD means Technical Design Document.

## Deliverable order

1. ADR. 2. This prompt spec. 3. Local scaffold, `git init`, logical commits, no push.
