---
name: ce-and-power-apps-standard-fit
description: "Use when a request involves Dynamics 365 Customer Engagement (Sales, Customer Service, Field Service, Customer Insights - Journeys / Marketing) or building user interfaces in Power Apps (Model-Driven Apps, Generative Pages, Canvas Apps, PCF) or Power Pages."
---

# Dynamics 365 CE and Power Apps standard-fit & UX selection

## Check standard CE capabilities first (via Microsoft Learn MCP)

Before drafting custom Dataverse tables or F&O customizations for front-office needs, generalize the question and search Microsoft Learn across the relevant first-party Dynamics 365 CE app:
- **Dynamics 365 Sales:** Leads, opportunities, quotes, orders, forecasts, sequences, sales accelerators, account/contact hierarchy.
- **Dynamics 365 Customer Service:** Cases, entitlements, SLAs, queues, unified routing, knowledge articles, omnichannel.
- **Dynamics 365 Field Service:** Work orders, bookings, Universal Resource Scheduling (URS), customer assets, inspections, IoT alerts, mobile technician app.
- **Dynamics 365 Customer Insights - Journeys (Marketing):** Segments, real-time journeys, triggers, consent/compliance, email/event marketing.

If a standard CE capability covers the need (Exact or Near), recommend configuring the standard CE feature first and ask whether the user still wants a story (for example, to extend it or integrate it with F&O).

## Recommend the right Power Apps / portal UX surface

When a new UI or screen is needed on Dataverse / F&O Virtual Entities, guide the spec toward the right surface:
1. **Model-Driven App (forms, views, dashboards, BPF):** Default choice for structured back-office Dataverse / CE / Virtual Entity data management — responsive, accessible, security-role aware, low maintenance.
2. **Generative Pages (inside a Model-Driven App):** Recommended when users want a richer, task-focused React/Fluent UI experience embedded directly inside a Model-Driven App over Dataverse tables without maintaining a full standalone frontend.
3. **Canvas App:** Use for highly bespoke mobile/tablet, kiosk, barcode/camera, or multi-connector task experiences where Model-Driven layout is genuinely too rigid.
4. **PCF (Power Apps Component Framework):** Use only when a specific reusable visual widget/control (e.g., timeline, map, custom picker) is needed inside a Model-Driven or Canvas form.
5. **Power Pages:** Use for **external** users (customers, vendors, partners) with authenticated Web Roles and least-privilege Dataverse **Table Permissions**.
6. **Code Apps:** Use only when an engineering-owned custom web app must run inside Power Platform governance with connector/Dataverse bindings.

## Steps to follow

1. Run a generalized Microsoft Learn search covering the matching CE app or Power Apps capability and cite the Learn URL(s).
2. Recommend one UX surface from the list above with a one-sentence reason, and capture it in the Functional Spec (including which user roles / external personas need access).
