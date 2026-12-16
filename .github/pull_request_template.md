## What
<!-- Final Release PR into main: "[RELEASE] <ReleaseId>" | Sub-PR into release/*: "[IMPL] <StoryId> ..." | Evergreen ADR/Glossary PR: "[ADR] <StoryId> ..." -->

## Links & Auto-Close
<!-- IMPORTANT: GitHub only auto-closes issues on merge into the default branch (`main`).
     - Final Release PR (`release/*` -> `main`): list `Closes #<n>` for the Release issue and EVERY included `[TDD]` / `[CONFIG]` issue.
     - Sub-PR into `release/<ReleaseId>`: use `Refs #<n>` instead of `Closes #<n>`. -->
- Release Issue: Closes #
- Included `[TDD]` / `[CONFIG]` Issue(s): Closes #

## Verification (state what ran and what did not)
- [ ] X++ compiled (`Invoke-XppBuildValidate.ps1` / `xppc`) & `xppbp` clean (or N/A for PP-only / `config-only`)
- [ ] Power Platform hygiene & pack clean (`Invoke-PowerPlatformValidateDeploy.ps1`) (or N/A for F&O-only / `config-only`)
- [ ] SysTest and/or Playwright regression tests (`npm run test:cloud`) passed — required for `[CONFIG]` changes too
- [ ] Pre-PR 4-part version synced (`Set-ReleaseVersion.ps1`) on final Release PR into `main`
- [ ] Not run, with reason:

## Checklist
- [ ] Extension-only, no reference metadata changed (and zero code/schema edits for `config-only` issues)
- [ ] No secrets, identifiers, URLs, or customer data
