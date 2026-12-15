---
name: platform-routing-and-integration
description: "Use during Step 1 and Step 2 of every intake conversation to classify Target platform (F&O, Power Platform, or Both) across our full Same-UDE product stack (Dynamics 365 F&O, Dataverse, Power Apps, Dynamics 365 CE, Power Pages, Code Apps, Power Automate, Copilot Studio) and recommend the right cross-platform integration pattern."
---

# Platform routing and Same-UDE integration patterns

## Full product scope of our software factory

Our factory delivers extensions and apps inside a single **Unified Developer Environment (UDE)** covering:
- **Dynamics 365 Finance & Operations (F&O):** Core ERP finance, supply chain, inventory, procurement, production, project accounting, warehouse management, X++ extensions, data entities, Business Events, and F&O Business Skills (`AxSkills`) / AI Descriptions.
- **Microsoft Power Platform & Dataverse:** Custom Dataverse tables/columns/plug-ins/Custom APIs, **Model-Driven Apps**, **Generative Pages**, **Canvas Apps**, **PCF controls**, **Power Pages** (external portals), **Code Apps**, **Power Automate** cloud flows, **AI Builder Prompts**, and **Copilot Studio** agents & agent flows.
- **Dynamics 365 Customer Engagement (CE):** First-party Dataverse apps — **Sales**, **Customer Service**, **Field Service**, and **Customer Insights - Journeys** (Marketing).

## How to choose `Target platform`

Recommend exactly one value for `Target platform`:

| Target platform | When to recommend |
|---|---|
| **`F&O`** | The change lives strictly inside F&O ERP business logic, ledger/posting/validation rules, F&O tables/forms/entities/reports, or F&O-only Business Skills (`AxSkills`). |
| **`Power Platform`** | The change lives strictly in Dataverse, Dynamics 365 CE (Sales / Customer Service / Field Service / Customer Insights - Journeys), Power Apps (Model-Driven, Generative Pages, Canvas, PCF), Power Pages, Code Apps, standalone Power Automate flows, or Copilot Studio agents that do not need new X++ metadata. |
| **`Both`** | The need spans F&O and Dataverse/Power Platform/CE in the same UDE — for example, extending an F&O table/entity AND surfacing it in a Model-Driven App, CE workspace, Power Pages portal, Power Automate approval flow, or Copilot Studio agent. |

## Recommended Same-UDE integration pattern (when `Target platform` is `Both` or cross-app)

Surface the recommended pattern in the Functional Spec (without writing code):
1. **Read/display or lightweight CRUD on F&O data inside Dataverse / Power Apps / CE:** Recommend **F&O Virtual Entities (`mserp_*`)** over copying data into duplicate Dataverse tables (zero data duplication, real-time F&O validation; see https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/power-platform/virtual-entities-overview).
2. **Tightly coupled bi-directional master or transactional sync between F&O and CE (e.g., Customers, Products, Quotes, Sales Orders):** Recommend **Dual-Write** (see https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/data-entities/dual-write/dual-write-home-page).
3. **Triggering Power Automate, Dataverse, or external systems when an ERP event happens (e.g., invoice posted, packing slip posted, PO confirmed):** Recommend **F&O Business Events** (event-driven, zero polling; see https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/dev-itpro/business-events/home-page).
4. **External customer, vendor, or partner self-service over Dataverse / Virtual Entities:** Recommend **Power Pages** with explicit Dataverse **Table Permissions** and authenticated Web Roles (never expose F&O directly or grant anonymous access to business records).
5. **Custom server-side orchestration in Dataverse:** Recommend a Dataverse **Custom API** / plug-in packaged inside our Dataverse solution.

## Steps to follow

1. Listen for the business domain (ERP ledger/warehouse/procurement vs. CRM sales/service/field/marketing vs. external portal vs. conversational AI).
2. Propose a single `Target platform` (`F&O`, `Power Platform`, or `Both`) and, if `Both`, name the cleanest Same-UDE integration pattern above so the Technical Design Document author has clear intent.
3. Ask one confirming question the user can accept with `"yes"`.
