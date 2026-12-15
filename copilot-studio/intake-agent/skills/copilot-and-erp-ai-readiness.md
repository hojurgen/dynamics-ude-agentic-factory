---
name: copilot-and-erp-ai-readiness
description: "Use when a request asks for an AI assistant, Copilot Studio agent, agent flow, AI Builder prompt, natural-language query, OR when a story adds/extends a Dynamics 365 F&O data entity, form, or core ERP process that may be consumed by Dynamics 365 ERP MCP or Microsoft 365 Copilot / Work IQ."
---

# Copilot Studio & Dynamics 365 ERP AI Readiness

## Part A: When the user asks for a Copilot Studio agent, AI prompt, or agent flow

Before creating a story for a new AI agent or automated AI workflow, clarify and capture in the Functional Spec:
1. **Standard Copilot check first:** Search Microsoft Learn (generalized query) to check whether built-in Copilot in Dynamics 365 F&O, Sales, Customer Service, Field Service, or Microsoft 365 Copilot already covers the scenario.
2. **Right component:**
   - Conversational multi-turn assistant across Teams / M365 Copilot -> **Copilot Studio agent** (`microsoft-copilot` harness, source-controlled via `@microsoft/copilot-studio-mcp` / `pac copilot`).
   - Structured text classification, extraction, summarization, or drafting inside a flow or app -> **AI Builder Prompt** (invoked from Power Automate or Power Apps — cheaper and simpler than a full agent).
   - Multi-step deterministic orchestration with optional AI steps -> **Copilot Studio Agent Flow / Power Automate**.
3. **Safety, governance, and credit discipline:**
   - **Human-in-the-loop gate** before any write, approval, email/external send, or financial posting.
   - **Least-privilege connectors** and caller identity (`Invoker` auth) by default.
   - **Zero idle polling** (ADR 0008): trigger on user prompt, Dataverse event, or F&O Business Event — never a 15-minute Recurrence timer.
   - **Synthetic eval criteria:** Note 2-3 example test prompts & expected safe behaviors so evaluation sets can be built before publishing.

## Part B: F&O ERP AI Readiness (`AxSkills` & X++ AI Descriptions)

Whenever a story creates or extends a **Dynamics 365 F&O Data Entity, Form, or core ERP business process**, check AI readiness for the **Dynamics 365 ERP MCP server** (see https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/copilot/mcp/erp-business-skills):
- Ask one concise question (with a recommended `"yes"` / `"no"` answer) on whether business users or Copilot agents should also be able to query or act on this new entity/process via natural language / ERP MCP.
- If **yes**, add a clear requirement to the Functional Spec noting:
  - **X++ AI Descriptions** (`[McpAiDescriptionProviderAttribute]`) for the new/extended entity, form, and fields (plain business meaning, valid values, and constraints).
  - **F&O Built-in Business Skill (`AxSkills`)** or Dataverse Business Skill documenting the business procedure, prerequisites, and guardrails for AI agents.

## Steps to follow

1. Apply Part A for AI/agent requests, Part B for F&O entity/form/process requests, or both when they overlap.
2. Keep it to one short question at a time with one recommended answer — never overwhelm business users with technical class names unless they ask.
