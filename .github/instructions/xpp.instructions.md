---
applyTo: "src/xpp/**"
---
# X++ rules

- Extension-only. Use Chain of Command (`[ExtensionOf(...)]`, `final` class, call `next`), event handlers, and extension elements. See skill `xpp-extension-patterns`.
- Look up every standard element using bounded, progressive-disclosure discovery over `D365_REF_METADATA` via `scripts/Get-XppMetadataView.ps1` or excluded `rg` (skill `xpp-metadata-discovery`). Never call `view` without `view_range` or with `view_range` > 150 lines on any file under `D365_REF_METADATA`, and never invent method signatures.
- Prefix all new elements with `D365_PREFIX`; labels go in the custom label file, never hard-coded strings.
- Write files only under `D365_CUSTOM_METADATA`/`src/xpp`. Never write into reference metadata.
- After each element: compile (skill `xpp-build-validate`) and commit.
- Tests live in a model whose name contains "Test" (skill `xpp-testing`).
