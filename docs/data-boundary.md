# Data boundary

| Zone | May hold | Must not hold |
| --- | --- | --- |
| Tenant (intake agent, Base environment, Disposable UDEs) | Requester conversation context, standard-fit notes; synthetic/demo data and custom F&O + Power Platform metadata in the Base environment and `ude-rel-*` Disposable UDEs | Production customer data, personal data in UDEs, credentials in metadata |
| GitHub (repo, issues & OIDC/FIC lifecycle workflows) | Sanitized specs and issue-hosted Technical Design Documents (`[TDD]` issues), X++ extensions (`src/xpp/`), unpacked Power Platform solution metadata (`src/power-platform/solutions/MyFactoryCore/src/`), tests, glossaries, ADRs, non-secret workflow YAML; tenant/app/Base environment IDs only in GitHub Environment variables/secrets (never committed to git) | Customer names, tenant or environment identifiers/URLs in git, subscription IDs, hosts, client secrets, real data, Power Platform connection credentials |
| Developer machine | Reference metadata, UDE session, local `.env.local`, local `dv-connect` Dataverse MCP registration (`DATAVERSE_URL`), git-ignored F&O auth state | Anything in the repo that is listed in the GitHub column |
| Azure App Testing (Playwright Workspaces & linked Azure Storage) | Synthetic test runs, HTML test reports, Playwright traces and screenshots (within the workspace's chosen Azure region) | Customer or production data, real user credentials, personal data |

Rules:

- Specs are sanitized before they reach GitHub (enforced by `spec-sanitization-and-quality-bar` in `copilot-studio/intake-agent/skills/`). A human Product Owner reviews every `spec-in-review` issue before approving it to `tdd-request`.
- Tenant ID, admin account, `DATAVERSE_URL`, `BASE_ENVIRONMENT_ID`, environment URLs and Playwright workspace URL live only in git-ignored `.env.local` or protected GitHub Actions Environment settings — never in committed files, `.mcp.json`, `.vscode/mcp.json`, or unpacked `src/power-platform/` solution files.
- Disposable UDE workflows (`provision-release-ude.yml`, `teardown-release-ude.yml`) use secretless GitHub OIDC + Entra FIC tokens ([Learn](https://learn.microsoft.com/power-platform/alm/tutorials/github-actions-oidc-fic)) and never store long-lived client secrets.
- The **Base environment** used for Transactionless `FullCopy` into Disposable UDEs must hold strictly synthetic or sanitized demo data so every copied Disposable UDE stays within the synthetic data boundary.
- Test data is synthetic. Playwright tests never use production data, and reports/traces uploaded to Azure Storage contain only synthetic UDE state.
- Reference metadata from a UDE is not committed. Check ISV and Microsoft license terms before sharing it with any agent.
