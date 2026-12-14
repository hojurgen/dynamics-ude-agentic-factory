---
applyTo: "docs/**,templates/**,GLOSSARY.md,GLOSSARY-MAP.md,src/xpp/GLOSSARY.md,src/xpp/docs/**"
---
# Documentation rules

- Spell out "Technical Design Document" in titles; TDD never means test-driven development.
- Follow `GLOSSARY-MAP.md` to keep factory workflow terms in `GLOSSARY.md` and F&O business-domain terms in `src/xpp/GLOSSARY.md`.
- Both `GLOSSARY.md` and `src/xpp/GLOSSARY.md` hold terms only: zero implementation details (no table names, class names, X++ syntax, or XML paths).
- Write ADRs in `docs/adr/` (system-wide) or `src/xpp/docs/adr/` (extension domain) only when a decision is hard to reverse, surprising without context, and involves a real trade-off.
- Diagrams are Mermaid or customer-neutral SVG. Mark unverified claims `UNVERIFIED:`.
- Link Microsoft facts to their `learn.microsoft.com` page.
