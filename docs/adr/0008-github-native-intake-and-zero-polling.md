# GitHub-Native Copilot Studio Story Intake & Zero Polling (No SharePoint Mirror)

The Copilot Studio **`Story Intake`** agent writes sanitized Functional Specs **directly to GitHub Issues** using the connected GitHub connector (`shared_github`: `GetIssues`, `CreateIssue`, `UpdateIssueNum`) with label **`spec-in-review`**, replacing the SharePoint `Stories` list and both 15-minute polling flows (`Spec flow` and `Status sync`).

- **Single source of truth:** GitHub Issues (+ GitHub Projects v2) hold the complete lifecycle via labels — zero split-brain synchronization:
  - `spec-in-review` → drafted & sanitized by Copilot Studio `Story Intake`, awaiting human Product Owner review
  - `tdd-request` → Product Owner approved the spec (by swapping `spec-in-review` → `tdd-request`); ready for `/start-tdd`
  - `tdd-in-review` → lean TDD posted on the same GitHub Issue by `tdd-author` ([ADR 0007](0007-issue-hosted-tdds-and-evergreen-main.md))
  - `tdd-approved` → human approved the TDD; eligible for `/create-release`
  - `release` → bundled into `[RELEASE] <ReleaseId>` with a Disposable UDE; closed automatically when the Release PR merges (`Closes #<n>`)
- **Zero idle Copilot Credit burn:** Disabling the two 15-minute Recurrence polling flows eliminates ~4,500 idle Copilot Credits/month (measured at 71% of total 30-day consumption in the test tenant).
- **Tighter least-privilege tool surface:** Replacing the broad Work IQ SharePoint MCP preview tool with three explicit GitHub issue operations (`GetIssues`, `CreateIssue`, `UpdateIssueNum`) prevents list/site modification or accidental deletion.
- **Optional Teams Approval / Notifications (Event-Driven Only):** Organizations whose Product Owners do not use GitHub can attach a single on-demand callable Copilot Studio agent flow (`shared_teams/SubscribeUserMessageWithOptions`, triggered only on submission — never on a timer) and/or an event-driven GitHub Action (`on: issues, pull_request`) to post status updates to Teams at zero Copilot Credit cost.

## Considered Options

- **Keep SharePoint `Stories` list + 15-minute polling flows (prior MVP):** Rejected. Burned 71% of Copilot Credits on idle no-op polling, duplicated GitHub issue state after ADR 0007, lacked row-level approval RBAC in SharePoint grid view, and depended on preview raw JSON-RPC Work IQ SharePoint calls.
- **Dataverse `Story` table + Model-Driven App + event-driven GitHub Action:** Viable enterprise alternative when business stakeholders require a separate Dynamics 365 intake app with Dataverse security roles; kept as a documented option for enterprise deployments, but heavier than needed as the factory default.
- **GitHub-Native Copilot Studio Intake (`shared_github`) + label gates (chosen):** Zero SharePoint, zero polling flows, single source of truth aligned with ADR 0007, and keeps Copilot Studio in M365 Copilot / Teams as the conversational front door for business users.

## Consequences

- `StoryId` derives directly from the GitHub issue number (`US-` + 4-digit zero-padded issue number, e.g. `#42` → `US-0042`), removing the two-step SharePoint item-ID write-back race.
- `label-tdd-request.yml` skips auto-applying `tdd-request` when an issue is opened with `spec-in-review` so human Product Owner approval is never bypassed.
- Legacy `copilot-studio/story-list/`, `spec-flow/`, and `status-sync/` blueprints remain in git history / reference folders for organizations preferring an optional SharePoint or Dataverse mirror, but are disabled and no longer part of the default setup.
