# Agent Evaluation Harness — Golden Tasks

Lightweight, deterministic grading harness for comparing AI models or skill versions against the same synthetic Dynamics 365 F&O and Power Platform tasks — with zero external or paid harness dependencies.

## Golden Tasks

| Task ID | File | Platform | What It Tests |
| --- | --- | --- | --- |
| `GT-01` | `GT-01-xpp-coc-validation.task.json` | F&O | Extension-only `AxEnum` + `AxTableExtension` + `final` CoC `_Extension` class (`next validateWrite()`), `@LabelFile:*` labels, `SysTestCase`, zero `.rnrproj`/`.sln` |
| `GT-02` | `GT-02-pp-solution-security.task.json` | Power Platform | Unpacked Dataverse custom table, Environment Variable definition, Business Unit (`Local`) Security Role (zero `Global` write/delete), zero `.dynamics.com` URLs or non-zero GUIDs |
| `GT-03` | `GT-03-cross-platform-ai-readiness.task.json` | Both | `[McpAiDescriptionProviderAttribute]` (`McpIAiDescriptionBuilder`, `<= 1500` entity / `<= 500` field chars) + `AxSkills/<Skill>/SKILL.md` YAML frontmatter |
| `GT-04` | `GT-04-config-only-standard-fit.task.json` | Config-Only | Standard-fit configuration story with zero X++ or Dataverse schema edits and a Playwright `TC-*` spec referencing the story ID |

## Compare Two Models or Skill Versions in 3 Commands

```powershell
# 1. Inspect available golden tasks and their prompts
pwsh -NoProfile -File scripts\Invoke-AgentEval.ps1 -List

# 2. Grade each candidate output directory (run the task prompt with Model A and Model B first)
pwsh -NoProfile -File scripts\Invoke-AgentEval.ps1 -TaskId GT-01 -SubmissionPath .\runs\model-a\GT-01 -ModelLabel "model-a" -OutReport .\runs\model-a-GT-01.json
pwsh -NoProfile -File scripts\Invoke-AgentEval.ps1 -TaskId GT-01 -SubmissionPath .\runs\model-b\GT-01 -ModelLabel "model-b" -OutReport .\runs\model-b-GT-01.json

# 3. Print the side-by-side comparison scoreboard
pwsh -NoProfile -File scripts\Invoke-AgentEval.ps1 -CompareReports .\runs\model-a-GT-01.json,.\runs\model-b-GT-01.json
```

### Tips
- Pass `-SkillVersion "v2"` alongside `-ModelLabel` to compare two revisions of a skill using the same model.
- Pass multiple reports across all 4 tasks to `-CompareReports` (`model-a-GT-01.json,...,model-b-GT-04.json`) to render a full multi-task scoreboard automatically.
- Add `-Json` to `-List`, `-TaskId`, or `-CompareReports` for machine-readable output.
- Keep `runs/` git-ignored or outside the repository; never commit customer data, live URLs, or tenant GUIDs.
