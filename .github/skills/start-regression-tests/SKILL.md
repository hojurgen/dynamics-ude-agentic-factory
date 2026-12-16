---
name: start-regression-tests
description: Start Playwright regression test authoring for a reviewed pull request using the regression-test-author agent. Developer-triggered locally; executes on Azure Playwright Workspaces.
argument-hint: "[pull request number]"
---
# Start regression tests

1. If no pull request or issue number was given, list open reviewed pull requests **and** open approved `config-only` (`[CONFIG]`) issues (which have no code PR yet and commit their Playwright tests onto `release/<ReleaseId>` or a `tests/<StoryId>` PR targeting `release/<ReleaseId>`) and ask which one to test.
2. Ask the developer to confirm `PLAYWRIGHT_SERVICE_URL` is set in `.env.local`, they are signed in with `az login` (Microsoft Entra ID), and the workload-matching environment URL is configured:
   - `F&O` or `Both`: `FNO_BASE_URL` and `FNO_STORAGE_STATE` under `tests/playwright/.auth/` (plus `DATAVERSE_URL` when `Both`).
   - `Power Platform`-only: `DATAVERSE_URL` (no `FNO_BASE_URL` required).
   Never ask them to paste credentials.
3. Hand over to the `regression-test-author` agent (passing the PR number or `[CONFIG]` issue number). Report which tests passed, failed or were not run, and confirm the Azure portal report upload status.
