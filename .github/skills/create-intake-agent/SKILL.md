---
name: create-intake-agent
description: Create the Copilot Studio intake agent draft from copilot-studio/intake-agent/ using the Copilot Studio MCP server. Draft only; never publishes.
argument-hint: ""
---
# Create intake agent

1. Confirm the `copilot-studio` MCP server is signed in; ask which environment to target (do not store its identifier in the repo).
2. Call `get_copilot_studio_skills`; read `agent-authoring` and its `schema.json` first.
3. Build the draft from `agent-spec.md`, `instructions.md`, `conversation-design.md` and `tools.md`. Harness: `microsoft-copilot`.
4. Report what was created, what needs a human step (connections, SharePoint list binding, publishing) and update `docs/runbook.md` if a step is missing.
5. Do not publish. Ask the developer to test the draft, then run `/run-intake-evals`.
