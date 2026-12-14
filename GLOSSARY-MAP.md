# Glossary & ADR Context Map

This repository separates Software Factory workflow vocabulary from the shared Dynamics 365 Finance & Operations and Microsoft Power Platform (including Dynamics 365 Customer Engagement) business-domain vocabulary across two bounded contexts.

| Context | Glossary | ADRs | Scope |
|---|---|---|---|
| `/` | [`GLOSSARY.md`](GLOSSARY.md) | [`docs/adr/`](docs/adr/) | Software Factory workflow, Release, Disposable UDE, and tooling vocabulary & system-wide ADRs. |
| `src/xpp/`, `src/power-platform/` | [`src/xpp/GLOSSARY.md`](src/xpp/GLOSSARY.md) | `src/xpp/docs/adr/` | Shared ERP (Dynamics 365 Finance & Operations) and Power Platform / Customer Engagement business-domain vocabulary & extension-domain ADRs (created on demand when a story introduces a qualifying architectural decision). |

## Rules

- Every `GLOSSARY.md` is strictly terms-only: business or workflow definitions and `_Avoid_` synonyms, with zero implementation details.
- Check this map before naming concepts in a Technical Design Document, issue, or ADR so terms land in the right bounded context.
- Write an ADR in the context's `docs/adr/` directory only when a decision is hard to reverse, surprising without context, and involves a real trade-off.
