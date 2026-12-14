---
name: run-intake-evals
description: Import the synthetic eval CSVs from copilot-studio/intake-agent/evals/ as Copilot Studio test sets and report results.
argument-hint: ""
---
# Run intake evals

1. Validate every CSV: header `conversationNumber,question,response`; at most 20 conversations per file, 6 Q&A pairs per conversation, 1,000 characters per question or response, 5 MB per file, name at most 50 characters.
2. Read the `testing-and-credits` skill through `get_copilot_studio_skills` first; testing consumes Copilot Credits, so show the count of conversations and ask before running.
3. Create the suite with `manage_agents` `create_evaluation_suite`. It takes the cases inline, not the file: group the rows by `conversationNumber` into multi-turn cases (`turns: [{question, expectedResponse}]`), at most 25 cases and 6 turns each. Multi-turn suites support only the default General quality method. Check `list_evaluation_suites` first and reuse a suite with the same name instead of creating a duplicate. Run it with `start_evaluation_run` only after the developer agrees.
4. Report per-conversation pass/fail and propose instruction changes; never edit expected answers to make tests pass.
