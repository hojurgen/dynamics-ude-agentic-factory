---
name: xpp-business-skills
description: Author and maintain AI-ready Dynamics 365 F&O built-in Business Skills (AxSkills), X++ AI Descriptions ([McpAiDescriptionProviderAttribute]), and Dataverse Business Skills / Semantic Model entries whenever handling data entities, forms, or business processes for the Dynamics 365 ERP MCP server and Work IQ.
---
# F&O Business Skills, AI Descriptions & ERP MCP Readiness

Sources:
- [Business skills for Dynamics 365 ERP (preview)](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/mcp/erp-business-skills)
- [Create built-in business skills (preview)](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/mcp/built-in-business-skills)
- [Add AI descriptions for the Dynamics 365 ERP MCP server](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/mcp/mcp-ai-descriptions)
- [Dataverse Business skills overview](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/data-platform-business-skill-overview)
- [Business Applications in Work IQ](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/business-applications-work-iq)

Whenever a story creates or extends a public F&O **Data Entity (`AxDataEntityView` / `AxDataEntityViewExtension`)**, **Form (`AxForm` / `AxFormExtension`)**, or repeatable business process, ship AI context in the **same X++ package** so there is zero version skew between schema and agent guidance.

---

## 1. X++ AI Descriptions (`[McpAiDescriptionProviderAttribute]`) — *Schema Facts*

Use AI descriptions to give every agent calling `data_get_entity_metadata` or `form_open_menu_item` via the Dynamics 365 ERP MCP server concise business facts about entities, fields, relationships, enum/status meanings, and read-only/system-assigned fields.

### Strict Compiler & Runtime Contract (verified on `10.0.2790.127`)
The MCP server silently skips any provider method that does not match **all four** requirements:
1. Declared `public static void`.
2. Takes **exactly one** parameter of interface type `McpIAiDescriptionBuilder` (never the concrete `McpAiDescriptionBuilder` class).
3. Decorated with `[McpAiDescriptionProviderAttribute]`.
4. Defined directly on a custom `AxDataEntityView` or inside a `[ExtensionOf(dataEntityViewStr(...))]` / `[ExtensionOf(formStr(...))]` class (never on a parent class).

### Character Budgets & Best Practices
- **Top-level entity/form description (`appendDescription`):** combined across all providers **≤ 1,500 characters** (truncated silently without warning!). Keep each provider concise (target ≤ 400 chars) and lead with the most critical relationship/rule.
- **Per-field description (`appendFieldDescription`):** combined **≤ 500 characters** (data entities only; forms support top-level only). Always use `fieldStr(EntityName, FieldName)` so `xppc` validates the field name at compile time.
- **Describe facts, not redundant labels or types:** explain *relationships* (including Dataverse Virtual Table / custom table links), *value semantics*, and *fields agents must not set*.
- **Zero confidential/customer/PII data:** descriptions are returned to any agent whose authenticated user has read access to the entity/field.

### Extension Template (Standard Data Entity)
```xpp
[ExtensionOf(dataEntityViewStr(CustCustomerV3Entity))]
public final class CustCustomerV3Entity_MYF_AiDesc_Extension
{
    [McpAiDescriptionProviderAttribute]
    public static void describeMyfExtensions(McpIAiDescriptionBuilder _builder)
    {
        _builder.appendDescription(
            'Includes custom rating and compliance metadata linked to Dataverse records by CustomerAccount.');

        _builder.appendFieldDescription(
            fieldStr(CustCustomerV3Entity, MYFSampleTier),
            'Compliance tier enum. Default is Unrated; Gold/Silver/Bronze require an active audit record.');
    }
}
```

### Extension Template (Form)
```xpp
[ExtensionOf(formStr(CustTable))]
public final class CustTableForm_MYF_AiDesc_Extension
{
    [McpAiDescriptionProviderAttribute]
    public static void describeMyfForm(McpIAiDescriptionBuilder _builder)
    {
        _builder.appendDescription(
            'When placing a customer on hold, a non-blank Hold reason is mandatory before saving.');
    }
}
```

---

## 2. Built-in F&O Business Skills (`AxSkills\`) — *Process Guidance*

Create a built-in business skill when a story introduces or changes a repeatable business job/workflow (e.g. compliance audit prep, hold-reason review, margin approval) that applies across organizations using the solution.

### AOT Folder Structure
```text
src/xpp/Metadata/<Package>/<Model>/AxSkills/
└── <SkillElementName>/
    ├── SKILL.md            # Required Markdown instructions (start at ## heading)
    ├── skill.meta.json     # Optional local metadata (Name, Description) synced with AxSkill properties
    └── Resources/          # Optional non-sensitive supporting templates/scripts
```

### Mandatory Rules (per [Agent Skills spec](https://agentskills.io/specification) & Learn)
1. **Runtime `Name`:** lowercase kebab-case prefixed by F&O module abbreviation (`sales-`, `purch-`, `cust-`, `vend-`, `prod-`, `inv-`, `fin-`), unique across all skills (e.g. `cust-hold-review`).
2. **Precise `Description`:** state what the skill does, explicit trigger phrases, **and explicit negative triggers** (*"Do NOT use for..."*) so agents don't over-trigger.
3. **Markdown body (`SKILL.md`):** start at `##` (do not duplicate Name/Description in the body). Include **Inputs**, numbered **Steps**, and **Guardrails** (favor read/draft steps; require explicit user confirmation before posting or mutating data).
4. **Reference ERP objects — NEVER MCP tool names:** name real Data Entities (`CustomersV3`), Pages (`All customers`), and Actions; never hardcode MCP tool names (`data_get_entity_metadata`, `iq_read_skill`, etc.) because tool names evolve.
5. **Security & Zero Sensitivity:** Built-in skills are visible to **all** users in the environment (security role sharing applies only to *Custom* skills on **System administration > Setup > Business skills (preview)**). Never include confidential, customer-specific, demo, or regulated data.
6. **Live Drift Check:** After deployment, verify the skill in `McpBusinessSkills` (`McpBusinessSkillEntity`, `Source = Built-in`). If a user modifies a built-in skill in an environment (`Built-in (modified)`), future package updates will not overwrite it until **Restore** is selected.

---

## 3. Power Platform Twin (Dataverse Business Skills & Semantic Model)
When `Target platform` is `Power Platform` or `Both`:
- Keep Dataverse table/column `Description` XML clean and factual — the **Dataverse Semantic Model** automatically extracts those signals + views/forms every 12 hours.
- Mirror domain vocabulary from `src/xpp/GLOSSARY.md` into the Dataverse Semantic Model Glossary and author solution-aware **Dataverse Business Skills** (Frontmatter + Instructions + Resources) for Dataverse-centric processes.
- Prefer official first-party Microsoft MCP servers (ERP, Dataverse, Work IQ, Sales, Customer Service, Field Service, Customer Insights, Fabric) over custom connectors — see `docs/mcp-catalog.md`.

---

## 4. Verification in Dynamics UDE Studio
- Inspect `AxSkills` and `[McpAiDescriptionProviderAttribute]` character budgets directly inside **Dynamics UDE Studio** (**F&O AOT** → entity/form **AI Readiness** card & **Live Business Skills Catalog** over `McpBusinessSkills` OData), or call read-only `inspect_erp_ai_readiness`.
- Compile with `pwsh scripts/Invoke-XppBuildValidate.ps1` (`0` errors, `0` BP warnings).
