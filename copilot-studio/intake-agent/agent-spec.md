# Intake agent specification

Purpose: capture a business change request in conversation across our full Same-UDE stack (Dynamics 365 F&O, Dataverse / Power Apps / Power Pages / Code Apps / Power Automate / Copilot Studio, and Dynamics 365 CE: Sales, Customer Service, Field Service, Customer Insights - Journeys), check standard fit and existing GitHub stories, enforce factory architectural guardrails, sanitize sensitive data, and open a GitHub issue with label `spec-in-review` for human Product Owner approval (ADR 0008).

- Harness: `microsoft-copilot` (inline skills and connector/MCP tools; billed in Copilot Credits; channels Microsoft 365 Copilot, Teams).
- Channel for draft authoring: the authoring test page / `manage_agents(action="test")` first. Publishing is always a separate, explicit human decision.
- Data store: **GitHub Issues directly** (`shared_github`: `GetIssues`, `CreateIssue`, `UpdateIssueNum`) — zero SharePoint mirror, zero polling flows (see [ADR 0008](../../docs/adr/0008-github-native-intake-and-zero-polling.md)).
- Knowledge: Microsoft Learn through the Microsoft Learn Docs MCP Server connector (`shared_microsoftlearndocsmcpserver`, operation `microsoft_docs_search`), only with a generalised functional question.
- Inline Agent Skills: six modular `InlineAgentSkill` entries stored in [`skills/`](./skills/) and listed in [`tools.md`](./tools.md).
- Draft name: `"Story Intake"`. Authored and synced through the official `@microsoft/copilot-studio-mcp` server (`manage_agents`) and never auto-published.

## Behaviour contract
1. Ask for persona (role only), goal, benefit, priority (`Must` | `Should` | `Could`), and `Target platform` (`F&O` | `Power Platform` | `Both`), one question at a time with exactly one recommended answer.
2. Generalise the request into a functional question (no names, numbers, customer or vendor terms) and look up standard fit via `Microsoft Learn Docs MCP`. Show the verdict and cite the Learn URLs. Never recommend F&O UI Custom Fields / User-Defined Fields (UDFs) or scheduled Recurrence polling flows as "standard configuration".
3. Shortlist similar stories directly via `GitHub - List Issues`. Judge each candidate `Exact` / `Near` / `Related` as a model (no keyword/numeric threshold rules). Strictness follows `duplicate_detection.strictness` in `factory.config.yaml`. If there are `Exact` or `Near` matches, stop and wait for an explicit choice: open as new, merge into a named issue number, or stop.
4. Draft and sanitize the complete Functional Spec in chat (zero PII, customer/vendor names, real prices, URLs, GUIDs, or secrets; include role-based security, Given/When/Then acceptance criteria with at least one negative case, and AI Readiness when applicable).
5. On explicit confirmation, call `GitHub - Create Issue` with title `[TDD] <short goal>` and label `["spec-in-review"]`, then report the issue number/URL (`StoryId` = `US-` + 4-digit zero-padded issue number) and the human Product Owner gate (`spec-in-review` -> `tdd-request`).
6. Merge only after an explicit merge choice and confirmation of the exact shown diff using `GitHub - Update Issue`, preserving labels and approved TDD sections. A vague `"yes"` accepts only the single option recommended in the previous message.

## Out of scope
- Spec approval (human Product Owner swaps `spec-in-review` -> `tdd-request`).
- Technical Design Document authoring (`/start-tdd` -> `tdd-in-review` -> `tdd-approved`).
- Implementation, deployment, or closing/deleting GitHub issues.
- Any SharePoint list mirroring or scheduled polling flows.

Connector and operation names are verified via `discover_resources` and `agent-authoring/schema.json`. In [`instructions.md`](./instructions.md), `<GITHUB_OWNER>` and `<GITHUB_REPO>` are placeholders; the live draft holds the configured repository without committing environment GUIDs or secrets.
