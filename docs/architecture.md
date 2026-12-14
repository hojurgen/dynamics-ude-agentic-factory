# Architecture

![X++ Software Factory for Dynamics 365 Finance and Operations — End-to-End Architecture and Cloud Extension Points](diagrams/xpp-factory-architecture.svg)

> Self-contained vector overview (solid = live and verified today; dashed `E1`–`E6` = cloud and enterprise scale extension points, including cloud-hosted dev agents on Microsoft Dev Box, automated X++ CI/CD, Key Vault test auth, remote cloud browser agents, telemetry/governance, and ephemeral UDE-per-PR via GitHub Actions).

```mermaid
flowchart LR
  subgraph Tenant["Zone 1: Microsoft 365 / Power Platform"]
    IA[Copilot Studio intake agent] --> SP[(SharePoint list: Stories)]
    SP --> SF[Spec flow - sanitize and write spec]
    SS[Status sync flow, every 15 min]
    BASE[(Protected Base environment - Unified Sandbox)]
    DUDE[Disposable UDE ude-rel-* - F&O + Dataverse]
    BASE -. Transactionless FullCopy .-> DUDE
  end
  subgraph GH["Zone 2: GitHub"]
    ISS[Issues: tdd-request & release] --> BR[Branch: release/*]
    BR --> PR[Release pull request]
    GHA[GitHub Actions OIDC/FIC - provision & teardown only]
  end
  subgraph Dev["Zone 3: Developer machine"]
    VSC[VS Code + Copilot agent mode + upstream PP/Dataverse plugins + integrated browser]
    TOOLS[Local xppc / xppbp / pac + local Dataverse MCP via dv-connect]
    PW[Playwright CLI, developer-triggered]
    VSC --> TOOLS
  end
  subgraph Az["Zone 4: Azure App Testing"]
    APW[Playwright Workspaces] --> ST[(Azure Storage: reports & traces)]
  end
  SF -->|approved spec, human| ISS
  ISS -->|start command| VSC
  BR -->|create / dispatch| GHA
  PR -->|merge / teardown-ude label| GHA
  GHA -->|OIDC/FIC env lifecycle| DUDE
  TOOLS -->|src/xpp + src/power-platform| DUDE
  VSC --> PR
  PR --> SS --> SP
  IA -. Learn MCP .-> ML[Microsoft Learn]
  PW -->|Entra ID| APW
  APW --> DUDE
```

```mermaid
sequenceDiagram
  actor R as Requester
  participant IA as Intake agent
  participant SP as Stories list
  participant SF as Spec flow
  actor H as Human reviewer
  participant GH as GitHub
  participant GHA as GitHub Actions (OIDC/FIC)
  participant UDE as Disposable UDE
  actor D as Developer
  R->>IA: Describe need
  IA->>SP: Create story (Submitted)
  SF->>SP: Sanitized spec + Target platform (Spec ready)
  H->>SP: Spec approved
  SF->>GH: Create [TDD] issue (TDD requested)
  D->>GH: Open [RELEASE] issue & cut release/<ReleaseId>
  GH->>GHA: provision-release-ude.yml (OIDC/FIC)
  GHA->>UDE: Copy Base environment (or deploy main) + disable bg ops
  D->>D: start-tdd, start-implementation (F&O + Power Platform), local build/validate
  D->>UDE: Deploy src/xpp & MyFactoryCore + run Playwright on Workspaces
  D->>GH: Open & merge Release pull request
  GH->>GHA: teardown-release-ude.yml (ude-rel-* guard)
  GHA->>UDE: Delete Disposable UDE
  GH-->>SP: Status sync
```

## Components

| Component | Responsibility | Status |
| --- | --- | --- |
| Intake agent | Conversation, F&O and Power Platform standard-fit check, similar-story check, story creation | Published (`Finished`); 15-case synthetic eval run completed (`10/15` passed, `0` errors) |
| Stories list | Story store, 11-value status lifecycle | Live on dedicated intake site in the test tenant |
| Spec flow | Write the sanitized spec (inline agent node), request the Technical Design Document as a GitHub issue after approval | Published and Activated (15-min Recurrence) |
| Status sync flow | Derive story status from issues and pull requests | Published and Activated (15-min Recurrence) |
| UDE & X++ models | Sandbox development runtime with your custom model + companion SysTest model | Compiled (`0` errors, `0` BP warnings), deployed via `pac package deploy`, Full DB-synced, and verified on `USMF` |
| Power Platform solution & plugins | Unpacked Dataverse solution `MyFactoryCore` (publisher `MyFactory`, prefix `myf`) in `src/power-platform/` deployed into the same UDE; upstream official plugins [`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) and [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills) plus local official Dataverse MCP (`dv-connect`) | Architecture & governance active ([ADR 0004](adr/0004-power-platform-releases-and-disposable-udes.md)) |
| Disposable UDE lifecycle workflows | Secretless GitHub OIDC + Entra FIC workflows (`provision-release-ude.yml`, `teardown-release-ude.yml`) for `release/*` branches: Transactionless `FullCopy` from protected Base environment ([Learn: copy environment](https://learn.microsoft.com/power-platform/admin/copy-environment), [Learn: copy scenarios](https://learn.microsoft.com/power-platform/admin/unified-experience/tutorial-copy-lifecycle-services-environment-unified-environment#different-copy-or-restore-scenarios)) or `deploy-main` fallback ([Learn: F&O pipelines](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-pipelines)); `ude-rel-*` teardown guard. No X++ build or Playwright CI. | Governed by [ADR 0004](adr/0004-power-platform-releases-and-disposable-udes.md) ([Learn: OIDC/FIC](https://learn.microsoft.com/power-platform/alm/tutorials/github-actions-oidc-fic)) |
| Skills and agents | `grill-with-docs` unified Technical Design Documents (`F&O`, `Power Platform`, `Both`), `xpp-model-creation`, `xpp-build-validate`, `xpp-reviewer`, `power-platform-implementer`, and bounded-context glossaries | Live and verified |
| GitHub Copilot cloud agents | Hybrid `copilot-setup-steps.yml` (`ubuntu-latest` with `pac`, Node 22, PowerShell/Pester; 1-line Windows self-hosted upgrade path for cloud `xppc`) steered from VS Code Agent Sessions + `GitHub.vscode-pull-request-github`, targeting `release/<ReleaseId>` sub-PRs | Configured & verified ([ADR 0005](adr/0005-github-cloud-agents-and-vscode-steering.md)) |
| Playwright | Developer-triggered regression tests executing on Azure Playwright Workspaces with reports/traces uploaded to Azure Storage; interactive exploration via VS Code's integrated browser | Provisioned in Switzerland North; 9 specs typechecked; cloud execution & Portal report upload verified |

Decisions: [ADR 0001](adr/0001-local-first-agents-fno-studio-editor-only.md), [ADR 0002](adr/0002-playwright-workspaces-and-vscode-browser.md), [ADR 0003](adr/0003-grill-with-docs-lean-tdd-and-domain-glossary.md), [ADR 0004](adr/0004-power-platform-releases-and-disposable-udes.md), [ADR 0005](adr/0005-github-cloud-agents-and-vscode-steering.md).
