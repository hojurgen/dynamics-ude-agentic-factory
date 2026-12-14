---
name: sync-intake-agent
description: Compare the repository's intake agent specification with the live Copilot Studio draft and reconcile differences through the Copilot Studio MCP server.
argument-hint: ""
---
# Sync intake agent

1. Read the live agent with `manage_agents` (read-only first) and compare to `copilot-studio/intake-agent/`.
2. Show the differences as a table. Ask per difference: update the repo, update the draft, or ignore.
3. Apply only what was chosen. Never publish.
4. Remove environment identifiers and secrets from anything written to the repo.
