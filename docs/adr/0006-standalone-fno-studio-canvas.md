# ADR 0006: Standalone Dynamics UDE Studio Replacing Third-Party VS Code Extension Prerequisite

## Status

Accepted (updated to expand into unified **Dynamics UDE Studio** covering both Dynamics 365 F&O X++ and Microsoft Power Platform) — supersedes the third-party `MNazmi.xpp-vscode` editor-extension prerequisite in [ADR 0001](0001-local-first-agents-fno-studio-editor-only.md), while keeping ADR 0001's local-first `xppc`/`xppbp` validation model and strict zero-extra-X++-MCP allowlist intact.

## Context

[ADR 0001](0001-local-first-agents-fno-studio-editor-only.md) originally required installing the community-maintained, preview VS Code extension `MNazmi.xpp-vscode` (pinned to `0.21.1` from a VSIX) solely as an editor, build, and debug shell while banning its bundled MCP server, `xpp_*` language model tools, chat agents, and chat instructions.

In practice, keeping `MNazmi.xpp-vscode` as a required prerequisite introduced recurring operational friction:

- Every developer machine had to source and pin a specific VSIX release manually to prevent unreviewed auto-updates.
- Version `0.21.1` offered no setting to turn off its MCP server or contributed chat instructions/agents, requiring a manual per-workspace disable procedure (`MCP: List Servers` → Disable) that had to be re-verified after every version change.
- Meanwhile, the factory's actual daily inner loop proved end-to-end without any third-party VS Code extension: bounded metadata lookup runs via `scripts/Get-XppMetadataView.ps1` and excluded `rg`, compilation and best-practice checks run via `scripts/Invoke-XppBuildValidate.ps1` (`LabelC.exe`, `xppc.exe`, `xppbp.exe`), cloud deployment and database sync run via the official Power Platform CLI (`pac package compile`, `pac package deploy`, `pac package db-sync`; [Learn: Workflow to write, deploy, debug, and troubleshoot X++ code](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-innerloop)), and visual inspection lives directly in the repository's own Agents-window **Dynamics UDE Studio** (`.github/extensions/dynamics-ude-studio/`).

## Decision

1. **Remove `MNazmi.xpp-vscode` as a workspace prerequisite and VS Code recommendation.** Remove `"MNazmi.xpp-vscode"` from `.vscode/extensions.json`, remove VSIX pinning and manual MCP-disable onboarding steps from the runbook and `/setup-workspace`, and replace the extension check in `scripts/Test-Prerequisites.ps1` with a verification of the built-in workspace **Dynamics UDE Studio** (`.github/extensions/dynamics-ude-studio/extension.mjs`).
2. **Adopt the standalone Agents-window Dynamics UDE Studio + CLI toolchain as the default developer experience.** Use `.github/extensions/dynamics-ude-studio/` (on-demand Copilot Extension Canvas, `canvasId: "dynamics-ude-studio"`, shared `instanceId: "ude-studio"`) for visual AOT browsing, bounded reference metadata inspection, label exploration, same-UDE Power Platform Explorer / visual designers / FetchXML / ALM operations, and one-click build/quality-gate execution, paired with `scripts/Invoke-XppBuildValidate.ps1`, `scripts/Invoke-PowerPlatformValidateDeploy.ps1`, and `pac` CLI (`pac package` and `pac solution`).
3. **Preserve ADR 0001's MCP and local-first boundaries.** Keep the strict four-server MCP allowlist (`microsoft-learn`, `github`, `copilot-studio`, and the local official Microsoft `dataverse` MCP server). No third-party X++ MCP server is allowed; if a developer optionally installs a third-party X++ extension on their machine, its MCP server and contributed tools/instructions remain excluded.
4. **Keep Visual Studio (or third-party extensions) strictly optional.** Developers who need capabilities outside the CLI + Studio inner loop can still open the models in Visual Studio with Power Platform Tools without making any third-party VS Code extension a baseline requirement.

## Considered Options

- **Keep `MNazmi.xpp-vscode` required (status quo from ADR 0001):** Rejected. Retains manual VSIX pinning, non-configurable third-party MCP/instruction surface, and preview extension churn for capabilities already covered by our first-party Studio and official Microsoft CLI tools.
- **Require full Visual Studio with Power Platform Tools for every developer:** Rejected as a baseline prerequisite. Visual Studio is heavy for VS Code-first agent workflows and unnecessary for extension authoring, `xppc`/`xppbp` validation, and `pac package` deployment, though it remains the supported optional IDE when needed.
- **Standalone Agents-window Dynamics UDE Studio (`.github/extensions/dynamics-ude-studio/`) + `scripts/Invoke-XppBuildValidate.ps1` + `pac` CLI:** Selected. Zero third-party VSIX prerequisites, zero uninvited third-party MCP servers or conflicting chat instructions, full version control in this repository, and unified visibility across F&O X++ and Power Platform artifacts in the same UDE.

## Update — Expansion to Unified Dynamics UDE Studio

Because Finance & Operations and Microsoft Power Platform (Dataverse, Model-Driven Apps, Power Automate, Virtual Tables) share the same Unified Developer Environment ([ADR 0004](0004-power-platform-releases-and-disposable-udes.md)), the standalone canvas has been expanded and renamed to **Dynamics UDE Studio** (`canvasId: "dynamics-ude-studio"`, `instanceId: "ude-studio"`, `.github/extensions/dynamics-ude-studio/`, skill `.github/skills/dynamics-ude-studio/SKILL.md`):

- **Unified cross-platform visual tools:** Combines F&O X++ AOT & bounded reference metadata inspection, label management, live OData querying, and UDE remote debugging with Microsoft Power Platform Explorer, visual Model-Driven App Form and View designers, read-only Dataverse FetchXML querying (`run_fetchxml`), and human-triggered PAC ALM operations aligned with official Microsoft developer tooling ([Learn: Power Platform developer tools](https://learn.microsoft.com/power-platform/developer/tools), [Learn: Power Platform Tools for Visual Studio](https://learn.microsoft.com/power-platform/developer/devtools-vs)).
- **Consistent safety boundary:** Agent-callable actions remain strictly read-only or local validation/pack checks (`inspect_element`, `switch_tab`, `search_metadata`, `find_references`, `run_validation`, `run_fetchxml`, `get_state`), while live UDE deployments, Full DB Sync, Virtual Table refresh, and Power Platform ALM push/publish actions stay human-triggered inside the Studio UI.
- **Stable ADR filename:** This file keeps its original filename `0006-standalone-fno-studio-canvas.md` so existing documentation and commit links remain valid.

## Consequences

- **Simpler, lower-risk onboarding:** New machines no longer need to locate a pinned third-party VSIX or manually disable a community MCP server before running `/setup-workspace`.
- **Single repository-owned visual surface:** AOT exploration, bounded reference metadata lookup, custom label browsing, Power Platform Explorer / FetchXML / visual designers / ALM triggers, and build/gate execution evolve directly in `.github/extensions/dynamics-ude-studio/` under the repo's own review gates.
- **Explicit trade-offs (optional IDE fallback):** Live AOS step-through debugging with breakpoints, in-editor X++ LSP IntelliSense/diagnostics on raw `.xml` tabs, and visual SSRS RDL report layout editing are not provided by the Studio or `pac package` CLI. When a story specifically needs those capabilities, developers optionally use Visual Studio with Power Platform Tools (or an optional third-party editor extension with its MCP server disabled).
- **`.rnrproj` / `.sln` rule unchanged:** Never hand-write `.rnrproj` or `.sln` files; they are unnecessary for the standalone CLI/Studio workflow and should only be generated by Visual Studio (or an optional IDE) when needed.
