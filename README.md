# Dynamics UDE Agentic Factory (Starter Template)

A clean, customer-neutral, human-gated **agentic software factory** for **Dynamics 365 Finance & Operations (X++)** and **Microsoft Power Platform / Dataverse** inside the same **Unified Developer Environment (UDE)**.

> **New here? Start with the complete [Step-by-Step Setup & Operating Guide](docs/GETTING-STARTED.md)** — it explains exactly what to install where, how to brand this template for your organization, how to set up your local UDE and optional cloud automations, and how to handle the repository day-to-day.
>
> Community starter template, not a Microsoft product. Read [DISCLAIMER.md](DISCLAIMER.md) and [docs/security-review.md](docs/security-review.md) before use. In this repository, **TDD always means Technical Design Document** (see [GLOSSARY.md](GLOSSARY.md)).

## Architecture

![Dynamics 365 F&O and Power Platform Agentic Software Factory — End-to-End Architecture](docs/diagrams/xpp-factory-architecture.svg)

## What Is Included (Zero Demo Data)

This template ships the complete factory framework with **no customer data and no demo X++ or Power Platform business implementations**:

- **5 Custom Copilot Agents** (`.github/agents/`): `tdd-author` (interactive `grill-with-docs`), `xpp-implementer`, `power-platform-implementer`, `xpp-reviewer` (read-only quality gates), and `regression-test-author`.
- **21 Knowledge & Workflow Skills** (`.github/skills/`): `/setup-workspace`, `/start-tdd`, `/create-release`, `/start-implementation`, `/start-review`, `/start-regression-tests`, `dynamics-ude-studio`, `xpp-model-creation`, `xpp-metadata-discovery`, `xpp-extension-patterns`, `xpp-build-validate`, `xpp-quality-gates`, `xpp-testing`, `power-platform-patterns`, `power-platform-quality-gates`, `playwright-fno-testing`, and Copilot Studio intake helpers.
- **Built-in `Dynamics UDE Studio` Canvas** (`.github/extensions/dynamics-ude-studio/`): Standalone VS Code Agents-window workbench unifying F&O AOT + 170+ read-only standard reference models, visual F&O and Model-Driven App Form/View/ERD designers, live Dataverse Power Platform Explorer, FetchXML & OData browsers, UDE Remote X++ Debugger bridge, and human-confirmed Build/ALM gates ([ADR 0006](docs/adr/0006-standalone-fno-studio-canvas.md)).
- **Automation Scripts + Pester Unit Tests** (`scripts/`): UDE metadata download/verified extraction, bounded progressive-disclosure metadata viewer (`Get-XppMetadataView.ps1`), local `xppc`/`xppbp` validation (`Invoke-XppBuildValidate.ps1`), Dataverse hygiene/pack/deploy (`Invoke-PowerPlatformValidateDeploy.ps1`), Disposable UDE lifecycle scripts, and UDE debug proxy.
- **Copilot Studio Intake Blueprint** (`copilot-studio/`): Intake agent specification, synthetic eval suite, SharePoint `Stories` list provisioning script, Spec Flow, and Status Sync templates.
- **GitHub Workflows** (`.github/workflows/`): Strictly scoped to Disposable UDE provisioning/teardown (secretless OIDC/FIC), Copilot cloud-agent sandbox setup (`copilot-setup-steps.yml`), and issue labeling — never CI X++ builds or automatic Playwright CI.
- **Clean Starter Skeletons**: Empty `src/xpp/Metadata/`, empty packable `src/power-platform/solutions/MyFactoryCore/` solution skeleton, reusable spec/TDD/test templates in `templates/`, and Playwright smoke harness in `tests/playwright/`.

## Quick Start

1. Follow **[docs/GETTING-STARTED.md](docs/GETTING-STARTED.md)** to install prerequisites and rename the placeholder prefix (`MyFactory` / `myf`) in [factory.config.yaml](factory.config.yaml).
2. Run `pwsh -NoProfile -File scripts\Test-Prerequisites.ps1` and `Invoke-Pester -Path .\scripts`.
3. Download your Sandbox UDE's reference metadata with `scripts\Get-UdeMetadata.ps1`, run `/setup-workspace`, and bootstrap your custom X++ model with the `xpp-model-creation` skill.
4. Install the official upstream Microsoft Copilot plugins ([`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) and [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills)) and connect your UDE via `dv-connect`.
5. Ask Copilot to **"Open Dynamics UDE Studio"** and run `/start-tdd` on your first story.

## Repository Layout

| Path | Purpose |
| :--- | :--- |
| [docs/GETTING-STARTED.md](docs/GETTING-STARTED.md) | **Start here** — complete install, setup, and day-to-day operating guide |
| [AGENTS.md](AGENTS.md), [.github/copilot-instructions.md](.github/copilot-instructions.md) | Hard rules and governance for all agents |
| [.github/extensions/dynamics-ude-studio/](.github/extensions/dynamics-ude-studio/) | Built-in standalone **Dynamics UDE Studio** Canvas extension |
| [.github/agents/](.github/agents/) & [.github/skills/](.github/skills/) | Custom agents, knowledge skills, and workflow start commands |
| [.github/workflows/](.github/workflows/) | Disposable UDE OIDC/FIC lifecycle, `copilot-setup-steps.yml`, and issue labeling |
| [scripts/](scripts/) | Local build, metadata discovery, Power Platform pack/deploy, UDE lifecycle, and Pester tests |
| [copilot-studio/](copilot-studio/) | Optional Copilot Studio intake agent, flows, and SharePoint story list schema |
| [src/xpp/](src/xpp/) | Empty starter location for your extension-only F&O X++ custom model & domain glossary |
| [src/power-platform/](src/power-platform/) | Empty packable Dataverse solution skeleton (`MyFactoryCore`, rename before deploying) |
| [tests/playwright/](tests/playwright/) | Developer-triggered Playwright regression harness for Azure Playwright Workspaces |
| [templates/](templates/) & [docs/](docs/) | Story/spec/TDD templates, architecture docs, security review, runbook, and ADRs (`0001`–`0006`) |
