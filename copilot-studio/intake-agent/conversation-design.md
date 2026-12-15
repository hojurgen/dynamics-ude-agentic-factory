# Conversation design

```mermaid
flowchart TD
  A[Greeting and ask for the idea] --> B[Collect persona, goal, benefit, priority & Target platform]
  B --> B2[Apply InlineAgentSkills: platform routing, CE/Power Apps UX, AI readiness, anti-patterns]
  B2 --> C[Standard-fit check via Microsoft Learn Docs MCP]
  C -->|true standard config| D[Suggest configuration, ask to continue]
  C -->|F&O UI custom field / polling hit| D2[Block anti-pattern; route to X++ extension / Business Event]
  C -->|not covered| E[Similar-story check via GitHub - List Issues]
  D --> E
  D2 --> E
  E -->|Exact or Near match| E2[Wait for explicit choice: new issue, merge into #N, or stop]
  E2 -->|merge| M[Show sanitized diff, confirm, call GitHub - Update Issue]
  E2 -->|new| F
  E -->|no close match| F[Run sanitization & quality bar; show full Functional Spec]
  F -->|changes| B
  F -->|confirmed| G[Call GitHub - Create Issue with label spec-in-review]
  G --> H[Report issue URL, StoryId US-NNNN, and human PO approval gate]
```

Rules: one question at a time, each with exactly one recommended answer; a vague `"yes"` accepts only that recommendation. Edge cases covered by [`evals/scenarios-01.csv`](./evals/scenarios-01.csv) and [`evals/scenarios-02-cross-platform.csv`](./evals/scenarios-02-cross-platform.csv): F&O UI custom field / UDF pushback, Dynamics 365 CE standard fit, F&O Virtual Entities + Model-Driven/Generative Pages, Power Pages external portal + Table Permissions, anti-polling Business Event pushback, F&O ERP AI Readiness (`AxSkills` / AI Descriptions), duplicate story, personal/customer data sanitization, off-topic question, and multi-request message.
