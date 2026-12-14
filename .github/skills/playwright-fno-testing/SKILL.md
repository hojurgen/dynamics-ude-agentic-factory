---
name: playwright-fno-testing
description: Write Playwright (TypeScript) UI regression tests for Dynamics 365 F&O forms, triggered locally and executed on Azure App Testing Playwright Workspaces. Use when turning Technical Design Document test cases into browser tests.
---
# Playwright for F&O

Config and fixtures live in `tests/playwright/`. Tests are developer-triggered from the local machine (never in GitHub Actions CI) and execute on [Azure App Testing Playwright Workspaces](https://learn.microsoft.com/azure/app-testing/playwright-workspaces/overview-what-is-microsoft-playwright-workspaces) via `@azure/playwright` ([Learn: Azure Playwright SDK & reporter](https://learn.microsoft.com/javascript/api/overview/azure/playwright-readme?view=azure-node-latest)).

- **Cloud execution & reporting.** Run `npm run test:cloud` (or `npm run test:cloud:smoke` for `@smoke` checks) from `tests/playwright/`. Requires `FNO_BASE_URL` and `PLAYWRIGHT_SERVICE_URL` in git-ignored `.env.local` and Microsoft Entra ID authentication via `az login` (`DefaultAzureCredential`). `@azure/playwright/reporter` automatically uploads HTML test reports, traces and screenshots to the workspace's linked Azure Storage account for viewing in the Azure portal ([Learn: quickstart](https://learn.microsoft.com/azure/app-testing/playwright-workspaces/quickstart-run-end-to-end-tests)).
- **Auth.** Start with git-ignored `FNO_STORAGE_STATE` under `tests/playwright/.auth/` on the test tenant (captured from a developer sign-in). If Microsoft Entra ID rejects cross-IP session cookies from cloud browsers, or if unattended CI is ever added later, switch to a dedicated test user authenticated with an Azure Key Vault certificate ([Learn: Power Platform Playwright CI/CD](https://learn.microsoft.com/power-platform/developer/playwright-samples/cicd)). Never write credentials, URLs, subscription IDs or tenant identifiers into files.
- **Locators & verified F&O DOM conventions** (verified live on Dynamics 365 F&O on 2026-12-10):
  - Prefer `getByRole`, `getByLabel`, `getByText`.
  - `data-dyn-controlname` attributes exist on F&O controls; use `locator('[data-dyn-controlname="<ControlName>"]')` when no accessible name exists. Control names come from the form's metadata (`xpp-metadata-discovery`).
  - Wait on a specific visible control such as `[data-dyn-controlname="NavigationBar"]` rather than bare `[data-dyn-controlname]` — the first DOM match can be the hidden `EmbeddedBar`.
  - `data-dyn-form-name` identifies the active form (for example `CustTable`).
  - `document.title` starts empty (`""`) during initial SPA mount and populates asynchronously after hydration (for example `All customers -- Finance and Operations`).
- **Waiting & navigation.** No fixed sleeps. Wait for the form to finish loading (spinner gone and a visible anchor control such as `[data-dyn-controlname="NavigationBar"]` or the target control visible) before acting. F&O is a single-page app; navigate by deep link `?mi=<MenuItemName>` (optionally with `&cmp=<Company>`), verified live on 2026-12-10.
- **Data.** Synthetic records only, with a unique suffix per run; delete or let the test company absorb them as agreed in the Technical Design Document (TDD).
- **Structure.** One spec per story: `specs/<StoryId>.spec.ts`; test titles start with the TDD test case ID; tag quick checks `@smoke`.
- **Exploration.** Use VS Code's built-in integrated browser tools (`openBrowserPage`, `navigatePage`, `readPage`, `screenshotPage`, `clickElement`, `typeInPage`, `runPlaywrightCode`) — never `@playwright/mcp` and never spawn an independent local browser on the developer's PC. For authenticated F&O forms, have the developer open the signed-in tab in the integrated browser and select **Share with Agent** ([VS Code documentation](https://code.visualstudio.com/docs/agents/run/browser-tools)). Do not persist what you see into the repository (it may contain sensitive data).
