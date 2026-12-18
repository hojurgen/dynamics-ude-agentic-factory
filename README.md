# Dynamics 365 & Power Platform Software Factory

A human-gated agentic software factory for **Dynamics 365 Finance & Operations (X++)** and **Microsoft Power Platform (Dataverse, Dynamics 365 CE, Power Apps, Power Pages, Power Automate, Copilot Studio)** inside the same Unified Developer Environment (UDE). Every story flows from GitHub-native Copilot Studio intake → issue-hosted Technical Design Document (TDD) → Same-UDE implementation in a dedicated **Disposable UDE** → review & Azure Playwright testing, with a human at every gate. See [GLOSSARY.md](GLOSSARY.md) and [GLOSSARY-MAP.md](GLOSSARY-MAP.md) for terms. In this repo, **TDD always means Technical Design Document**.

> Community tooling, not a Microsoft product. Read [DISCLAIMER.md](DISCLAIMER.md) and [docs/security-review.md](docs/security-review.md) before use.

## How it works

![Dynamics 365 F&O and Power Platform Agentic Software Factory — End-to-End Architecture and Flow](docs/diagrams/xpp-factory-architecture.svg)

1. **GitHub-Native Intake ([ADR 0008](docs/adr/0008-github-native-intake-and-zero-polling.md)):** A business user chats with the Copilot Studio **`Story Intake`** agent (6 built-in `InlineAgentSkill`s + `Microsoft Learn Docs MCP` + `shared_github`). It checks standard fit across F&O/CE/Power Platform, enforces factory guardrails (e.g. X++ extensions instead of F&O UI custom fields, event-driven Business Events instead of polling), sanitizes PII/customer data, and opens a `[TDD]` GitHub issue labelled `spec-in-review` — **zero SharePoint, zero polling flows**.
2. **Issue-Hosted TDD & Evergreen `main` ([ADR 0007](docs/adr/0007-issue-hosted-tdds-and-evergreen-main.md)):** A Product Owner swaps `spec-in-review` → `tdd-request`. The developer runs `/start-tdd` (`tdd-author`) locally in VS Code with interactive `grill-with-docs` rounds, bounded `Get-XppMetadataView.ps1` discovery, **Dynamics UDE Studio**, and optional read-only **Work IQ MCP** (Teams meeting transcripts/mail + Spec Delta Gate). The lean TDD is posted directly on the GitHub issue (`tdd-in-review` → `tdd-approved`); `main` stays strictly evergreen (**Code, Tests, Glossaries & ADRs only**).
3. **Release & Disposable UDE ([ADR 0004](docs/adr/0004-power-platform-releases-and-disposable-udes.md)):** `/create-release` groups approved `[TDD]` issues into a `[RELEASE] <ReleaseId>` issue and `release/<ReleaseId>` branch. Secretless OIDC/FIC GitHub Actions (`provision-release-ude.yml`) provision a dedicated `ude-rel-*` **Disposable UDE** (`FullCopy` from Base UDE), and `teardown-release-ude.yml` deletes it automatically after merge.
4. **Same-UDE Build & Visual Studio ([ADR 0006](docs/adr/0006-standalone-fno-studio-canvas.md)):** Developers work alongside the built-in **Dynamics UDE Studio** canvas (Morning Doctor + paginated Git Graph, F&O AOT/Ref Explorer, F&O Business Skills `AxSkills` & live `McpBusinessSkills` OData catalog, and 16+ standalone Power Platform tools). `xpp-implementer` builds extension-only X++, SysTest, and `[McpAiDescriptionProviderAttribute]` AI Descriptions locally (`xppc`/`xppbp`, `pac package`); `power-platform-implementer` builds unpacked `MyFactoryCore` components locally or in a **Cloud agent session** ([ADR 0005](docs/adr/0005-github-cloud-agents-and-vscode-steering.md)).
5. **Review, Regression Tests & Ship ([ADR 0002](docs/adr/0002-playwright-workspaces-and-vscode-browser.md)):** `xpp-reviewer` (read-only) and `regression-test-author` (developer-triggered Playwright running on **Azure App Testing Playwright Workspaces**) validate the release before a human merges to `main`.

> **GitHub Actions Policy:** Strictly limited to Disposable UDE lifecycle (`provision-release-ude.yml`, `teardown-release-ude.yml`), Copilot cloud-agent sandbox setup (`copilot-setup-steps.yml`), and issue labeling (`label-tdd-request.yml`) — never CI X++ builds or automatic Playwright runs on push/PR.

## Prerequisites & Start Here

See **[docs/GETTING-STARTED.md](docs/GETTING-STARTED.md)** for the full prerequisites checklist (local tools, licenses, cloud environments, and optional automation) and step-by-step setup guide.

- **All developers (Power Platform / CE & Full Stack):** VS Code `1.101+` + GitHub Copilot Chat, Git, PowerShell 7 (`pwsh`), Node.js `22.18+`, `gh`, `az`, `pac` (.NET SDK), `rg`, and a Dataverse Sandbox / Developer environment or Sandbox UDE.
- **Additional for F&O X++:** Windows 10/11 (64-bit), SQL Server Express LocalDB (`MSSQLLocalDB`), ≥ 16 GB free disk space, and a **Sandbox-type UDE** (`--enable-dev-tools`; Trial does not work). *(No third-party VS Code X++ extension or Visual Studio required for daily extensions.)*

1. Customize the template identity & bootstrap the 7 GitHub workflow labels:
   ```powershell
   pwsh -NoProfile -File scripts\Initialize-FactoryIdentity.ps1 -FactoryName <YourFactory> -Prefix <pfx> -DisposablePrefix <pfx>-rel- -SyncGitHubLabels
   ```
2. Check local prerequisites (`pwsh scripts\Test-Prerequisites.ps1`, or `-Profile PowerPlatformOnly` for Power Platform-only machines), or run **`/setup-workspace`** in Copilot Chat.
3. Install the official upstream Microsoft Copilot plugins ([`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) with `--include-dataverse` for [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills), plus optional [`microsoft/work-iq`](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/quickstart/github-copilot-cli)) and follow [docs/GETTING-STARTED.md](docs/GETTING-STARTED.md), [docs/runbook.md](docs/runbook.md), and [docs/mcp-catalog.md](docs/mcp-catalog.md).
4. Open **Dynamics UDE Studio** right in VS Code's Agents window (*"Open Dynamics UDE Studio"*).
5. Remaining open items are tracked in [docs/open-questions.md](docs/open-questions.md).

## Layout

| Path | Purpose |
| --- | --- |
| `AGENTS.md`, `.github/copilot-instructions.md` | Hard rules for all agents |
| `.github/extensions/dynamics-ude-studio/` | Built-in Agents-window **Dynamics UDE Studio** (unified F&O X++ & Power Platform visual canvas) |
| `.github/skills/` | Knowledge skills (`xpp-*`, `power-platform-*`, `copilot-studio-authoring`, `dynamics-ude-studio`) and start commands |
| `.github/agents/` | Custom agents (`tdd-author` & `xpp-implementer` local VS Code; `power-platform-implementer`, `xpp-reviewer`, `regression-test-author` local + GitHub cloud) |
| `.github/ISSUE_TEMPLATE/` | Issue forms (`tdd-request`, `release`) |
| `.github/workflows/` | Disposable UDE lifecycle (OIDC/FIC), `copilot-setup-steps.yml`, and `label-tdd-request.yml` only |
| `copilot-studio/intake-agent/` | GitHub-native Copilot Studio `Story Intake` instructions, 6 `InlineAgentSkill`s, tool bindings, and synthetic evals |
| `templates/` | Functional spec, Technical Design Document, test case, and user story templates |
| `docs/` | [Getting Started & prerequisites](docs/GETTING-STARTED.md), architecture, animated SVG diagram, official MCP catalog, security review, runbook, ADRs (`0001`–`0008`) |
| `src/xpp/` | Extension-only F&O X++ custom model, `AxSkills` Business Skills, domain glossary (`src/xpp/GLOSSARY.md`) & ADRs |
| `src/power-platform/` | Unpacked Dataverse solution (`MyFactoryCore`, publisher `MyFactory`, prefix `myf`) |
| `tests/playwright/` | Developer-triggered UI regression tests (executed on Azure Playwright Workspaces) |
