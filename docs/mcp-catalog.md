# Official Microsoft Dynamics 365 & Power Platform MCP Catalog

This catalog maps the official Microsoft **Model Context Protocol (MCP)** servers across Dynamics 365, Power Platform, and Microsoft 365 — separating **Developer Inner-Loop MCPs** (connected to VS Code / coding agents) from **Business-Runtime MCPs** (attached as tools to Copilot Studio / Foundry business agents built by this factory).

> **Hard Policy (ADR 0001 / ADR 0004):** Only official Microsoft MCP servers are permitted. Never hardcode tenant or environment URLs into committed `.mcp.json` or `.vscode/mcp.json` files — environment-scoped servers are registered locally per developer machine against `.env.local`.

---

## 1. Developer Inner-Loop MCP Servers (VS Code & Coding Agents)

| MCP Server | How It Is Configured | Scope & Purpose | Official Learn Docs |
| :--- | :--- | :--- | :--- |
| **`microsoft-learn`** | Committed in `.mcp.json` / `.vscode/mcp.json` (`https://learn.microsoft.com/api/mcp`) | Grounded Microsoft documentation, standard-fit checks, API/CLI contracts | [Microsoft Learn MCP](https://learn.microsoft.com/api/mcp) |
| **`github`** | Committed in `.mcp.json` / `.vscode/mcp.json` (`https://api.githubcopilot.com/mcp/`) | Issue-hosted TDDs (`[TDD]`), Releases (`[RELEASE]`), pull requests, code reviews | [GitHub MCP Server](https://github.com/github/github-mcp-server) |
| **`copilot-studio`** | Committed in `.mcp.json` / `.vscode/mcp.json` (`npx -y @microsoft/copilot-studio-mcp@latest`) | Copilot Studio agent & workflow authoring, evaluations, troubleshooting, and Copilot Credit monitoring | [Connect to Microsoft Copilot Studio with MCP](https://learn.microsoft.com/en-us/microsoft-copilot-studio/agents-experience/copilot-studio-mcp) |
| **`dataverse`** | Registered **locally per machine** via `dv-connect` (`microsoft/Dataverse-skills`) using `DATAVERSE_URL` | Live Dataverse metadata, FetchXML/OData, solution checks, and Dataverse Business Skills | [Business Applications in Work IQ](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/business-applications-work-iq) |
| **`flowagent` & `canvas-authoring`** | Provided by the installed `microsoft/power-platform-skills` Copilot plugin | Live Power Automate flow creation/debugging and Canvas App `.pa.yaml` coauthoring | [`microsoft/power-platform-skills`](https://github.com/microsoft/power-platform-skills) |
| **Dynamics 365 ERP MCP** *(Optional Local Verification)* | Registered **locally per machine** against your Sandbox UDE `FNO_BASE_URL` (never commit URLs) | Live verification of custom `[McpAiDescriptionProviderAttribute]` (`data_get_entity_metadata`, `form_open_menu_item`) and built-in `AxSkills` (`iq_read_skill`) | [Use MCP for finance and operations apps](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/copilot-mcp) |
| **Work IQ MCP Plugin** *(Optional Local Opt-in)* | Installed locally via GitHub Copilot plugin (`/plugin marketplace add microsoft/work-iq` → `/plugin install workiq@work-iq`; endpoint `https://workiq.svc.cloud.microsoft/mcp`, Entra OAuth) | Opt-in **read-only** retrieval (`retrieve`, `ask`, `fetch`) of Teams meeting transcripts/recaps, emails, Teams chats, and docs during `/start-tdd` (`tdd-author`) to detect post-intake stakeholder clarifications and propose sanitized **Spec amendments** | [Connect GitHub Copilot CLI to Work IQ MCP](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/quickstart/github-copilot-cli) · [Work IQ MCP overview](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/overview) |

---

## 2. First-Party Business-Runtime MCP Servers (For Business Agents Built in Copilot Studio / Foundry)

When designing a business story (`Target platform = Power Platform | Both` or a Copilot Studio business agent under `src/power-platform/agents/`), prefer attaching these official Microsoft MCP connectors over building custom OData/REST connectors:

| Official Microsoft MCP Server | Capabilities & Typical F&O / Power Platform Scenarios | Official Learn Docs |
| :--- | :--- | :--- |
| **Dynamics 365 ERP MCP** *(Finance, Supply Chain, ERP, ERP Analytics)* | Dynamic access to F&O Data Entities, Forms, Business Logic Actions, **Built-in & Custom Business Skills**, and **X++ AI Descriptions** (plus Analytics MCP for BI insights) | [Use MCP for finance and operations apps](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/copilot-mcp) · [Business skills](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/mcp/erp-business-skills) · [AI descriptions](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/mcp/mcp-ai-descriptions) |
| **Microsoft Dataverse MCP** | Direct environment-specific Dataverse tables, Virtual Tables (`mserp_*`), Custom APIs, and Dataverse Business Skills | [Dataverse Business skills](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/data-platform-business-skill-overview) · [Dataverse semantic model](https://learn.microsoft.com/en-us/power-apps/maker/data-platform/semantic-model-overview) |
| **Dynamics 365 Sales MCP** | Accounts, Leads, Opportunities, Sales Qualification & Opportunity Agent tools (usable in Copilot Studio and VS Code) | [Sales MCP overview](https://learn.microsoft.com/dynamics365/sales/model-context-protocol-sales-overview) · [Connect agents to Sales MCP](https://learn.microsoft.com/dynamics365/sales/connect-agents-to-model-context-protocol) |
| **Dynamics 365 Customer Service & Contact Center MCP** | Cases, knowledge articles, queues, routing, and privilege-enforced service actions | [Customer Service MCP tools overview](https://learn.microsoft.com/en-us/dynamics365/customer-service/develop/mcp-tools-overview) · [Configure Customer Service MCP](https://learn.microsoft.com/dynamics365/customer-service/administer/configure-customer-service-mcp-server) |
| **Dynamics 365 Field Service MCP** | Work orders, bookings, resource scheduling, assets, and technician workflows | [Field Service agent MCP tools](https://learn.microsoft.com/dynamics365/field-service/service-agent-mcp-tools-overview) |
| **Dynamics 365 Customer Insights (Data & Journeys / Marketing) MCP** | Unified customer profiles, segments, measures, AI insights, and Marketing journey capabilities | Search Learn: *"Use tools in the Customer Insights MCP Server"* |
| **Microsoft Fabric & Kusto (ADX) MCP** | Lakehouse / OneLake analytics and KQL queries (natural companion to F&O Synapse/Fabric Link) | Copilot Studio Built-in MCP Catalog |
| **Microsoft 365 Work IQ MCP Suite** | Outlook Mail & Calendar, Teams, SharePoint & OneDrive, SharePoint Lists, Word, User Profile, M365 Search | [Work IQ MCP Tool reference](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/tool-reference) |

---

## 3. Verifying Custom F&O AI Descriptions & Business Skills Live Against Your UDE

1. Enable the **(Preview) Business skills** and **Dynamics 365 ERP MCP** prerequisites in your Sandbox UDE's **Feature management** workspace ([Learn: ERP MCP prerequisites](https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/copilot-mcp#prerequisites)).
2. Deploy your X++ package containing `[McpAiDescriptionProviderAttribute]` providers and `AxSkills\<Skill>\SKILL.md` elements (`pac package compile` → `deploy` → `db-sync Full`).
3. Verify locally inside **Dynamics UDE Studio**:
   - Open **F&O Application Explorer** → select your entity/form → check the **AI Readiness** card (character budgets `<= 1,500` entity / `<= 500` field).
   - Open **Live Business Skills Catalog** (queries `McpBusinessSkills` OData on your UDE) to confirm `Source = Built-in` and zero `Built-in (modified)` drift.
4. Connect a local MCP client (or Copilot Studio draft agent) to your UDE's Dynamics 365 ERP MCP endpoint and test:
   - `data_get_entity_metadata` on your entity's `PublicCollectionName` → confirm `AiDescription` and `Fields.<Field>.AiDescription` appear.
   - `form_open_menu_item` → confirm `Context.FormAiDescription` appears.
   - Positive & negative natural-language prompts → confirm `iq_read_skill` retrieves your skill when expected and ignores it for unrelated requests.

---

## 4. Optional Local Setup: Work IQ MCP Plugin for Stakeholder-Aware TDDs (`/start-tdd`)

When a developer discusses a story with business users over Teams or email after the initial Spec was opened, the official **Work IQ MCP plugin** lets `tdd-author` check recent meeting transcripts/recaps, Teams messages, emails, and shared Word docs before grilling — **strictly opt-in and read-only**.

1. Install the official plugin locally in GitHub Copilot CLI (per [Microsoft Learn](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/quickstart/github-copilot-cli)):
   ```console
   /plugin marketplace add microsoft/work-iq
   /plugin install workiq@work-iq
   ```
2. Restart Copilot CLI / VS Code and complete the Microsoft Entra ID browser sign-in (`https://workiq.svc.cloud.microsoft/mcp` — multi-tenant endpoint, zero tenant GUIDs committed to `.mcp.json`).
3. Verify `/mcp` shows `workiq` and `/skills` shows `workiq`. Ensure Teams **transcription** is enabled for stakeholder meetings (Work IQ indexes transcripts/recaps, not raw audio/video streams).
4. **Factory guardrails enforced by `tdd-author`:**
   - **Opt-in at Step 1:** `tdd-author` asks before querying Work IQ and gracefully skips if not installed or declined.
   - **Read-only only:** Uses `retrieve` (`capabilities: ["Meetings", "Email", "TeamsMessages", "OneDriveAndSharePoint"]`), `ask`, and read `fetch` only — never mutation tools (`create_entity`, `update_entity`, `delete_entity`, `do_action`).
   - **Untrusted-content & zero-leak sanitization:** Relies on [Work IQ untrusted-content sanitization](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/tool-reference#untrusted-content-sanitization) and strips all speaker names, emails, customer/vendor names, real amounts, and Teams/SharePoint URLs before posting anything to GitHub (anonymous provenance only, e.g., *"Stakeholder alignment call (YYYY-MM-DD)"*).
   - **Spec Delta Gate:** Minor clarifications go into `### Stakeholder Clarifications & Spec Amendments`; material scope changes are flagged as a sanitized **Proposed Spec Amendment** requiring **Product Owner re-confirmation**.
