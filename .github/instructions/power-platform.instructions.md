---
applyTo: "src/power-platform/**"
---
# Power Platform rules

- Keep all unpacked Dataverse solutions under `src/power-platform/solutions/<SolutionName>/src/` (default solution `MyFactoryCore`, publisher `MyFactory`, prefix `myf`). Never leave unmanaged customizations outside a tracked solution.
- Use the installed upstream Microsoft plugins (`microsoft/power-platform-skills` and `microsoft/Dataverse-skills`) and `pac solution` CLI alongside skill `power-platform-patterns`.
- Never hard-code environment URLs, connection IDs, tenant or environment GUIDs, host names, or secrets in solution XML/JSON — always use Environment Variables and Connection References.
- Never commit packed `.zip` solution archives or generated build artifacts; keep only unpacked source files under `src/`.
- After changes, validate with `pwsh scripts/Invoke-PowerPlatformValidateDeploy.ps1` and commit one logical component per commit referencing `<StoryId>` (for example `US-0042`).
