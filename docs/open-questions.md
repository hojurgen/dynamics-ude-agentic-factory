# Open questions and UNVERIFIED items

1. `SysTestConsole` CLI invocation against a cloud UDE remains UNVERIFIED (it rejected `-help`; see `xpp-testing` skill).
2. Event attribute signatures in `xpp-extension-patterns` are marked UNVERIFIED until checked per target element in reference metadata.
3. Organisational licence terms for sending reference or ISV metadata snippets to an external LLM must be confirmed per customer tenant.
4. `CODEOWNERS` currently holds placeholder owners; populate real team handles and enable branch protection once the repo moves to a paid/enterprise GitHub plan.
5. UNVERIFIED long-term stability: `scripts\Get-UdeMetadata.ps1` uses `msprov_getfinopsapplicationdetails` and the Power Platform Tools developer-asset download service. If it changes, fall back to Visual Studio (**Download Dynamics 365 FinOps assets**) and re-extract after every UDE version upgrade.
6. UNVERIFIED on hardened production-like tenants: whether Microsoft Entra ID Conditional Access or token protection rejects cross-IP `FNO_STORAGE_STATE` cookie replay from Azure Playwright Workspaces cloud browsers; if blocked, switch to a dedicated test user with Azure Key Vault certificate authentication ([Learn](https://learn.microsoft.com/power-platform/developer/playwright-samples/cicd)).
7. Complete OIDC Entra App Registration (`PP_APP_ID`) and optional `BASE_ENVIRONMENT_ID` repository variables for live Disposable UDE GitHub Actions (`provision-release-ude.yml` / `teardown-release-ude.yml`; until set, both workflows exit gracefully with a setup notice).

## Resolved (highlights)

- **GitHub-native Story Intake & Zero Polling ([ADR 0008](adr/0008-github-native-intake-and-zero-polling.md)):** Retired SharePoint `Stories` list and both 15-minute polling flows (which consumed ~71% of Copilot Credits); `Story Intake` now writes sanitized `[TDD]` issues directly to GitHub (`spec-in-review`) with 6 built-in `InlineAgentSkill`s.
- **Issue-Hosted TDDs & Evergreen `main` ([ADR 0007](adr/0007-issue-hosted-tdds-and-evergreen-main.md)):** Specs and TDDs live on `[TDD]` GitHub issues; `main` holds strictly evergreen Code, Tests, Glossaries, and ADRs.
- **Standalone Dynamics UDE Studio ([ADR 0006](adr/0006-standalone-fno-studio-canvas.md)):** Replaced the third-party `MNazmi.xpp-vscode` prerequisite and removed the unused `tools/xpp-mcp` prototype; all F&O and Power Platform browsing, validation, and live OData/FetchXML/Business Skills inspection run in `.github/extensions/dynamics-ude-studio/`.
- **X++ Build & Live UDE Deploy:** Verified `scripts\Invoke-XppBuildValidate.ps1` (`xppc`/`xppbp` 0 errors, 0 warnings), `pac package compile/deploy --package-type erp --db-sync None` + `pac package db-sync --db-sync Full`, and live `MyFactory` / `MyFactoryTest` execution in UDE.
- **Playwright Workspaces & VS Code Browser ([ADR 0002](adr/0002-playwright-workspaces-and-vscode-browser.md)):** Removed `@playwright/mcp`; interactive inspection uses VS Code's integrated browser and regression tests run on Azure App Testing Playwright Workspaces with Entra ID auth.
