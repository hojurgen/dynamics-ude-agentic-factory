---
name: setup-workspace
description: Guided, interactive local setup - checks prerequisites, finds the UDE metadata, asks for package/model/prefix/label file and writes the git-ignored .env.local. Run first on a new machine.
argument-hint: ""
---
# Setup workspace

Be interactive: ask with a form, one topic at a time; propose a detected default for every question.

0. **Template identity & GitHub labels (first run on a fresh template clone):** Check whether `src/power-platform/solutions/MyFactoryCore` or `MyFactory` placeholders still exist. If so, ask for the team's `FactoryName` (e.g. `ContosoFactory`), 2–5 letter lowercase `Prefix` (e.g. `cnt`), and `DisposablePrefix` (e.g. `cnt-rel-`), then run:
   ```powershell
   pwsh -NoProfile -File scripts\Initialize-FactoryIdentity.ps1 -FactoryName <FactoryName> -Prefix <Prefix> -DisposablePrefix <DisposablePrefix> -SyncGitHubLabels
   ```
   `-SyncGitHubLabels` bootstraps the 7 canonical GitHub workflow labels (`spec-in-review`, `tdd-request`, `tdd-in-review`, `tdd-approved`, `config-only`, `release`, `teardown-ude`), which GitHub's **Use this template** does not copy automatically.
1. Ask whether this developer machine targets **Full Stack (F&O X++ + Power Platform)** (`-Profile All`, default) or **Power Platform / CE only** (`-Profile PowerPlatformOnly`). Run `pwsh scripts/Test-Prerequisites.ps1 -Profile <Profile> -Json` and show the table. Stop and explain how to fix any `Fail` (Windows, VS Code 1.101+, built-in Dynamics UDE Studio at `.github/extensions/dynamics-ude-studio/extension.mjs`, `git`, `rg`, `gh`, `az`, `pac`, Node 22.18+ for the Copilot Studio MCP server, plus SQL LocalDB / 16 GB free / UDE metadata for `All`).
2. *(Full Stack only; skip for `PowerPlatformOnly`)* The script lists detected UDE metadata folders (`%LOCALAPPDATA%\Microsoft\Dynamics365\<ApplicationVersion>\PackagesLocalDirectory` with models extracted) and UDE tool configs. Ask which to use as `D365_REF_METADATA`; it must match the UDE's application version. If none is extracted or none matches, ask for the UDE's Dataverse URL and run `pwsh scripts/Get-UdeMetadata.ps1 -DataverseUrl <url>` (after `az login`); it reads the version, downloads and extracts the matching metadata and prints the folder.
3. Confirm the target development environment is a **Sandbox**-type UDE or Dataverse Sandbox / Developer environment (ask; the repo cannot see it). A Trial type does not work for UDEs.
4. *(Full Stack only)* Ask for `D365_CUSTOM_METADATA`, `D365_PACKAGE`, `D365_MODEL`, `D365_PREFIX`, `D365_LABEL_FILE`, and any extra ISV reference folders.
5. Ask for Power Platform & Release settings (proposing defaults): `PP_PUBLISHER`, `PP_PREFIX`, `PP_SOLUTION`, `DATAVERSE_URL` (the developer's local UDE/Sandbox Dataverse URL), and `BASE_ENVIRONMENT_ID` (optional Base environment identifier used when provisioning Release Disposable UDEs). Keep all environment URLs and IDs strictly in git-ignored `.env.local`.
6. Show the values and ask for confirmation, then write `.env.local` from `.env.example`. Never write secrets into the repo; never commit `.env.local`.
7. Offer to install the official upstream Microsoft skill plugins locally (not vendored in git):
   - **Microsoft Power Platform & Dataverse plugins** ([`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) + [`microsoft/Dataverse-skills`](https://github.com/microsoft/Dataverse-skills), which also contribute the `flowagent`, `canvas-authoring`, and `dv-connect` Dataverse MCP tools):
     ```powershell
     iwr https://raw.githubusercontent.com/microsoft/power-platform-skills/main/scripts/install.js -OutFile install.js; node install.js --include-dataverse; del install.js
     ```
   - **Optional Microsoft Work IQ MCP plugin** (read-only Teams transcripts/chats/email context during `/start-tdd`; see `docs/mcp-catalog.md`):
     ```console
     /plugin marketplace add microsoft/work-iq
     /plugin install workiq@work-iq
     ```
8. Note that no third-party VS Code X++ extension is required (`docs/adr/0006-standalone-fno-studio-canvas.md`): the built-in Agents-window **Dynamics UDE Studio** (`.github/extensions/dynamics-ude-studio/`) + `scripts/Invoke-XppBuildValidate.ps1` + `pac package` (`compile`/`deploy`/`db-sync`) cover daily F&O and Power Platform browsing, validation, and UDE deployment. Visual Studio with Power Platform Tools (or an optional third-party editor extension, with any bundled MCP server disabled) is purely optional for live AOS debugging or SSRS RDL layout.
9. Print the next steps from `docs/runbook.md` (sign in to the Copilot Studio MCP server, run `az login`, open the built-in **Dynamics UDE Studio**, and verify `scripts/Invoke-PowerPlatformValidateDeploy.ps1` / `scripts/Invoke-XppBuildValidate.ps1`).
