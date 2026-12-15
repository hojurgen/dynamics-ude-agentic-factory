---
name: start-implementation
description: Start implementation - pick an open Release issue and run the xpp-implementer agent against the linked approved Technical Design Documents.
argument-hint: "[issue number]"
---
# Start implementation

1. If no issue number was given, list open issues labelled `release` and ask which one.
2. Verify `D365_*` values exist in `.env.local` (else run `/setup-workspace`), that the UDE metadata folder exists, and that every linked `[TDD]` issue is approved (`tdd-approved`).
3. Show the stories and linked `[TDD]` issue numbers; ask the developer to confirm before any file is written. If canvas tools are available, open **Dynamics UDE Studio** (`canvasId: "dynamics-ude-studio"`, `instanceId: "ude-studio"`, skill `dynamics-ude-studio`) so each created element and build/BP gate syncs live beside chat.
4. Hand over to the `xpp-implementer` agent targeting the `release/<ReleaseId>` branch. Report the pull request, blocked tasks and what was not verified.
