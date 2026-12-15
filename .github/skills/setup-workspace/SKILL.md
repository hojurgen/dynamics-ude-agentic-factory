---
name: setup-workspace
description: Guided, interactive local setup - checks prerequisites, finds the UDE metadata, asks for package/model/prefix/label file and writes the git-ignored .env.local. Run first on a new machine.
argument-hint: ""
---
# Setup workspace

Be interactive: ask with a form, one topic at a time; propose a detected default for every question.

1. Run `pwsh scripts/Test-Prerequisites.ps1 -Json` and show the table. Stop and explain how to fix any `Fail` (Windows, VS Code 1.101+, built-in Dynamics UDE Studio at `.github/extensions/dynamics-ude-studio/extension.mjs`, `pac`, SQL LocalDB, 16 GB free, Node 22.18+ for the Copilot Studio MCP server).
2. The script lists detected UDE metadata folders (`%LOCALAPPDATA%\Microsoft\Dynamics365\<ApplicationVersion>\PackagesLocalDirectory` with models extracted) and UDE tool configs. Ask which to use as `D365_REF_METADATA`; it must match the UDE's application version. If none is extracted or none matches, ask for the UDE's Dataverse URL and run `pwsh scripts/Get-UdeMetadata.ps1 -DataverseUrl <url>` (after `az login`); it reads the version, downloads and extracts the matching metadata and prints the folder.
3. Confirm the environment is a **Sandbox**-type UDE (ask; the repo cannot see it). A Trial type does not work.
4. Ask for `D365_CUSTOM_METADATA`, `D365_PACKAGE`, `D365_MODEL`, `D365_PREFIX`, `D365_LABEL_FILE`, and any extra ISV reference folders.
5. Ask for Power Platform & Release settings (proposing defaults): `PP_PUBLISHER` (`MyFactory`), `PP_PREFIX` (`myf`), `PP_SOLUTION` (`MyFactoryCore`), `DATAVERSE_URL` (the developer's local UDE Dataverse URL), and `BASE_ENVIRONMENT_ID` (optional Base environment identifier used when provisioning Release Disposable UDEs). Keep all environment URLs and IDs strictly in git-ignored `.env.local`.
6. Show the values and ask for confirmation, then write `.env.local` from `.env.example`. Never write secrets into the repo; never commit `.env.local`.
7. Offer an optional step to install the official upstream Microsoft Power Platform & Dataverse skill plugins from [`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) with `--include-dataverse` (which also installs [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills)) for local agent authoring under `src/power-platform/`, plus the optional official Microsoft **Work IQ plugin** (`/plugin marketplace add microsoft/work-iq` → `/plugin install workiq@work-iq`) if the developer wants `tdd-author` to pull Teams meeting transcripts, chats, or emails during `/start-tdd` (see `docs/mcp-catalog.md`).
8. Note that no third-party VS Code X++ extension is required (`docs/adr/0006-standalone-fno-studio-canvas.md`): the built-in Agents-window **Dynamics UDE Studio** (`.github/extensions/dynamics-ude-studio/`) + `scripts/Invoke-XppBuildValidate.ps1` + `pac package` (`compile`/`deploy`/`db-sync`) cover daily F&O and Power Platform browsing, validation, and UDE deployment. Visual Studio with Power Platform Tools (or an optional third-party editor extension, with any bundled MCP server disabled) is purely optional for live AOS debugging or SSRS RDL layout.
9. Print the next steps from `docs/runbook.md` (sign in to the Copilot Studio MCP server, open the built-in **Dynamics UDE Studio**, and run `scripts/Invoke-XppBuildValidate.ps1` to verify the build).
