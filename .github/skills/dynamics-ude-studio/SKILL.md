---
name: dynamics-ude-studio
description: Keep the built-in Dynamics UDE Studio (dynamics-ude-studio) bidirectionally synced with Copilot chat during TDD design, F&O X++ and Power Platform implementation (AOT, Power Platform Explorer, FetchXML, ALM), build validation, and code review. Use when working locally in VS Code's Agents window.
---
# Dynamics UDE Studio — Chat ↔ Studio Sync Contract

The workspace ships a standalone Copilot Extension Canvas at `.github/extensions/dynamics-ude-studio/` (`canvasId: "dynamics-ude-studio"`) that unifies Dynamics 365 Finance & Operations X++ and Microsoft Power Platform visual developer tools in the same UDE. Use this skill whenever canvas tools (`open_canvas`, `invoke_canvas_action`) are present in the session; in headless GitHub Cloud agent sessions where canvas tools are absent, skip silently.

## Shared panel handle (never spawn duplicates)
- Always use **`canvasId: "dynamics-ude-studio"`** and **`instanceId: "ude-studio"`** so every skill and agent focuses and updates the **exact same side panel**.

## When to sync Chat → Studio
| Phase / Trigger | Studio call to make |
|---|---|
| Starting `/start-tdd`, `/start-implementation`, or `/start-review` | `open_canvas({ canvasId: "dynamics-ude-studio", instanceId: "ude-studio", input: { tab: "aot" } })` (or `tab: "power_platform"` for Power Platform stories) |
| Inspecting a standard F&O element during discovery (`tdd-author`, `xpp-metadata-discovery`) | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "inspect_element", input: { element: "<Name>", source: "reference", refMode: "Outline" } })` (or `"Schema"` / `"Controls"` / `"Methods"`) |
| Checking where-used / CoC implementations | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "find_references", input: { symbol: "<Symbol>", scope: "both" } })` |
| After creating or editing a custom X++ element (`xpp-implementer`) | File watcher auto-refreshes within ~320ms; optionally call `inspect_element({ element: "<Name>", source: "custom" })` so the developer sees the updated Table/Form/Entity/CoC designer immediately |
| Working on Power Platform / Dataverse solutions, Model-Driven App forms/views, or Virtual Tables (`power-platform-implementer`) | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "switch_tab", input: { tab: "power_platform" } })` to focus the Power Platform Explorer & visual designers (file watcher auto-refreshes `src/power-platform/solutions/`) |
| Running a read-only Dataverse FetchXML query against the active UDE | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "run_fetchxml", input: { fetchXml: "<fetch top='25'><entity name='...' /></fetch>" } })` (optional `entitySet` when plural set name differs) |
| Inspecting live Dataverse table metadata (columns, choices, relationships, keys, polymorphic lookups) | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "inspect_dataverse_metadata", input: { logicalName: "<table_name>" } })` (or `{ filter: "<q>" }` to list tables) |
| Debugging Dataverse plug-in executions or exceptions | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "query_plugin_traces", input: { filter: "<q>", errorsOnly: true, top: 25 } })` |
| Checking unmanaged Active Solution Layer overrides before ALM import | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "inspect_solution_layers", input: { solutionName: "<SolutionUniqueName>" } })` |
| Checking local UDE readiness / Morning Doctor preflight | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "run_dev_doctor", input: {} })` |
| After running X++ or Power Platform quality gates (`xpp-build-validate`, `power-platform-patterns`, `xpp-reviewer`) | `invoke_canvas_action({ instanceId: "ude-studio", actionName: "run_validation", input: { target: "xpp" | "power_platform" | "both" } })` (displays structured Pass/Fail table & clickable diagnostics in **Build & Gates**) |

## When to read Studio → Chat (bidirectional awareness)
- Whenever the developer refers to *"this element"*, *"this field"*, *"this method"*, *"this table/view"*, *"what I selected"*, or clicks **Ask Chat** in Dynamics UDE Studio, call:
  ```json
  invoke_canvas_action({ "instanceId": "ude-studio", "actionName": "get_state", "input": null })
  ```
- Use the returned `selectedElementId`, `selectedNodeKey` (e.g. `field:MYFSampleTier`, `ctrl:MYFHoldReason`, `method:validateWrite`), `activeRefElement`, `tab`, Power Platform summary, and `lastValidation` as live context without asking the developer to repeat what they already selected!

## Safety boundary
- Agent-callable actions (`inspect_element`, `switch_tab`, `search_metadata`, `find_references`, `run_validation`, `run_fetchxml`, `inspect_dataverse_metadata`, `query_plugin_traces`, `inspect_solution_layers`, `run_dev_doctor`, `get_state`) are strictly read-only or local build/pack checks.
- Live UDE deployments, Full DB Sync, Virtual Table refresh, Power Platform ALM operations (solution import/publish/export/unpack, removing Active solution layers, updating live Environment Variable values, publishing Web Resources, non-GET Request Studio calls, `pac modelbuilder` codegen), Label/X++ saves, `+ CoC / + SysTest` scaffolding, and Debugger tunnel checks remain strictly **human-UI-triggered** with explicit confirmation inside Dynamics UDE Studio.
