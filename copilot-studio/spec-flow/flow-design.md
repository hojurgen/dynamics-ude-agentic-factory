# Spec flow design

Cloud flow "Story Intake - Spec flow". Definition: [definition.template.json](definition.template.json) (placeholders `<SITE_ID>`, `<LIST_ID>`, `<GITHUB_OWNER>`, `<GITHUB_REPO>` in the `Config` action; copy `sanitization.name_blocklist` from `factory.config.yaml` into `Config.nameBlocklist`).

Trigger: Recurrence, every `status_sync.poll_minutes` (15) minutes. The Work IQ SharePoint tools have no trigger, so the flow polls.

## Steps

1. **Read the list.** `List_Stories` calls the Work IQ SharePoint MCP server (`shared_workiqsharepoint` / `mcp_SharePointRemoteServer`) with a raw JSON-RPC `tools/call` of `listListItems` ([Learn: SharePoint reference (preview)](https://learn.microsoft.com/microsoft-copilot-studio/mcp-sharepoint-tools)). The response is a base64 server-sent-events body; `List_Stories_Rpc` decodes it and `Stories_Page` parses `result.content[0].text`. A JSON-RPC error or `isError` stops the run as Failed. The flow reads one page; if `nextPageCursor` is set the run fails rather than silently skipping items.
2. **Write specs (Submitted items).** For each item with `StoryStatus = Submitted` and a StoryId:
   1. `Write_Spec` is an inline agent node (`shared_agentnode` / `InvokeDefinition`) with custom structured output `{ sanitizedSpec: string }` ([Learn: agent node](https://learn.microsoft.com/microsoft-copilot-studio/workflows-experience/agent-node-workflow)). Its message is `Spec_Request`, the prompt in [prompts/spec-writer.md](prompts/spec-writer.md) followed by the story fields.
   2. The deterministic check in [sanitization-rules.md](sanitization-rules.md) runs on the generated spec. `Final_Spec` appends a warnings section with counts per category only; `SpecWarnings` gets the matched values.
   3. `Update_Spec` calls `updateListItem` with the item's `etag`: `SanitizedSpec`, `SpecWarnings`, `StoryStatus = Spec ready`.
   4. An empty spec or a failed update is recorded; the item stays `Submitted` and is retried on the next run.
3. **Human gate.** A person reviews `SanitizedSpec` and `SpecWarnings` and sets `StoryStatus = Spec approved`.
4. **Request the Technical Design Document (approved items).** The flow pages through all GitHub issues (`GetIssues`, `state=all`, 100 per page, at most 50 pages; [Learn: GitHub connector](https://learn.microsoft.com/connectors/github/)). For each item with `StoryStatus = Spec approved`:
   1. It needs exactly one list item with this StoryId and a non-empty `SanitizedSpec`; otherwise it records a failure and sends nothing.
   2. If an issue titled `[TDD] <StoryId>` (alone, or followed by a space or `:`) exists in any state, the flow links it (idempotent re-run). Otherwise `CreateIssue` creates it with a body laid out like `.github/ISSUE_TEMPLATE/tdd-request.yml`. The `label-tdd-request` workflow adds the label, because the connector action takes only owner, repo, title and body.
   3. `updateListItem` with the `etag`: `IssueUrl`, `StoryStatus = TDD requested`.
5. **Report.** `Check_Failures` ends the run as Failed with the recorded failures when anything went wrong, so run history shows it.

Only `StoryId`, `TargetPlatform`, `SanitizedSpec`, `StandardFit`, `StandardFitSources` and `DuplicateOf` go to GitHub. Title, Persona, Goal and Benefit never leave SharePoint. The issue shows "Verdict: Not set" when `StandardFit` is empty.

## Connections

Three connection references, owned by the admin: Work IQ SharePoint, GitHub and the agent node. The agent node must be bound through a connection reference (`connectionReferenceLogicalName`); an embedded agent-node connection failed to publish in the test tenant. See the [runbook](../../docs/runbook.md#flows).

## Verification

Verified on a copy with a manual trigger and a synthetic story: `Submitted` to `Spec ready` (spec written, warnings set); `Spec approved` to `TDD requested` with a new `[TDD]` issue that the label workflow tagged; a re-run linked the existing issue without creating a duplicate. The saved flow is identical apart from its Recurrence trigger.

UNVERIFIED: the `etag` conflict path (an item edited between read and write); paging past one page of the list.

## Limits

- The Work IQ SharePoint tools are preview.
- Each `Submitted` item costs one agent-node call per run until it reaches `Spec ready`; the agent node consumes Copilot Credits. A spec that keeps failing is retried every run.
- The deterministic check runs on the generated spec, not the raw input; see [sanitization-rules.md](sanitization-rules.md) for what it misses.

Status: saved as an unpublished draft with a Recurrence trigger. Publishing or turning it on needs the developer's approval.
