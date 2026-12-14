# Power Platform & Dataverse Solutions

Unpacked Dataverse solutions that pair with the Dynamics 365 Finance and Operations X++ extensions in [`src/xpp/`](../xpp/) and deploy to the **same Unified Developer Experience (UDE) Sandbox**.

## Layout

```text
src/power-platform/
  README.md
  solutions/
    MyFactoryCore/
      src/
        Other/
          Solution.xml
          Customizations.xml
          Relationships.xml
```

- Only **unpacked** solution source lives in Git. Packed `.zip` files are generated in `$env:TEMP` during validation/deployment and are never committed.
- One solution folder per logical Dataverse solution under `src/power-platform/solutions/<SolutionName>/src/`.

## Publisher & Naming Conventions

| Setting | Value |
|---|---|
| Solution `UniqueName` | `MyFactoryCore` |
| Solution `LocalizedName` | `MyFactory Core` |
| Initial `Version` | `1.0.0.0` |
| Source package type | `Unmanaged` (`<Managed>0</Managed>`) |
| Publisher `UniqueName` | `MyFactory` |
| `CustomizationPrefix` | `myf` (matches the X++ `MYF` prefix convention) |
| `CustomizationOptionValuePrefix` | `89600` |

Every custom Dataverse table, column, choice, security role, connection reference, environment variable, Model-Driven App, and Power Automate flow in `MyFactoryCore` must use the `myf_` prefix and option values starting at `896000000`.

## Authoring Workflow & Upstream Skills

Power Platform and Dataverse authoring in this repository follows the upstream Microsoft agent skills:

- **`microsoft/power-platform-skills`** — Power Platform CLI (`pac`) ALM, Power Automate flows, Model-Driven Apps, and environment-safe packaging.
- **`microsoft/Dataverse-skills`** — Dataverse data modeling, custom tables, alternate keys, choices, and security roles.

Reference documentation:
- [Microsoft Power Platform CLI `pac solution` reference](https://learn.microsoft.com/power-platform/developer/cli/reference/solution)
- [SolutionPackager tool overview](https://learn.microsoft.com/power-platform/alm/solution-packager-tool)
- [Business events in Microsoft Power Automate](https://learn.microsoft.com/dynamics365/fin-ops-core/dev-itpro/business-events/business-events-flow)

## Validating and Deploying to the Shared UDE

In a Unified Developer Experience (UDE) Sandbox, Dynamics 365 Finance and Operations and Dataverse run in the same Power Platform environment. Deploy `src/xpp/` (F&O model) and `src/power-platform/` (Dataverse solution) to that single UDE Sandbox so F&O Business Events, Dataverse tables, Power Automate flows, and Model-Driven Apps operate together without cross-tenant bridges.

Run local validation and packing (does **not** deploy by default):

```powershell
pwsh -NoProfile -File scripts\Invoke-PowerPlatformValidateDeploy.ps1
```

Optional Power Apps Checker run:

```powershell
pwsh -NoProfile -File scripts\Invoke-PowerPlatformValidateDeploy.ps1 -RunSolutionChecker
```

Explicit local deployment to your UDE Sandbox (requires `DATAVERSE_URL` in your git-ignored `.env.local` or `-DataverseUrl`, plus an authenticated `pac auth` profile):

```powershell
pwsh -NoProfile -File scripts\Invoke-PowerPlatformValidateDeploy.ps1 -Deploy
```

## Hygiene & Security Rules

1. **No hard-coded environment URLs**: Never commit `https://*.dynamics.com` or `https://*.sharepoint.com` URLs inside unpacked solution XML/JSON. Use Dataverse Environment Variables and Connection References.
2. **No secrets or environment/connection GUIDs**: Never commit client secrets, keys, tokens, tenant IDs, environment IDs, or live connection instance GUIDs.
3. **No `.zip` archives in Git**: `Invoke-PowerPlatformValidateDeploy.ps1` packs exclusively under `$env:TEMP` and cleans up temporary files automatically.
4. **Human-gated shared deployments**: Never deploy to a shared environment without explicit human approval.
