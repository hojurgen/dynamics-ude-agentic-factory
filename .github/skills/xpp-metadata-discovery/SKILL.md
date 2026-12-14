---
name: xpp-metadata-discovery
description: Find real standard X++ elements (tables, classes, forms, EDTs, enums, extensions) with bounded, progressive-disclosure discovery over reference metadata on disk using scripts\Get-XppMetadataView.ps1 and excluded ripgrep. Use before naming or extending any standard element.
---
# X++ metadata discovery

Never guess element or method names. Search the reference metadata on disk first using bounded, progressive-disclosure queries (zero extra MCP servers, zero vector index).

## Why bounded discovery is mandatory
Standard F&O metadata XML files are massive: `AxForm\SalesTable.xml` is ~1.5 MB (~400K tokens) and `AxTable\SalesTable.xml` is ~824 KB (~211K tokens). Reading whole reference XML files or running unfiltered `rg` searches floods the context window with raw XML and RDL noise. Always start with a small outline and drill down only to the exact schema, signature, control path, or method body you need.

## Hard context-budget guardrails
- **NEVER** call `view` without `view_range` on any file under `D365_REF_METADATA`.
- **NEVER** read more than **150 lines** in a single `view_range` call on reference metadata.
- Prefer `scripts\Get-XppMetadataView.ps1` over raw `view` so output stays within a hard **150-line / 12 KB** stdout cap.

## Layout (verified on a local UDE download)
`<D365_REF_METADATA>\<Package>\<Model>\Ax<Type>\<Element>.xml`, e.g. `ApplicationSuite\Foundation\AxClass\CustPostInvoice.xml`. Other folders: `AxTable`, `AxForm`, `AxDataEntityView`, `AxEdt`, `AxEnum`, `AxQuery`, `AxSecurityPrivilege`, and `Ax<Type>Extension` for extension elements. `<Package>\Descriptor\<Model>.xml` describes a model. `<Package>\XppMetadata\<Model>\Ax<Type>\<Element>.xml` holds pre-parsed reflection metadata (exact method signatures, visibility, and wrappability attributes). Extensions of an element are separate files named like `CustPostInvoice_ApplicationSuite_Extension.xml` (class) or `CustTable.<ExtensionName>.xml` (table).
Custom model: `<D365_CUSTOM_METADATA>\<D365_PACKAGE>\<D365_MODEL>\Ax...`. Extra ISV folders come from `factory.config.yaml` `extra_reference_metadata`.

## Progressive-disclosure workflow (preferred)
Use the read-only helper `scripts\Get-XppMetadataView.ps1` (hard 150-line / 12 KB stdout cap; pass `-MaxLines <N>` only as an escape hatch for genuinely long methods):

1. **First look — Outline** (properties, counts, extensions; for `AxReport`, lists datasets/designs and skips multi-MB RDL blobs):
   ```powershell
   pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Outline -Element <Name> [-Type <AxType>]
   ```
2. **Table schema** (fields, field groups, indexes, relations):
   ```powershell
   pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Schema -Element <Name> -Type AxTable [-Filter "*...*"]
   ```
3. **Method signatures & wrappability** (reads pre-parsed `<Package>\XppMetadata\...` for exact signatures, visibility, and `[Wrappable(false)]`/`[Hookable(false)]`/`[Replaceable]`):
   ```powershell
   pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Methods -Element <Name> -Type <AxType> [-Filter "*...*"] [-WrappableOnly]
   ```
4. **Single method body** (only that method's `<Source><![CDATA[ ... ]]></Source>` body + 1-based XML line range; add `-MaxLines <N>` only if truncated):
   ```powershell
   pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Method -Element <Name> -Type <AxType> -Member <MethodName>
   ```
5. **Form control hierarchy & datasources** (indented control tree + ancestor path for `Parent`/`PreviousSibling` + DataSources):
   ```powershell
   pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Controls -Element <Name> -Type AxForm [-Filter "*...*"] [-MaxDepth 5]
   ```
6. **Existing extensions** (all `Ax*Extension` files and `[ExtensionOf(...)]` CoC classes across reference and custom metadata):
   ```powershell
   pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Extensions -Element <Name>
   ```

## Two-tier `rg` exclusions & direct `rg` recipes
When searching across reference metadata with `rg` (ripgrep), apply these two-tier exclusions:

- **Tier 1 — Always exclude** non-source and duplicate mirror folders on general source `rg` searches:
  ```powershell
  -g "!**/bin/**" -g "!**/AxIgnoreDiagnosticList/**" -g "!**/XppMetadata/**"
  ```
  Zero discoverability loss: `bin` holds `.netmodule` artifacts, `AxIgnoreDiagnosticList` is ~16 MB of BP/compile suppression lists, and `XppMetadata` is a 1:1 reflection mirror.
- **Tier 2 — General non-report content searches** also add `-g "!**/AxReport/**"` so `rg` does not scan 900+ multi-MB embedded RDL files. (SSRS Controller, Contract, and DP X++ classes live in `AxClass/`, which remains searchable.)
- **SSRS Report stories (opt-in `AxReport`):** use filename discovery first, then `Get-XppMetadataView.ps1 -Mode Outline` — never run full-content `rg` or raw `view` over multi-MB RDL blobs:
  ```powershell
  rg --files -g "AxReport/*<Name>*.xml" $env:D365_REF_METADATA
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Outline -Element <ReportName> -Type AxReport
  ```
- **Targeted `XppMetadata` lookups:** when checking signatures or `[Wrappable(false)]`/`[Hookable(false)]`/`[Replaceable]` directly without the script, target `*\XppMetadata\*\Ax*\<Element>.xml` intentionally.
- **Structural `rg` patterns:** prefer multiline method patterns or match caps instead of bare `<Name>...</Name>`, which matches fields, controls, and relations simultaneously:
  ```powershell
  rg -n -U "<Method>\r?\n\s*<Name>validateWrite</Name>" -g "Ax*/*.xml" -g "!**/bin/**" -g "!**/AxIgnoreDiagnosticList/**" -g "!**/XppMetadata/**" -g "!**/AxReport/**" $env:D365_REF_METADATA
  rg -n -m 5 "<Name>AccountNum</Name>" -g "AxTable/CustTable.xml" -g "!**/XppMetadata/**" $env:D365_REF_METADATA
  ```

Common bounded `rg` recipes:
- Find an element by name: `rg --files -g "CustPostInvoice*.xml" -g "!**/bin/**" -g "!**/AxIgnoreDiagnosticList/**" -g "!**/XppMetadata/**" $env:D365_REF_METADATA`
- Find who already extends an element: `rg --files -g "*CustTable*Extension*" -g "!**/bin/**" -g "!**/AxIgnoreDiagnosticList/**" -g "!**/XppMetadata/**" $env:D365_REF_METADATA`
- Find delegates and events in a class: `rg -n "delegate " -g "AxClass/<Class>.xml" -g "!**/XppMetadata/**" $env:D365_REF_METADATA`
- If reading raw XML around an `rg -n` hit, use `view` with a `view_range` of **≤ 150 lines** (or use `-Mode Method` instead).

## Multi-element subagent isolation
When a story spans **3+ large standard elements** (e.g. `SalesTable`, `SalesLine`, `SalesTableType`, `AxForm\SalesTable`) and subagent delegation is available, delegate discovery to a read-only `explore` subagent with a strict **≤ 60-line structured fact-sheet return contract**:
- Verified disk paths (package/model/type/file)
- Exact method signatures and parameter/return types
- Wrappability/hookability attributes (`[Wrappable(false)]`, `[Hookable(false)]`, `[Replaceable]`)
- Relevant field EDTs, relations, and indexes
- Form control ancestor paths (`Parent`/`PreviousSibling`) and datasource names
- **Zero raw XML** in the returned summary

## Rules
- Narrow with `-g` globs and a type folder; the full tree has thousands of files per model.
- Record every element you rely on (path and name) in the Technical Design Document (TDD) or PR description.
- Reference metadata is read-only. Copy from it, never edit it.
- If nothing is found, say so and ask; do not invent. Check the Microsoft Learn page for the area before concluding it is missing.
