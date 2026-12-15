---
name: copilot-studio-authoring
description: Author, evaluate, monitor, and source-control Microsoft Copilot Studio business agents and agent flows using the official Microsoft Copilot Studio MCP server (@microsoft/copilot-studio-mcp) alongside Dynamics UDE Studio and pac copilot.
---
# Copilot Studio Authoring & Lifecycle (via Official Copilot Studio MCP)

Source: [Connect to Microsoft Copilot Studio with MCP](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/copilot-studio-mcp).

This repository ships `@microsoft/copilot-studio-mcp@latest` in `.mcp.json` and `.vscode/mcp.json`. Use it both for the factory's own intake agent (`copilot-studio/`) **and** for business Copilot Studio agents & agent flows built for approved stories (`src/power-platform/agents/`).

## 1. Mandatory MCP Safety & Discovery Sequence
1. **Verify identity & environment first:** Call `copilot_studio_status` before any read or write. Never implicitly select a Production environment or create resources without explicit human confirmation.
2. **Load server-provided Skills before composing definitions:** Always call `get_copilot_studio_skills` matching your task, then read `schema.json`:
   - Agent create/edit/publish/channels/share → `{"name":"agent-authoring","path":"SKILL.md"}`
   - Workflow design / create / edit → `{"name":"workflow-design","path":"SKILL.md"}` then `{"name":"workflow-authoring","path":"SKILL.md"}`
   - Workflow failure diagnosis → `{"name":"workflow-troubleshooting","path":"SKILL.md"}`
   - Previews, evaluations, or Copilot Credit usage/capacity → `{"name":"testing-and-credits","path":"SKILL.md"}`
3. **Inspect exact action contracts before calling:** Use `discover_resources(action="describe_actions", parameters={"tool":"manage_agents"|"manage_workflows","actions":[...]})` to confirm parameter schemas and side-effect metadata. Use actual returned identifiers — never guess.
4. **Separate lifecycle stages cleanly:** Distinguish and report **proposed design**, **saved draft**, **evaluation run**, **published version**, and **channel enablement** (`msteams` / `microsoft365Copilot`). Creating or updating a draft never publishes; **never publish without explicit developer approval**.
5. **Connector connections:** Never ask for credentials, tokens, or consent codes in chat. Use `copilot_studio_prepare_connection` → show ring, account, environment, and action for explicit approval → `copilot_studio_setup_connection(confirm=true)`.
6. **Uncertain outcomes:** If a write or run times out, inspect current live state (`get_definition` / `get_publish_status` / `get_run`) before retrying — never blindly replay a write.

## 2. Source-Controlling Business Agents (`src/power-platform/agents/`)
- Keep business agent specifications, synthetic evaluation CSVs (`conversationNumber,question,response`), and/or cloned YAML workspaces (`pac copilot clone --schemaName <Name> --outputDirectory src/power-platform/agents/<Name>`) under `src/power-platform/agents/<AgentName>/` with zero tenant URLs, connection IDs, or secrets.
- Every business agent story must include a synthetic evaluation suite run via `manage_agents` (`create_evaluation_suite` + `start_evaluation_run`) as its quality gate alongside SysTest and Playwright.

## 3. Dynamics UDE Studio Integration
- Open **Dynamics UDE Studio** → **PP · Solutions & Design** → **Copilot Studio Agents** (or invoke read-only `inspect_copilot_agents`) to visually inspect live Dataverse `bots` and `botcomponents` (Topics, Tools/Actions, Knowledge Sources, Triggers) alongside local agent workspaces, trigger human-confirmed `pac copilot clone / pull`, or click **Edit Draft via MCP**, **Run Evals via MCP**, and **Check Credits via MCP** to launch guided MCP actions straight in Copilot Chat.
