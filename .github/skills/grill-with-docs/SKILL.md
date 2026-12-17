---
name: grill-with-docs
description: Interactive, Microsoft-Learn-grounded design interview and domain-modeling skill. Walks open decisions in numbered frontier rounds, checks official Microsoft documentation and local metadata before asking, updates GLOSSARY.md inline, and offers ADRs sparingly.
argument-hint: "<topic or story>"
---
# Grill With Docs

Interactive design interview combining structured frontier-round grilling with active domain modeling and official Microsoft Learn verification. *(Adapted from Matt Pocock's `grill-me` and `domain-modeling` skill patterns for Dynamics 365 and Microsoft Power Platform.)*

## 1. Design Tree & Frontier Rounds

Interview the developer thoroughly until you reach a shared understanding. Map open choices as a **design tree** where every decision branches into the decisions that hang off it.

- Work in **rounds**. The **frontier** is every decision whose prerequisites are already settled — ask the whole frontier in one round, numbered, with a concrete recommended answer worded so `"yes"` accepts it, then wait for answers before the next round.
- Format each round cleanly:

```markdown
❓ **Q1 - <question title>**: <question body with concrete options and trade-offs>

➡️ <recommended answer + Microsoft Learn citation when applicable>

---

❓ **Q2 - <question title>**: <question body>

➡️ <recommended answer>
```

- **Finding facts is your job, never the developer's.** Look up codebase files, unpacked Power Platform solutions, F&O `D365_REF_METADATA` (`scripts/Get-XppMetadataView.ps1`), and Microsoft Learn before asking anything. Put only genuine *decisions* to the developer.
- **Microsoft facts come from Microsoft Learn.** For any fact about a Microsoft product, API, SDK, CLI, limit, or error (Dynamics 365, Power Platform, Dataverse, Copilot Studio, Azure, Entra, Microsoft 365, .NET), query the `microsoft-learn` MCP server (`microsoft_docs_search` → `microsoft_docs_fetch` / `microsoft_code_sample_search`) before recommending an answer and cite the `learn.microsoft.com` URL. Mark anything unchecked `UNVERIFIED:`.
- Do not write implementation code until the frontier is empty and the developer confirms shared understanding.

## 2. Active Domain Modeling

Sharpen the domain vocabulary while designing (see `GLOSSARY-MAP.md` for bounded-context routing: `GLOSSARY.md` for factory workflow, `src/xpp/GLOSSARY.md` for shared business domain):

- **Challenge conflicts & fuzzy terms:** Call out overloaded words immediately and settle on one canonical term.
- **Probe edge cases & cross-reference code:** Stress-test concrete scenarios against existing X++ / Dataverse definitions.
- **Update glossaries inline:** Record newly settled business or workflow terms directly in the right `GLOSSARY.md` — keep glossaries strictly terms-only (zero implementation details).
- **Offer ADRs sparingly:** Propose a new ADR under `docs/adr/` or `src/xpp/docs/adr/` only when a decision is (1) hard to reverse, (2) surprising without context, and (3) the result of a real trade-off.
