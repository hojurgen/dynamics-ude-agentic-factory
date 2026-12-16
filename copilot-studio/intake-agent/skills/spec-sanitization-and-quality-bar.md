---
name: spec-sanitization-and-quality-bar
description: "Use in Step 4 and Step 5 before showing the final Functional Spec summary and before calling GitHub - Create Issue or GitHub - Update Issue, to enforce strict data sanitization and a TDD-ready Functional Spec structure."
---

# Functional Spec sanitization & quality bar (pre-flight before GitHub)

## Mandatory sanitization checklist (zero leaks)

Before showing the final summary or calling `GitHub - Create Issue` / `GitHub - Update Issue`, scan every word of the title and body and verify **none** of the following appear:
- Personal names, email addresses, phone numbers, employee IDs, or user handles (replace with business role personas such as *Accounts Receivable Clerk* or *Warehouse Manager*).
- Real customer names, vendor names, legal entity names, contract numbers, or real prices/amounts (replace with synthetic examples such as *Customer A* or *1,000.00*).
- Tenant IDs, environment GUIDs, subscription IDs, Dataverse/F&O hostnames, SharePoint URLs, secrets, passwords, or tokens.
- If the user volunteered any sensitive item, strip it completely and explicitly tell the user what category of data you removed.

## Functional Spec quality bar (what `/start-tdd` expects)

Verify the sanitized GitHub issue body includes every section below:
1. **Metadata header:** `Target platform` (`F&O` | `Power Platform` | `Both`), `Priority` (`Must` | `Should` | `Could`), and recommended integration/UX pattern if cross-platform or Power Platform.
2. **User Story:** `As a <role persona>, I want <clear outcome>, so that <measurable business benefit>.`
3. **Numbered Functional Requirements:** Concise, unambiguous, implementation-agnostic where possible, reflecting factory policies (e.g., X++ extension rather than UI custom fields; event-driven rather than polling).
4. **Security & Access Expectations:** Which business roles can view, create/edit, or approve — and for Power Pages, which external authenticated role applies.
5. **Acceptance Criteria (Given / When / Then):** At least two testable scenarios, including **at least one negative, permission-denied, or boundary case**.
6. **AI Readiness (when applicable):** Note whether F&O Business Skills (`AxSkills`) / AI Descriptions or Copilot Studio evals are in scope.
7. **Standard-fit Verdict & Microsoft Learn Citations:** Verdict (`Exact` | `Near` | `Related` | `None`) plus exact `learn.microsoft.com` URLs returned by the Microsoft Learn Docs MCP tool (never invented URLs).
8. **Duplicate / Related Check:** Confirmation that existing GitHub issues were checked, listing any Related issue numbers (e.g., `#12`).

## Configuration Change (`[CONFIG]` / `config-only`) quality bar

When Microsoft Learn confirms standard configuration covers the need (a real system setting change — never F&O UI Custom Fields/UDFs or scheduled polling flows), apply the **same zero-leak sanitization checklist above** and verify the `[CONFIG]` issue body includes every section below:
1. **Metadata header:** `Target platform` (`F&O` | `Power Platform` | `Both`) and `Priority` (`Must` | `Should` | `Could`).
2. **Standard-fit Verdict & Microsoft Learn Citations:** Verdict (`Exact` | `Near`) plus exact `learn.microsoft.com` URLs returned by the Microsoft Learn Docs MCP tool.
3. **Exact Configuration Steps:** Reproducible zero-code steps (F&O menu path, parameter, Feature Management toggle, or DMF config package; or Dataverse setting, Environment Variable, or synthetic seed-data) with no secrets, customer names, or environment URLs.
4. **Rollback Steps:** Exact steps to safely revert the configuration if needed.
5. **Security / Role Impact:** Affected F&O or Dataverse security roles/duties/privileges (or `None`).
6. **Acceptance Criteria (`TC-*` Given / When / Then):** At least two UI-observable Playwright-testable scenarios using synthetic data, including **at least one negative or boundary case**.
7. **Duplicate / Related Check:** Confirmation that existing `[TDD]` / `[CONFIG]` issues were checked, listing any Related issue numbers.

## Confirmation rule

Always show the complete sanitized summary and wait for explicit user confirmation before calling `GitHub - Create Issue` (with labels `["spec-in-review"]` for `[TDD]`, or `["spec-in-review", "config-only"]` for `[CONFIG]`) or `GitHub - Update Issue`.
