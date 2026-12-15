# Tools and connections (GitHub-Native Intake — ADR 0008)

| Purpose | Tool (connector / operation) | Kind | Notes |
|---|---|---|---|
| Standard-fit lookup | `shared_microsoftlearndocsmcpserver` / `microsoft_docs_search` | `McpTool` | Generalised functional query only; no customer terms |
| Duplicate detection | `shared_github` / `GetIssues` | `ConnectorTool` | Lists existing `[TDD]` story issues directly on GitHub |
| Create sanitized spec issue | `shared_github` / `CreateIssue` | `ConnectorTool` | Opens `[TDD] <title>` with label `spec-in-review` after explicit user confirmation |
| Confirmed merge | `shared_github` / `UpdateIssueNum` | `ConnectorTool` | Appends user-confirmed changes to an existing issue only |
| F&O extension policy | `fno-new-fields-use-code` | `InlineAgentSkill` | Recommends X++ code extensions instead of no-code UDFs for new F&O fields |

## Why direct GitHub Issues instead of SharePoint + Polling (ADR 0008)

- **Zero idle Copilot Credit burn:** Eliminates both 15-minute polling flows (`Spec flow` and `Status sync`), which accounted for ~71% of 30-day credit consumption in testing.
- **Least-privilege operations:** Only three scoped GitHub issue operations (`GetIssues`, `CreateIssue`, `UpdateIssueNum`) are attached — no delete, no repo code push, and no broad SharePoint site permissions.
- **Single source of truth:** Aligns with [ADR 0007](../../docs/adr/0007-issue-hosted-tdds-and-evergreen-main.md) so the same GitHub Issue carries the sanitized Spec (`spec-in-review` → `tdd-request`), the lean TDD (`tdd-in-review` → `tdd-approved`), and closes automatically on Release PR merge.
- **Optional Teams Approval (Zero Polling):** If Product Owners do not use GitHub, attach a single on-demand callable agent flow using `shared_teams/SubscribeUserMessageWithOptions` triggered only when `CreateIssue` runs — never on a Recurrence timer.
