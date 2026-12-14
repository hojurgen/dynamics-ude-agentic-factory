---
applyTo: "copilot-studio/**"
---
# Copilot Studio rules

- Harness is `microsoft-copilot`. Build and update only through the `copilot-studio` MCP server: call `get_copilot_studio_skills`, read the matching skill and `schema.json` before authoring.
- Creating or updating a draft is separate from publishing. Never publish without the developer's explicit go-ahead.
- Agent instructions stay under 8,000 characters.
- No hard-coded keyword or threshold rules for semantic judgements (duplicates, standard fit); use model judgement with the level from `factory.config.yaml`.
- Sanitize before calling Microsoft Learn MCP: generalise to a functional question with no names, numbers, customer or vendor terms.
- Evals are CSV with header `conversationNumber,question,response`: at most 20 conversations per set, 6 Q&A pairs per conversation, 1,000 characters per question or response, 5 MB per file. All data synthetic.
