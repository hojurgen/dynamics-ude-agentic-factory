# Tools, connections, and inline skills (GitHub-Native Intake — ADR 0008)

## External tools & MCP servers

| Display Name | Connector / Operation | Kind | Purpose |
|---|---|---|---|
| `Microsoft Learn Docs MCP` | `shared_microsoftlearndocsmcpserver` / `microsoft_docs_search` | `McpTool` | Standard-fit lookup across F&O, CE, and Power Platform (generalised query only; no customer terms) |
| `GitHub - List Issues` | `shared_github` / `GetIssues` | `ConnectorTool` | Lists existing `[TDD]` story issues directly on GitHub for duplicate detection and status checks |
| `GitHub - Create Issue` | `shared_github` / `CreateIssue` | `ConnectorTool` | Opens sanitized `[TDD] <title>` issue with label `spec-in-review` after explicit user confirmation |
| `GitHub - Update Issue` | `shared_github` / `UpdateIssueNum` | `ConnectorTool` | Appends user-confirmed changes to an existing issue only when the user explicitly chose merge |

## Inline Agent Skills (`skills/*.md`)

| Skill Name (`InlineAgentSkill`) | Source File | What It Enforces |
|---|---|---|
| `fno-new-fields-use-code` | [`skills/fno-new-fields-use-code.md`](./skills/fno-new-fields-use-code.md) | Blocks F&O UI Custom Fields / User-Defined Fields (UDFs / Personalize -> Insert Field) and routes new F&O fields to X++ `AxTableExtension` extensions |
| `platform-routing-and-integration` | [`skills/platform-routing-and-integration.md`](./skills/platform-routing-and-integration.md) | Classifies `Target platform` (`F&O`, `Power Platform`, `Both`) across the full Same-UDE stack and selects Virtual Entities (`mserp_*`), Dual-Write, Business Events, Power Pages, or Custom APIs |
| `avoid-factory-antipatterns` | [`skills/avoid-factory-antipatterns.md`](./skills/avoid-factory-antipatterns.md) | Prevents F&O overlayering, direct SQL, scheduled Recurrence polling flows (ADR 0008), SharePoint-as-database, and ungoverned hardcoded hacks |
| `ce-and-power-apps-standard-fit` | [`skills/ce-and-power-apps-standard-fit.md`](./skills/ce-and-power-apps-standard-fit.md) | Checks standard Dynamics 365 CE apps (Sales, Customer Service, Field Service, Customer Insights - Journeys) and picks Model-Driven / Generative Pages / Canvas / PCF / Power Pages / Code Apps |
| `copilot-and-erp-ai-readiness` | [`skills/copilot-and-erp-ai-readiness.md`](./skills/copilot-and-erp-ai-readiness.md) | Governs Copilot Studio / AI Builder intake and checks F&O ERP AI Readiness (`AxSkills` Business Skills & `[McpAiDescriptionProviderAttribute]` AI Descriptions) |
| `spec-sanitization-and-quality-bar` | [`skills/spec-sanitization-and-quality-bar.md`](./skills/spec-sanitization-and-quality-bar.md) | Pre-flight zero-leak sanitization check and TDD-ready Functional Spec structure before calling `GitHub - Create Issue` or `GitHub - Update Issue` |

## Why direct GitHub Issues instead of SharePoint + Polling (ADR 0008)

- **Zero idle Copilot Credit burn:** Eliminates both 15-minute polling flows (`Spec flow` and `Status sync`), which accounted for ~71% of 30-day credit consumption in testing.
- **Least-privilege operations:** Only three scoped GitHub issue operations (`GetIssues`, `CreateIssue`, `UpdateIssueNum`) are attached — no delete, no repo code push, and no broad SharePoint site permissions.
- **Single source of truth:** Aligns with [ADR 0007](../../docs/adr/0007-issue-hosted-tdds-and-evergreen-main.md) so the same GitHub Issue carries the sanitized Spec (`spec-in-review` -> `tdd-request`), the lean TDD (`tdd-in-review` -> `tdd-approved`), and closes automatically on Release PR merge.
- **Optional Teams Approval (Zero Polling):** If Product Owners do not use GitHub, attach a single on-demand callable agent flow using `shared_teams/SubscribeUserMessageWithOptions` triggered only when `CreateIssue` runs — never on a Recurrence timer.
