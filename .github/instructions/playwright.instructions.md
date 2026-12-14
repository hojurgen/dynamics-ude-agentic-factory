---
applyTo: "tests/playwright/**"
---
# Playwright rules

- TypeScript with `@playwright/test` and `@azure/playwright`. Tests are developer-triggered locally (never in GitHub Actions CI), executing on Azure App Testing Playwright Workspaces (`npm run test:cloud`) against `FNO_BASE_URL`, with HTML reports, traces and screenshots uploaded to the workspace's linked Azure Storage account.
- Follow skill `playwright-fno-testing`: role/label locators, no fixed sleeps, wait for the form to finish loading.
- Authentication state is created by a developer sign-in and stored under `tests/playwright/.auth/` (git-ignored). Never write credentials, URLs or tenant identifiers into code.
- Tag fast checks `@smoke`. Synthetic data only; clean up what a test creates.
