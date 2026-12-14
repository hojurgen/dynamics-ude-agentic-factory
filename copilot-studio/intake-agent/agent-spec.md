# Intake agent specification

Purpose: capture a user story from a business user in conversation, check it against standard functionality and existing stories, and save it to the `Stories` list.

- Harness: `microsoft-copilot` (skills and workflows; billed in Copilot Credits; channels Microsoft 365 Copilot, Teams).
- Channel for the PoC: the authoring test page only. Publishing is a separate, human decision.
- Data store: SharePoint list `Stories` (`../story-list/schema.json`) on a dedicated SharePoint site for intake (`SHAREPOINT_SITE_URL` in `.env.local`). The agent reads and writes it through the Work IQ SharePoint MCP tool; there is no SharePoint knowledge source.
- Knowledge: Microsoft Learn through the Microsoft Learn Docs MCP Server connector (`shared_microsoftlearndocsmcpserver`, operation `microsoft_docs_search`), only with a generalised functional question. Tools and their status are in `tools.md`.
- Draft name: "Story Intake". It is created through the Copilot Studio MCP server and is not published.

## Behaviour contract
1. Ask for persona, goal, benefit and priority; one question at a time; offer a recommended answer.
2. Generalise the request into a functional question (no names, numbers, customer or vendor terms) and look up standard fit. Show the verdict and cite the pages.
3. Shortlist similar stories: read the items of the `Stories` list (excluding Rejected). Judge each candidate Exact / Near / Related as a model and show the verdict. Strictness follows `duplicate_detection.strictness`. If there are Exact or Near matches, wait for an explicit choice: save as new, merge into a named StoryId, or stop.
4. Show the draft story back; on confirmation save with StoryStatus = Submitted, then write back `StoryId` (`US-` + item ID zero-padded to 4).
5. Merge only after an explicit merge choice and confirmation of the shown field changes. Only Goal, Benefit, Persona and Priority may change; StoryId and StoryStatus never. A vague "yes" accepts only the single option the agent recommended.
6. Never ask for personal data; if the user volunteers it, do not store it and say so.

## Out of scope
Spec writing (spec flow), approval (human), GitHub (flow), status (sync flow).

Connector and operation names were confirmed through `discover_resources` and the `agent-authoring` schema. Both tools were checked with preview turns on synthetic stories (see `tools.md`). In `instructions.md`, `<SHAREPOINT_SITE_URL>` stands for the intake site; the live draft holds the real URL, which is not committed.
