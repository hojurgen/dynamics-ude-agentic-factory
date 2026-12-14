# Sanitization

Two layers. Neither is a gate; the human approval of the spec is.

1. **Model rewrite** (primary). The spec writer ([prompt](prompts/spec-writer.md)) removes names of people, customers, vendors and companies, amounts, dates tied to a project, URLs, e-mail addresses, phone numbers, bank details and identifiers, keeping only functional meaning. It keeps the StoryId, related StoryIds and Microsoft Learn links.
2. **Deterministic check** (warning only). Workflow-expression checks over the words of the *generated* spec. The matched values go to `SpecWarnings` on the list item only; the spec itself gets a "Sanitization warnings" section with a count per category, so the values never reach GitHub.

No numeric scoring and no keyword rules for semantic judgements: the check is purely syntactic.

## Categories (spec flow `Pii_*` actions)

The spec is split into words on whitespace; on `<`, `>`, `|`, `(`, `)`, `,`, `;`, `"`, the backtick, `*`, `[`, `]`, `{`, `}`; and on `.`, `:`, `!`, `?` followed by a space.

| Category | A word is flagged when |
|---|---|
| E-mail address | it contains `@` after the first character and a `.` after the `@` |
| URL | it starts with `http://`, `https://` or `www.`, unless it contains `://learn.microsoft.com/` |
| GUID | it is 36 characters with `-` at positions 9, 14, 19 and 24 (five groups) |
| Phone number | it starts with `+` or `0` and, after removing `+ - / .`, is only digits, at least 8 |
| IBAN | it is 15 to 34 characters without `-`, starts with two letters and two digits, and has at least 10 digits |
| Blocklist term | any `sanitization.name_blocklist` term (from `factory.config.yaml`, copied into the flow's `Config.nameBlocklist`) occurs in the spec, ignoring case |

## Known gaps

- Phone numbers and IBANs written with spaces are not detected (each group is a separate word).
- Dates written like `01.02.2026` are reported as phone numbers.
- Microsoft Learn URLs are never reported.
- Names are only caught through the blocklist; everything else relies on the model rewrite and the human reviewer.
- The check reads the generated spec, not the raw story fields. Raw fields (Title, Persona, Goal, Benefit) stay in SharePoint and are not sent to GitHub.
