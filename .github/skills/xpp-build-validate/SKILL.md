---
name: xpp-build-validate
description: Compile X++ and run best-practice checks locally against a UDE using xppc/xppbp from the downloaded metadata, the built-in Dynamics UDE Studio, or pac package (optional Visual Studio fallback). Use after each element and before a pull request.
---
# Build and validate

The tools ship in `<D365_REF_METADATA>\bin`. Flags come from the tools' own `-help` output. The agent path below was verified on 2026-12-10 with `xppc`, `xppbp`, and `LabelC` 7.0.8199.82 (application 10.0.2790.127) against `MyFactory` and `MyFactoryTest`: `AxLabelFile`, `AxEdt`, `AxTableExtension`, `AxFormExtension`, `[ExtensionOf]` Chain of Command classes, and `SysTestCase` classes compiled cleanly (`Errors: 0`) and passed `xppbp -all` (`Errors: 0`, `Warnings: 0`).

## Human path (always valid)
Run `scripts\Invoke-XppBuildValidate.ps1` directly or from the built-in **Dynamics UDE Studio** (*Build & Gates* tab, `.github/extensions/dynamics-ude-studio/`), and use `pac package compile` / `pac package deploy` / `pac package db-sync` for UDE deployment (`docs/adr/0006-standalone-fno-studio-canvas.md`). Visual Studio with Power Platform Tools (or an optional third-party editor extension) remains purely optional for live AOS debugging or SSRS RDL layout; if used, let the IDE create `.rnrproj` and `.sln` and never write them by hand.

## Agent path

Run the reusable build-and-validate script from the repository root:

```powershell
pwsh -NoProfile -File scripts\Invoke-XppBuildValidate.ps1
# Optional flags: -Incremental, -SkipTestModel, -FailOnBpWarnings:$false, -Package <pkg> -Model <model>
```

The script loads missing `D365_*` values from `.env.local`, runs `LabelC.exe` when `AxLabelFile` descriptors exist, compiles with `xppc.exe` (keeping `-output` under `$env:TEMP` and `-compilermetadata` strictly on custom metadata), runs `xppbp.exe -all`, stages and validates the companion `<Package>Test` SysTest model when present, prints a summary table, and removes temporary folders and compiled `Resources\` in a `finally` block.

Underlying commands (for single-element compiles or custom rule filters):

```powershell
$bin = Join-Path $env:D365_REF_METADATA 'bin'
$out = Join-Path $env:TEMP "xppc-$env:D365_PACKAGE"
# Compile a model (about 25 s for a small model; -incremental compiles changed elements only)
& "$bin\xppc.exe" -metadata="$env:D365_CUSTOM_METADATA" -compilermetadata="$env:D365_CUSTOM_METADATA" `
  -referenceFolder="$env:D365_REF_METADATA" -modelmodule="$env:D365_PACKAGE" `
  -output="$out" -log="$out.log" -incremental
"xppc exit: $LASTEXITCODE"; Get-Content "$out.log"
# Best-practice checks for the model
& "$bin\xppbp.exe" -metadata="$env:D365_CUSTOM_METADATA" -module="$env:D365_PACKAGE" -model="$env:D365_MODEL" `
  -packagesRoot="$env:D365_REF_METADATA" -compilerMetadata="$env:D365_CUSTOM_METADATA" -all
```
- `-compilermetadata` must be the custom metadata folder: `xppc` writes `<Package>\XppMetadata` there (git-ignored). Pointing it at `D365_REF_METADATA` writes into the reference metadata, which is read-only. References resolve through `-referenceFolder`; add one `-referenceFolder` per extra ISV folder.
- Keep `-output` outside the repository. Deployable packages come from `pac package compile` / `pac package deploy` (or an optional Visual Studio build).
- The console prints "compilation completed" even when the build fails. Judge the result by the exit code (`0` success, `1` errors) and the `-log` file: each problem is a `Compile Error:` or `... Warning:` line, followed by `Errors: n` and `Warnings: n`.
- Baseline: every build that references Application Suite reports one `ExternalReference Warning` about the missing assembly `Microsoft.Dynamics.Commerce.Runtime.Entities.AttributeBasedPricing`. It comes from the reference metadata, not from our code; ignore it.
- `-modelmodule` names the module (package) to compile; `-classes=`, `-tables=`, `-forms=` narrow the compile.
- `xppbp` returns exit code `0` even with warnings. Read the `BestPractices Warning:` lines and the `Warnings: n` / `Errors: n` totals. Use `-rules=Rule1;Rule2` instead of `-all` to narrow, or `class:<Name>` for one element. `-TreatWarningsAsErrors="Moniker1,..."` is available on both tools.
- **Custom label files:** Compile `AxLabelFile` resources with `LabelC.exe` before running `xppbp` so custom `@<LabelFileId>:<LabelId>` references resolve without `BPXmlDoc`/`LabelNotFound` warnings; keep compiled `Resources\` artifacts out of git (clean up or keep output under `$env:TEMP`).
- **Companion SysTest models:** When compiling `<Package>Test` with `xppc`, stage the compiled main-model assembly under a temp `<StageRoot>\<Package>\bin\` directory and pass `-referenceFolder="$stageRoot"` alongside `-referenceFolder="$env:D365_REF_METADATA"` and `-referenceFolder="$env:D365_CUSTOM_METADATA"` so the referenced custom module assembly resolves without warnings.
- Report the actual output. Zero errors and no new BP warnings for new elements is the bar.

## Deploy and synchronize (human only)
A UDE runs tests and the application in the cloud, so code must be deployed first (`pac package compile --package-type erp`, `pac package deploy --package-type erp`, and `pac package db-sync` for table changes; or optionally via Visual Studio with Power Platform Tools). Agents never deploy. See [Workflow to write, deploy, debug, and troubleshoot X++ code](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-innerloop).
Do not change or deploy system modules.
