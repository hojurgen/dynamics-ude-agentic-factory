---
name: power-platform-quality-gates
description: Review checklist for Power Platform and Dataverse changes - solution scope, naming, environment portability, security roles, pack/check, cross-platform alignment, tests, and hygiene. Use when reviewing a pull request or self-checking before one.
---
# Power Platform quality gates

Mark each gate Pass / Fail / Not run, with evidence (file:line or tool output).

1. **Solution-scoped.** All customizations live unpacked under `src/power-platform/solutions/<SolutionName>/src/` (default `MyFactoryCore`); no unmanaged Default-solution sprawl; every added or modified component is declared in the solution manifest.
2. **Naming.** Publisher is `MyFactory` (`PP_PUBLISHER`) and all custom tables, columns, choices, apps, flows, custom APIs, and web resources use prefix `myf_` (`PP_PREFIX`).
3. **Environment portability.** Zero hard-coded environment URLs, connection IDs, tenant/environment GUIDs, host names, credentials, or secrets in XML/JSON; all environment-specific settings use Environment Variables and Connection References with no live values committed.
4. **Security roles.** Least-privilege Dataverse security roles cover new tables, apps, and custom APIs; no overly broad organization-wide write/delete privileges or unintended exposure of sensitive columns.
5. **Solution pack & check.** `pwsh scripts/Invoke-PowerPlatformValidateDeploy.ps1` packs cleanly and Solution Checker reports no blocking issues (actual output attached).
6. **Cross-platform alignment.** Every change maps to an approved Technical Design Document (TDD) requirement; for `Target platform = Both` stories, Dual-write mappings, F&O Virtual Tables, Business Events, and Power Automate contracts match Section 4.3 of the TDD with nothing extra added.
7. **Tests.** Each UI-observable TDD test case has Playwright coverage (Model-Driven App, Canvas App, and/or F&O forms on the same UDE) or is explicitly listed as not run with the reason; synthetic data only.
8. **Hygiene.** Atomic commits (one logical component per commit referencing `<StoryId>`), no tracked `.zip` solution archives or build outputs, no `.env.local` content, no real customer data.

Blocking: gates 1, 3, 4, 5 and any failed requirement. Everything else is advisory unless the TDD says otherwise.
