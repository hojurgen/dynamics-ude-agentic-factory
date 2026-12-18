# Dynamics 365 & Power Platform Software Factory

A human-in-the-loop change-request flow for Dynamics 365 Finance & Operations and Microsoft Power Platform (including Dynamics 365 Customer Engagement). A business user's request becomes a sanitized spec, a technical design, and a reviewed implementation grouped into a **Release** with its own **Disposable UDE**, with a developer gating every step.

## Language

### Intake

**Story**:
A business user's change request, captured and sanitized by the **Intake agent** directly into a GitHub issue awaiting **Spec approval**.
_Avoid_: Ticket, requirement, request

**StoryId**:
The stable identifier of a **Story**, formatted `US-` plus the GitHub issue number zero-padded to four digits (for example `#42` → `US-0042`).
_Avoid_: Ticket number, raw issue number

**Target platform**:
Which workload(s) a **Story** and its **Spec** require inside the shared environment: Finance & Operations, Power Platform, or Both.
_Avoid_: Stack, app type

**Intake agent**:
The Copilot Studio agent that interviews the business user, checks standard F&O and Power Platform fit and similar **Stories** on GitHub, strips sensitive data, and opens a sanitized GitHub issue awaiting **Spec approval**.
_Avoid_: Chatbot, bot

**Standard fit**:
The outcome of checking a **Story** against standard F&O and Power Platform capabilities through Microsoft Learn: Standard, Configuration, Gap, or Unknown.
_Avoid_: Fit-gap result

**Near duplicate**:
An existing **Story** judged by the model to describe the same need as a new one, shown to the user with its status before saving. Judged as Exact, Near, or Related at a configurable strictness level.
_Avoid_: Similar ticket

### Spec and design

**Spec**:
The sanitized functional specification with test cases and **Target platform** generated from a **Story**. It contains no personal or customer-identifying data and is the only story-derived content that enters GitHub.
_Avoid_: Requirements document, requirement, functional design

**Sanitization**:
Replacing names, e-mail addresses, customer and vendor names and numbers, addresses, and bank data in a **Story** with roles or placeholders when producing a **Spec**.
_Avoid_: Anonymization, redaction

**Spec approval**:
A human Product Owner reviewing a sanitized **Spec** on its GitHub issue and advancing it from spec review to a **TDD request**.
_Avoid_: Sign-off

**Spec amendment**:
A sanitized change to an already-approved **Spec** discovered during design from post-intake stakeholder conversations, presented for developer confirmation and Product Owner re-confirmation whenever scope or acceptance criteria materially change.
_Avoid_: Scope creep, silent edit

**Config change**:
A tracked standard-fit change satisfied purely through system configuration (zero custom code or schema edits), carrying configuration and rollback steps and verified end-to-end by a **Regression test**.
_Avoid_: Quick tweak, untracked setting

**TDD**:
Technical Design Document: the point-in-time unified design for implementing one **Spec** (covering Finance & Operations, Power Platform, and any cross-platform integration), hosted on its `[TDD]` GitHub issue rather than committed to the evergreen `main` branch. It does not mean test-driven development.
_Avoid_: Technical spec, design doc, test-driven development

**TDD request**:
The GitHub issue of type `tdd-request`, titled `[TDD] <StoryId>`, carrying only the **StoryId**, **Target platform**, and the **Spec**.
_Avoid_: Design ticket

**Release**:
A named bundle of approved **Specs** (and their resulting **TDDs**) that ships together on one release branch, develops and tests against one dedicated **Disposable UDE**, and merges through one release pull request. Replaces the former *Implementation bundle*.
_Avoid_: Implementation bundle, batch, sprint

**Release tag**:
The immutable version marker applied to the main branch when a **Release** merges, paired with a matching four-part version across Finance & Operations and Power Platform artifacts for traceability and promotion.
_Avoid_: Build label, snapshot

### Agents and flow

**Agent step**:
One of TDD authoring, F&O or Power Platform implementation, review, or regression test authoring, started by a developer locally in VS Code or delegated as a **Cloud agent session**. Nothing starts unattended.
_Avoid_: Job, pipeline run

**Cloud agent session**:
An asynchronous agent run on GitHub infrastructure that works on a task, opens a draft pull request targeting a **Release** branch, and is monitored and steered by a developer from VS Code.
_Avoid_: Background bot, CI job

**Start command**:
The reusable skill a developer invokes to begin an **Agent step**.
_Avoid_: Start prompt, prompt file

**Test case**:
A scenario in the **Spec** with an ID; each **Regression test** references one.
_Avoid_: Test script

**Regression test**:
A UI test written from a **Test case**, triggered by a developer against a deployed **UDE**, with results published to a **Playwright workspace**.
_Avoid_: UI test, E2E test

**Status**:
Where a **Story** sits in the single-source-of-truth GitHub lifecycle: `spec-in-review`, `tdd-request`, `tdd-in-review`, `tdd-approved`, `release`, or closed upon Release PR merge (zero polling).
_Avoid_: Stage, phase

### Environments and models

**UDE**:
A unified developer environment: a developer-focused Sandbox hosting both Microsoft Dataverse (Power Platform / Customer Engagement) and Finance & Operations with X++ developer tooling enabled, distinct from a Sandbox used for user acceptance testing.
_Avoid_: CHE, cloud-hosted environment, VHD

**Base environment**:
The protected golden unified environment used as the copy source when provisioning a **Disposable UDE** for a **Release**. It is never deleted by automation.
_Avoid_: Golden box, master env

**Disposable UDE**:
A short-lived **UDE** (or Dataverse Sandbox) provisioned automatically from the **Base environment** and torn down automatically once its branch merges. Includes **Release UDE**s and **Story UDE**s.
_Avoid_: Ephemeral box, temp env

**Release UDE**:
The shared integration **Disposable UDE** owned by a **Release** where merged story code is integrated, tested, and packaged before merging to the main branch.
_Avoid_: Shared dev box, staging UDE

**Story UDE**:
A short-lived developer **Disposable UDE** branched off a **Release** for isolated work on a single **Story** or task, torn down once its pull request merges into the **Release** (with cascade cleanup when the parent **Release** merges).
_Avoid_: Personal box, clone of Release UDE

**Reference metadata**:
The standard (and ISV) F&O metadata downloaded to the developer machine and searched read-only by agents.
_Avoid_: Standard source, PackagesLocalDirectory

**Custom model**:
The model in this repo that holds the F&O extensions; agents write only here and never overlayer standard or ISV models.
_Avoid_: Customization

**Power Platform solution**:
The unpacked Dataverse solution in this repo holding Power Platform and Customer Engagement customizations deployed into the same **UDE** alongside the **Custom model**.

**Cloud flow**:
A solution-aware, event-driven, instant, or scheduled automation flow tracked in a **Power Platform solution** and bound through portable Connection References rather than personal connections.
_Avoid_: My flow, personal flow

**Agent flow**:
A deterministic, solution-aware workflow authored for or invoked by a Microsoft Copilot Studio agent to perform repeatable multi-step business actions.
_Avoid_: Bot script, macro
_Avoid_: Unmanaged zip, CRM customization

**Dynamics UDE Studio**:
The built-in unified development studio in the VS Code Agents window for Dynamics 365 Finance & Operations and Microsoft Power Platform inside the same **UDE**, covering custom and reference metadata browsing, labels, visual designers, live data queries, and local build and quality-gate validations without requiring a third-party editor extension.
_Avoid_: F&O Studio extension, X++ MCP

**Playwright workspace**:
A managed cloud browser workspace where developer-triggered **Regression tests** execute and publish shared test reports.
_Avoid_: Test farm, browser grid
