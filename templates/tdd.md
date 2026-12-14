# Technical Design Document: <StoryId> <title>

> TDD = Technical Design Document (not test-driven development).
> **Target platform**: `F&O` | `Power Platform` | `Both`

## 1. Need & domain terms
<!-- Functional summary from the sanitized spec (no added scope). Use canonical terms from src/xpp/GLOSSARY.md. -->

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

## 5. Security & data impact
- **Security**: <!-- F&O privileges/duties/roles and/or Dataverse security roles, or unchanged standard permissions -->
- **Data & migration**: <!-- Schema changes, defaults, existing records, upgrade impact -->

## 6. Test cases
<!-- At least one negative case per requirement; synthetic data only. Level: SysTest, Playwright (F&O), or Playwright (Power Platform). -->
| ID | Requirement # | Given / When / Then | Level (SysTest / Playwright) | Synthetic data | Negative case? |
|---|---|---|---|---|---|
| TC-01 | 1 | | SysTest | | no |

## 7. Size: S / M / L
