# Business Copilot Studio Agents (`src/power-platform/agents/`)

Place source-controlled business Copilot Studio agents (cloned via `pac copilot clone` or authored with the official `@microsoft/copilot-studio-mcp` server per `.github/skills/copilot-studio-authoring/SKILL.md`) and their synthetic evaluation CSVs here.

- Never commit environment URLs, tenant/environment GUIDs, connection IDs, or secrets.
- Always keep draft authoring separate from publishing (`manage_agents` draft → evaluate → human-approved publish).
