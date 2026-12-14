# Status sync flow design

Cloud flow "Story Intake - Status sync". Definition: [definition.template.json](definition.template.json) (placeholders `<SITE_ID>`, `<LIST_ID>`, `<GITHUB_OWNER>`, `<GITHUB_REPO>` in the `Config` action). Rules: [status-mapping.yaml](status-mapping.yaml).

Trigger: Recurrence, every `status_sync.poll_minutes` (15) minutes, under the admin's connections. No credentials are stored in GitHub.

## Steps

1. **Read the list** through Work IQ SharePoint `listListItems` (raw JSON-RPC, one page; the run fails on a JSON-RPC error or a `nextPageCursor`), as in the [spec flow](../spec-flow/flow-design.md). [Learn: SharePoint reference (preview)](https://learn.microsoft.com/microsoft-copilot-studio/mcp-sharepoint-tools).
2. **Pick tracked stories**: `StoryStatus` is one of `TDD requested`, `TDD in review`, `TDD approved`, `In development`, `In test`, and StoryId is set. Statuses set by people (`Spec approved`, `Released`, `Rejected`) are never changed.
3. **Read GitHub** once per run: all issues and all pull requests (`GetIssues`, `GetPullRequests`, `state=all`, 100 per page, newest first, until a page has fewer than 100 items, at most 50 pages). Both connector schemas report `Pageable: false`, so the flow pages explicitly ([Learn: GitHub connector](https://learn.microsoft.com/connectors/github/)). Fields used: issues `pull_request` (to drop pull requests), `number`, `state`, `title`, `html_url`; pull requests `head.ref`, `merged_at`, `number`, `state`, `title`, `html_url`.
4. **Derive the target** per story, first match wins (StoryId compared case-insensitively):

   | Evidence | Status | PullRequestUrl |
   |---|---|---|
   | Implementation pull request merged | In test | that pull request |
   | Implementation pull request open | In development | that pull request |
   | Pull request from `tdd/<StoryId>` merged | TDD approved, `TddPath = docs/tdd/<StoryId>.md` | that pull request |
   | Pull request from `tdd/<StoryId>` open | TDD in review | that pull request |
   | Issue titled `[TDD] <StoryId>` (any state) | TDD requested | unchanged |
   | Nothing | unchanged | unchanged |

   An implementation pull request has a head branch starting `impl/`, and the branch is `impl/<StoryId>` or the StoryId appears as a word in its title (a bundle names all its StoryIds). The issue title is `[TDD] <StoryId>` alone or followed by a space or `:`. `IssueUrl` is set from the matching issue.
5. **Write only on change.** If status, `PullRequestUrl`, `TddPath` or `IssueUrl` differ, `updateListItem` (with the item's `etag`) writes the non-empty values and `LastSyncedAt`. Otherwise nothing is written.
6. **Report.** Failed updates are collected; the run ends as Failed with the list.

A pull request closed without merging is neither open nor merged, so the story falls back to the next matching row: for example, a closed `tdd/` pull request returns the story to `TDD requested`. No version history is needed. `PullRequestUrl` keeps its last value in that case.

## Verification

Verified on a copy with a manual trigger, a synthetic story and temporary branches merged into a temporary base branch (`main` untouched): `TDD requested` to `TDD in review` (open `tdd/` pull request), `TDD approved` with `TddPath` (merged), `In development` (open `impl/` pull request), `In test` (merged), and a no-op run that wrote nothing. The saved flow is identical apart from its Recurrence trigger.

## Limits

- The base branch of a pull request is not checked: a `tdd/<StoryId>` pull request merged into any branch counts as approved.
- At most 5,000 issues and 5,000 pull requests are read (50 pages of 100).
- The Work IQ SharePoint tools are preview.

Status: saved as an unpublished draft with a Recurrence trigger. Publishing or turning it on needs the developer's approval.
