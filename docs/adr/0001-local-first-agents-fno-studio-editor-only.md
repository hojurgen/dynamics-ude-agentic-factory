# X++ agents run locally in VS Code; F&O Studio is the editor only

> **Status note:** [ADR 0006](0006-standalone-fno-studio-canvas.md) supersedes the `MNazmi.xpp-vscode` VS Code extension prerequisite below, replacing it with the built-in Agents-window **Dynamics UDE Studio** (`.github/extensions/dynamics-ude-studio/`) + `scripts/Invoke-XppBuildValidate.ps1` + `pac package`. The local-first `xppc`/`xppbp` workflow and zero-third-party-X++-MCP allowlist in this ADR remain in force.

All agent work (TDD authoring, implementation, review, Playwright authoring) runs locally in VS Code agent mode against a Sandbox-type Unified Developer Environment (UDE), started by a developer through a start command. We dropped the GitHub cloud agent and hosted CI workflows because X++ needs the downloaded reference metadata, the UDE connection and a local build, none of which exist on a hosted runner (hosted X++ builds also need LCS NuGet packages and cannot run SysTest or database sync).

[F&O Studio for VS Code](https://nazmolla.github.io/xpp-vscode/) (`MNazmi.xpp-vscode`, preview, community-maintained, non-Microsoft) is used for editing, building and debugging only. Its 33 MCP tools are not used and are not whitelisted in any agent: no non-Microsoft MCP server may touch X++ work. Visual Studio with the Power Platform Tools extension stays the documented fallback.

## Considered Options

- **GitHub cloud agent with `copilot-setup-steps.yml` and a hosted build** (original bootstrap prompt): rejected, see above.
- **F&O Studio including its MCP tools**: rejected. It would give scoped writes, checkpoints and cross-reference lookups, but it adds a preview, third-party tool surface to a pipeline that handles customer-derived requirements. The lost capabilities are replaced by a git branch per TDD, path-scoped instructions, a read-only reviewer and skill-based search over the reference metadata on disk.
- **Hand-rolled cross-reference database or vector index for discovery**: rejected as unnecessary; ripgrep over the metadata XML plus the skills is enough for a PoC.

## Consequences

- Nothing runs unattended. Scheduled or hook-based starting is a later setup.
- Agent tool lists are instructions plus tool whitelists, not a permission boundary; the reviewer and branch protection are the real controls. Branch protection requires an appropriate GitHub plan for private repositories.
- Build and best-practice command lines must be verified against the downloaded UDE metadata version in your environment.
- F&O Studio 0.21.1 cannot switch off its MCP server, language model tools, chat agents or chat instructions through settings. Its MCP server must be disabled per workspace in VS Code; the rest is excluded by our agents' explicit tool lists and the rule in `AGENTS.md`.
- For Playwright regression test execution (Azure App Testing Playwright Workspaces) and interactive browser exploration (VS Code's built-in integrated browser instead of `@playwright/mcp`), see [ADR 0002](0002-playwright-workspaces-and-vscode-browser.md).
- [ADR 0004](0004-power-platform-releases-and-disposable-udes.md) amends this decision solely to add Microsoft Power Platform / Customer Engagement support, allow the official Microsoft Dataverse MCP server (registered locally via `dv-connect`), and permit secretless OIDC/FIC GitHub Actions strictly for Disposable UDE provisioning and teardown (keeping X++ builds and Playwright developer-triggered locally).
- [ADR 0005](0005-github-cloud-agents-and-vscode-steering.md) further amends this decision to enable hybrid **GitHub Copilot cloud agents** (via `.github/workflows/copilot-setup-steps.yml` on `ubuntu-latest`, with a documented upgrade path to a self-hosted Windows 64-bit runner for cloud `xppc`) steered from VS Code's Agent Sessions sidebar, while keeping `tdd-author` and `xpp-implementer` local in VS Code (`target: vscode`) and preserving human PR review.
- [ADR 0006](0006-standalone-fno-studio-canvas.md) supersedes the `MNazmi.xpp-vscode` editor-extension prerequisite with the standalone Agents-window **Dynamics UDE Studio** + `pac package` / `xppc` CLI while keeping the local-first X++ build model and zero-third-party-X++-MCP rule intact.
