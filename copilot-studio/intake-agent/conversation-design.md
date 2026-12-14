# Conversation design

```mermaid
flowchart TD
  A[Greeting and ask for the idea] --> B[Collect persona, goal, benefit, priority]
  B --> C[Standard-fit check via Learn MCP]
  C -->|covered by standard| D[Suggest configuration, ask to continue]
  C -->|not covered| E[Similar-story check]
  D --> E
  E -->|Exact or Near match| E2[Wait for explicit choice: new, merge into StoryId, stop]
  E2 -->|merge| M[Show field diff, confirm, update that item only]
  E2 -->|new| F
  E -->|no close match| F[Show draft story, ask to confirm]
  F -->|changes| B
  F -->|confirmed| G[Save to Stories, write StoryId back]
  G --> H[Tell user the StoryId and next step: human spec review]
```

Rules: one question at a time, each with exactly one recommended answer; a vague "yes" accepts only that recommendation. Edge cases covered by `evals/`: duplicate story, standard covers it, personal data volunteered, off-topic question, multi-request message, user abandons midway.
