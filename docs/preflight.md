# Preflight

Checked on the author's machine. Rerun `scripts\Test-Prerequisites.ps1` on yours.

| Item | Found | Needed |
| --- | --- | --- |
| OS | Windows 11 Pro | Windows (UDE tools are Windows-only) |
| git | 2.56.1 | any current |
| Node.js | 22.24 | 22.18 or later (Copilot Studio MCP package requires it) |
| PowerShell | 7.6 | 7+ |
| VS Code | 1.149 | recent, with Copilot agent mode |
| gh | 2.106 | any current |
| pac CLI | 2.13.1 | any current |
| ripgrep | 15.0 | metadata discovery |
| Python | 3.13 | optional |
| UDE metadata | three versions extracted | one matching your UDE |
| Dynamics UDE Studio | `.github/extensions/dynamics-ude-studio/` | built-in workspace extension ([ADR 0006](adr/0006-standalone-fno-studio-canvas.md)); Visual Studio / third-party IDE extensions optional |
| actionlint | not installed | optional |

Agent runtime: Copilot SDK in VS Code (Copilot harness). Custom agents accept only `name`, `description` and `tools`; reusable commands are skills because prompt files run only in the deprecated Local harness.
