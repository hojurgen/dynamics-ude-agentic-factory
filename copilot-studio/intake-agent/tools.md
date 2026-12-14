# Tools and connections

| Purpose | Tool (connector / operation) | Status | Notes |
|---|---|---|---|
| Standard-fit lookup | MCP tool: Microsoft Learn Docs MCP Server, `shared_microsoftlearndocsmcpserver` / `microsoft_docs_search` | Attached and checked with preview turns | Query is generalised; no customer terms |
| Similar stories, save story, StoryId write-back, confirmed merge | MCP tool: SharePoint Tools for Work IQ, `shared_workiqsharepoint` / `mcp_SharePointRemoteServer` | Attached and checked end to end with synthetic stories | Scoped by instructions to items in the one `Stories` list; no deletes, no list, site or sharing changes |

There is no SharePoint knowledge source. The agent reads the list through the Work IQ SharePoint tool, so a site knowledge source would only add a second, unscoped read path.

Connections use the signed-in admin's credentials in the test tenant (admin only; no sharing model in the PoC). Tool authentication is Invoker (the default), so the agent never exceeds the user's own SharePoint permissions ([Learn: SharePoint Tools for Work IQ](https://learn.microsoft.com/microsoft-365/copilot/extensibility/work-iq/sharepoint-iq)).

## Why Work IQ SharePoint and not the SharePoint connector

The classic SharePoint connector (`shared_sharepointonline`) would allow exactly `GetItems`, `PostItem` and `PatchItem`, but its connection cannot be created through the Copilot Studio MCP server: its "Default" authentication needs a connection-type choice that only the Copilot Studio UI offers. A Work IQ SharePoint connection already existed and was reused, so the agent works without that manual step. The two flows use the same Work IQ SharePoint connection, calling its MCP endpoint with raw JSON-RPC (see `../spec-flow/flow-design.md` and `../status-sync/flow-design.md`), so no classic connector connection is needed anywhere.

Trade-off, accepted for the admin-only test tenant:

- The Work IQ SharePoint server (preview) also covers list configuration, sharing and approvals, not only list items ([Learn: covered scenarios](https://learn.microsoft.com/microsoft-365/copilot/extensibility/work-iq/sharepoint-iq#covered-scenarios)).
- Its tools are discovered at runtime and change over time, so the tool cannot be restricted to a fixed list of tool names. The restriction to read, create and update items in the `Stories` list lives in the instructions, which is a behavioural control, not an enforced one.
- For a real tenant, revisit: either the classic connector with only the three list operations, or a reviewed permission model on the intake site.

## Checked behaviour (synthetic data, preview test page)

- New story: standard-fit lookup with cited Learn pages, the list read found no similar story, the item was created with StoryStatus Submitted, and StoryId was written back (`US-` + item ID padded to four digits).
- Near-duplicate story: the agent showed the match and waited for an explicit choice. A vague "ok, go ahead" no longer merges; "merge into US-xxxx" shows a field diff and waits for confirmation.
- A defect found during testing (a vague reply merged into an existing story and changed its priority) led to the explicit-choice and merge rules in `instructions.md`.
- Synthetic items were deleted after the checks; the list is empty.
