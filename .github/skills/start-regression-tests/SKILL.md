---
name: start-regression-tests
description: Start Playwright regression test authoring for a reviewed pull request using the regression-test-author agent. Developer-triggered locally; executes on Azure Playwright Workspaces.
argument-hint: "[pull request number]"
---
# Start regression tests

1. If no number was given, list reviewed pull requests and ask which one.
2. Ask the developer to confirm `FNO_BASE_URL` and `PLAYWRIGHT_SERVICE_URL` are set in `.env.local`, that they are authenticated to Azure with `az login` (Microsoft Entra ID authentication to the Playwright workspace), and that `FNO_STORAGE_STATE` exists under `tests/playwright/.auth/`. Never ask them to paste credentials.
3. Hand over to the `regression-test-author` agent. Report which tests passed, failed or were not run, and confirm the Azure portal report upload status.
