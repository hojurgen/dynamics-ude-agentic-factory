---
name: xpp-quality-gates
description: Review checklist for X++ changes - extension-only, security, performance, labels, best practices, tests. Use when reviewing a pull request or self-checking before one.
---
# X++ quality gates

Mark each gate Pass / Fail / Not run, with evidence (file:line or tool output).

1. **Extension-only.** No file under reference metadata changed; no overlay; CoC classes are `final` and call `next` correctly; no `[Replaceable]`/`[Wrappable(false)]` violations.
2. **Scope.** Every change maps to a TDD requirement; nothing extra.
3. **Security.** New menu items/tables/forms have privileges and sit in duties; no `select` of sensitive fields without need; no data exposed through new entities without a privilege; no secrets, URLs or credentials in code.
4. **Performance.** No queries or CoC logic inside tight loops, no `select *` on large tables where fields suffice, `firstOnly`/`exists` where appropriate, set-based operations (`update_recordset`, `insert_recordset`) over row loops, indexes for new filter fields, `crossCompany` used deliberately.
5. **Labels and help.** No hard-coded user-facing strings; all new fields, enums and menu items labelled and have help text.
6. **Naming.** Prefix `D365_PREFIX`; extension naming as in `xpp-extension-patterns`.
7. **Best practices.** `xppbp` run on the model; list new warnings (see `xpp-build-validate`).
8. **Build.** Compiles clean (actual output attached).
9. **Tests.** Each TDD test case has a SysTest or is listed as UI test for Playwright; state which ran.
10. **Hygiene.** One commit per element, no generated binaries, no `.env.local` content, no real customer data.
11. **AI Readiness (advisory unless required by TDD Section 4.4).** New/extended public `AxDataEntityView` or `AxForm` elements include `[McpAiDescriptionProviderAttribute]` (`McpIAiDescriptionBuilder`, `fieldStr()`, ≤ 1,500 / ≤ 500 chars); any `AxSkills` built-in business skill uses kebab-case `<module>-<action>` name, trigger + negative-trigger description, `##` instructions, references ERP objects (never MCP tool names), and contains zero PII/secrets. See skill `xpp-business-skills`.

Blocking: gates 1, 3, 8 and any failed requirement. Everything else is advisory unless the TDD says otherwise.
