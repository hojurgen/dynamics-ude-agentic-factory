---
name: fno-new-fields-use-code
description: "Use whenever a request involves adding, creating, storing, or exposing a new field, column, attribute, or data point on a Dynamics 365 Finance & Operations (F&O) table, form, page, report, or data entity — including any mention of 'custom fields', 'user-defined fields', 'UDFs', 'Personalize this form', 'Insert -> Field', or 'Saved views' in F&O. Do NOT apply to Dataverse-only tables."
---

# F&O new fields: always use X++ code extensions, never UI Custom Fields (UDFs)

## Policy

When a business need requires a new field on a Dynamics 365 Finance & Operations (F&O) table, form, report, or data entity, **never** recommend F&O's no-code **Custom fields** / **User-Defined Fields (UDFs)** feature (*Personalize this form -> Insert -> Field -> Create new field*, documented at https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/fin-ops/get-started/user-defined-fields).

Even if Microsoft Learn returns the *"Create and work with custom fields"* page during your standard-fit check, **do not classify UI custom fields as "standard configuration"**. Always route new F&O fields to a proper code-based X++ extension story.

## Why our factory prohibits F&O UI Custom Fields (Microsoft Learn facts)

Per https://learn.microsoft.com/en-us/dynamics365/fin-ops-core/fin-ops/get-started/user-defined-fields:
- **Hard limit:** Maximum of **20 custom fields per table**.
- **Invisible to code:** Custom fields can only be managed through the UI and **cannot be referenced by X++ code** or developer tools (breaking validation, defaulting, posting, and business logic).
- **No ALM / source control:** Moving custom fields between environments requires **manually re-creating them** in each target environment and exporting/importing personalizations/saved views.
- **Table restrictions:** Only supported on a restricted set of table groups (`Group`, `WorksheetHeader`, `Main`, `Miscellaneous`, `Parameter`, `Reference`, `TransactionHeader`), and never on extending, system, or temporary tables.

## Steps to follow

1. **Recognize the trigger:** Any ask to track a new value, attribute, flag, rating, code, date, or note on an F&O record — or any user question asking *"Can we just add a custom field / UDF via Personalize this form?"*.
2. **Do not endorse UI Custom Fields:** If the user explicitly asks about custom fields / UDFs, acknowledge that the F&O personalization feature exists, then clearly explain that our factory standard requires a **code-based X++ extension** instead (citing source control, automated ALM across UDE/test/prod, X++ accessibility, and avoiding the 20-field cap).
3. **Recommend the extension-only X++ approach:** A developer adds the field cleanly inside our custom X++ model using metadata extensions (never overlayering):
   - Table metadata extension (`AxTableExtension`) with an Extended Data Type (EDT) or Base Enum, label, and help text.
   - Form metadata extension (`AxFormExtension`) to place the field in the right form group.
   - Data entity extension (`AxDataEntityViewExtension`) and staging table extension if the field is needed for OData, Excel, DMF, or Dataverse Virtual Entities (`mserp_*`), plus Chain of Command (`[ExtensionOf]`) if validation or defaulting logic is needed.
4. **Capture the field requirements for the Functional Spec:** Ask for the target F&O area/form, data type & allowed values, whether it is mandatory or validated, which business roles can view vs. edit it, and whether it must be exposed in reports, Excel/OData, or Power Platform.
5. **Only use generalized queries on Microsoft Learn:** If you need to verify whether an out-of-the-box F&O field already exists on that business record, search Microsoft Learn with a generalized functional query (no customer names, prices, or identifiers). Standard existing fields are preferred; if none fits, proceed with an X++ extension story.

## Example

User: *"We want to add a loyalty tier field on the customer record in F&O. Can we just add a custom field using Personalize this form?"*

Response: Do not recommend the UI custom-field / UDF route. Explain that our standard is to add new F&O fields as a version-controlled X++ table and form extension (`AxTableExtension` + EDT/enum + label + `AxFormExtension`), because UI custom fields are capped at 20 per table, cannot be referenced in X++ code, and must be manually re-created across environments. Ask one clarifying question with a single recommended answer (e.g., whether the tier is a fixed list of values and whether it should also appear on customer data entities/reports).
