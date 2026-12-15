# Technical Design Document: <StoryId> <title>

> TDD = Technical Design Document (not test-driven development).
> **Target platform**: `F&O` | `Power Platform` | `Both`

## 1. Need & domain terms
<!-- Functional summary from the sanitized spec (no unapproved scope). Use canonical terms from src/xpp/GLOSSARY.md. -->

### Stakeholder Clarifications & Spec Amendments (optional, sanitized)
<!-- Populate only when post-intake stakeholder calls/emails (e.g., via opt-in read-only Work IQ MCP) refined or amended the approved Spec. ZERO PII, speaker names, customer/vendor names, real amounts, or M365 URLs — cite anonymous provenance only (e.g., "Stakeholder alignment call (YYYY-MM-DD)"). Flag material scope changes as Proposed Spec Amendment for Product Owner re-confirmation. -->
- None / *(Clarification — Stakeholder call YYYY-MM-DD: ...)*
- Proposed Spec Amendment requiring PO re-confirmation: None / *(...)*

## 2. Standard fit
Verdict: covered / partly covered / not covered.
<!-- Check both F&O and Power Platform / Dataverse as relevant to Target platform. If covered, recommend configuration and no code. -->

Microsoft Learn sources:
-

## 3. Settled decisions
<!-- Bulleted decisions resolved during interactive grill-with-docs rounds (note rejected alternatives concisely). Link any qualifying ADRs created under src/xpp/docs/adr/. -->
- Decision: ... (Rejected: ...)
- ADRs: None / `[ADR NNNN](../../src/xpp/docs/adr/NNNN-slug.md)`

## 4. Elements & components

### 4.1 Finance & Operations (X++, rg-verified)
<!-- Mark "N/A" when Target platform = Power Platform. -->
| Type | Standard element & disk path | Mechanism | New/extension element | Notes |
|---|---|---|---|---|

### 4.2 Power Platform / Dataverse (MyFactoryCore)
<!-- Mark "N/A" when Target platform = F&O. Unpacked under src/power-platform/solutions/MyFactoryCore/src/ with publisher MyFactory and prefix myf_. -->
| Component type | Solution / logical name | Mechanism | Environment Variables / Connection Refs | Notes |
|---|---|---|---|---|

### 4.3 Cross-Platform Integration (when Target platform = Both)
<!-- Mark "N/A" unless Target platform = Both. Cover Business Events, F&O Virtual Tables, Dual-write, or Power Automate flows. -->
| Integration pattern | F&O side | Dataverse / Power Platform side | Sync / Async & error handling | Notes |
|---|---|---|---|---|

### 4.4 AI Readiness (Business Skills, AI Descriptions & First-Party MCPs)
<!-- Required whenever creating/extending a public F&O Data Entity, Form, Dataverse table, or Copilot Studio agent. Mark "N/A" for purely internal helper classes. See skill xpp-business-skills and docs/mcp-catalog.md. -->
- **F&O AI Descriptions (`[McpAiDescriptionProviderAttribute]`):** <!-- Target entity/form + concise schema/field facts (<=1,500 / <=500 chars) or N/A -->
- **Built-in F&O / Dataverse Business Skill (`AxSkills/` or Dataverse skill):** <!-- Kebab-case name, trigger & non-trigger description, or N/A -->
- **First-Party MCP Connectors (if agent-facing):** <!-- e.g. ERP MCP, Dataverse MCP, Sales / Service / Field Service / Customer Insights / Work IQ, or N/A -->

## 5. Security & data impact
- **Security**: <!-- F&O privileges/duties/roles and/or Dataverse security roles, or unchanged standard permissions -->
- **Data & migration**: <!-- Schema changes, defaults, existing records, upgrade impact -->

## 6. Test cases
<!-- At least one negative case per requirement; synthetic data only. Level: SysTest, Playwright (F&O), or Playwright (Power Platform). -->
| ID | Requirement # | Given / When / Then | Level (SysTest / Playwright) | Synthetic data | Negative case? |
|---|---|---|---|---|---|
| TC-01 | 1 | | SysTest | | no |

## 7. Size: S / M / L
