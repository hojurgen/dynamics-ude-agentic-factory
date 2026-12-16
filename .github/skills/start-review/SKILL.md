---
name: start-review
description: Start review - pick an open implementation pull request and run the read-only xpp-reviewer agent.
argument-hint: "[pull request number]"
---
# Start review

1. If no number was given, list open pull requests targeting `main` (`[RELEASE]` / `release/*`) or targeting a Release branch (`[IMPL]` / cloud-agent sub-PRs) and ask which one to review.
2. Check out the pull request branch locally (stash or refuse if the working tree is dirty). If canvas tools are available, open **Dynamics UDE Studio** (`canvasId: "dynamics-ude-studio"`, `instanceId: "ude-studio"`, skill `dynamics-ude-studio`) to visually inspect changed elements and quality-gate runs beside chat.
3. Hand over to the `xpp-reviewer` agent. Show its findings summary, blocking items first.
4. Ask whether to post the review to the pull request.
