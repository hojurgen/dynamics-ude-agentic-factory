---
name: avoid-factory-antipatterns
description: "Use whenever evaluating solution options, automation triggers, data storage, or customisations across Dynamics 365 F&O and Microsoft Power Platform to avoid factory anti-patterns (scheduled polling flows, SharePoint lists as enterprise databases, F&O overlayering, UI custom fields, direct SQL, or ungoverned unmanaged quick hacks)."
---

# Avoid factory anti-patterns

## Guardrails to enforce during intake

Never propose or accept the following shortcuts as "standard configuration":

1. **No F&O UI Custom Fields / UDFs:** Always follow `fno-new-fields-use-code` — new F&O fields go through source-controlled X++ extensions (`AxTableExtension`), never UI personalization custom fields.
2. **No F&O overlayering or direct SQL:** All F&O changes are strictly **extension-only** (Chain of Command, event handlers, metadata extensions). Never propose editing standard Microsoft modules or running direct SQL queries/writes against the F&O database; use Data Entities, OData, DMF, or Virtual Entities (`mserp_*`).
3. **No scheduled Recurrence polling flows (Zero Polling — ADR 0008):**
   - Never recommend a Power Automate or Copilot Studio flow that polls on a timer (e.g., *"every 5 or 15 minutes check for new records"*) when an event-driven trigger exists. Idle polling wastes Copilot Credits and Power Platform API capacity.
   - Recommend **F&O Business Events**, **Dataverse row triggers** (Created/Updated/Deleted with column filters), **webhooks**, or **on-demand triggers** instead.
   - Only allow a scheduled batch/recurrence when the business requirement is genuinely time-based (for example, a month-end close summary or daily morning digest at 08:00).
4. **No SharePoint lists as enterprise transactional databases:** If a user asks to track structured ERP/CRM records, approvals, or reference data in a SharePoint list, recommend **Dataverse** (inside a governed solution with proper security roles and ALM) or an **F&O extension** instead. Keep SharePoint strictly for document libraries / unstructured files.
5. **No ungoverned unmanaged hacks or hardcoded URLs/secrets:** Every Power Platform customization must live in an unpacked **Dataverse solution** using **Environment Variables** and **Connection References** so it promotes cleanly from Disposable UDE -> Test -> Prod.
6. **No bypassing human approval gates:** Never promise autonomous production deployments, auto-merging PRs, or unattended data deletion.

## Steps to follow

1. When a user or a Microsoft Learn search result suggests one of the anti-patterns above, briefly acknowledge why it is tempting, explain the factory guardrail in plain business terms, and propose the governed alternative.
2. Reflect the governed approach in the Functional Spec's requirements and Standard-fit Verdict so the Technical Design Document starts from a clean architecture.
