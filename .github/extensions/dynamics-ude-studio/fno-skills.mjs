// Dynamics 365 F&O Built-in Business Skills (AxSkills), X++ AI Descriptions ([McpAiDescriptionProviderAttribute]),
// and Live F&O McpBusinessSkills OData Catalog (zero external dependencies)

import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, readdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";
import { loadWorkspaceEnv, scanCustomAot } from "./metadata.mjs";

const execFileAsync = promisify(execFile);
const fnoTokenCache = new Map();
const fnoTokenInFlight = new Map();

function azExe() { return process.platform === "win32" ? "az.cmd" : "az"; }

async function resolveEnvVar(workspaceRoot, key) {
    let val = process.env[key] || "";
    const envFile = path.join(workspaceRoot, ".env.local");
    if (!val && existsSync(envFile)) {
        const raw = await readFile(envFile, "utf8");
        const re = new RegExp(`^${key}=(.*)$`, "m");
        const m = raw.match(re);
        if (m) val = m[1].trim().replace(/^["']|["']$/g, "");
    }
    return val.replace(/\/+$/, "");
}

async function getFnoToken(fnoUrl) {
    const clean = String(fnoUrl || "").replace(/\/+$/, "");
    if (!/^https:\/\/[A-Za-z0-9.-]+$/.test(clean)) throw new Error(`Invalid FNO_BASE_URL: ${clean}`);
    const cached = fnoTokenCache.get(clean);
    if (cached && cached.expiresAt > Date.now() + 60_000) return cached.token;
    if (fnoTokenInFlight.has(clean)) return await fnoTokenInFlight.get(clean);
    const p = execFileAsync(
        azExe(),
        ["account", "get-access-token", "--resource", clean, "--query", "accessToken", "-o", "tsv"],
        { timeout: 25000, maxBuffer: 1024 * 1024, windowsHide: true, shell: process.platform === "win32" }
    ).then(({ stdout }) => {
        const t = stdout.trim();
        if (!t) throw new Error("Empty Entra token for F&O. Run `az login`.");
        fnoTokenCache.set(clean, { token: t, expiresAt: Date.now() + 10 * 60_000 });
        return t;
    }).finally(() => fnoTokenInFlight.delete(clean));
    fnoTokenInFlight.set(clean, p);
    return await p;
}

// =========================================================================
// 1. BUILT-IN BUSINESS SKILL LINTER (Microsoft Learn & agentskills.io rules)
// =========================================================================
const FORBIDDEN_MCP_TOOLS = [
    "data_get_entity_metadata",
    "form_open_menu_item",
    "iq_read_skill",
    "data_find_entities",
    "data_create_entity",
    "data_update_entity",
];

export function lintBusinessSkill({ skillName = "", description = "", markdown = "" } = {}) {
    const checks = [];
    const nameOk = /^[a-z][a-z0-9]*-[a-z0-9-]+$/.test(String(skillName || "").trim());
    checks.push({
        id: "kebab-name",
        status: nameOk ? "pass" : "warn",
        message: nameOk
            ? `Runtime name '${skillName}' follows lowercase module-action kebab-case`
            : "Use lowercase kebab-case starting with module prefix (e.g. cust-hold-review, sales-create-order)",
    });

    const desc = String(description || "").trim();
    const hasDesc = desc.length >= 25;
    const hasNegTrigger = /\b(do not use|don't use|not for|avoid using)\b/i.test(desc);
    checks.push({
        id: "description",
        status: hasDesc && hasNegTrigger ? "pass" : hasDesc ? "warn" : "fail",
        message: hasDesc && hasNegTrigger
            ? "Description defines both trigger scope and negative ('Do NOT use for...') boundaries"
            : hasDesc
            ? "Add an explicit negative trigger ('Do NOT use for...') so agents don't over-trigger"
            : "Description is missing or too short — agents rely on it to select the skill",
    });

    const md = String(markdown || "").trim();
    const startsH2 = /^##\s+/m.test(md);
    checks.push({
        id: "h2-heading",
        status: startsH2 ? "pass" : "warn",
        message: startsH2
            ? "SKILL.md uses level-2 headings (##) per built-in skill guidelines"
            : "Start SKILL.md instructions at a level-2 heading (##)",
    });

    const foundTools = FORBIDDEN_MCP_TOOLS.filter((t) => md.toLowerCase().includes(t));
    checks.push({
        id: "no-mcp-tool-names",
        status: foundTools.length === 0 ? "pass" : "fail",
        message: foundTools.length === 0
            ? "References ERP objects rather than hardcoded MCP tool names"
            : `Remove hardcoded MCP tool names (${foundTools.join(", ")}); reference ERP entities/forms/actions instead`,
    });

    const hasSensitive = /(https?:\/\/[a-z0-9.-]+\.(dynamics|sharepoint)\.com|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|client_secret|password\s*[:=])/i.test(md + "\n" + desc);
    checks.push({
        id: "no-sensitive",
        status: hasSensitive ? "fail" : "pass",
        message: hasSensitive
            ? "Detected potential URL, GUID, or credential — built-in skills are visible to all users and must stay clean"
            : "No hardcoded URLs, GUIDs, or secrets detected",
    });

    const overall = checks.some((c) => c.status === "fail") ? "fail" : checks.some((c) => c.status === "warn") ? "warn" : "pass";
    return { overall, checks };
}

// =========================================================================
// 2. EXTRACT [McpAiDescriptionProviderAttribute] FROM X++ SOURCE
// =========================================================================
export function extractAiDescriptionProviders(elements = []) {
    const providers = [];
    for (const el of elements) {
        if (el.axType !== "AxClass" && el.axType !== "AxDataEntityView") continue;
        const raw = el.rawXml || "";
        if (!/McpAiDescriptionProvider/i.test(raw)) continue;

        let targetKind = el.axType === "AxDataEntityView" ? "DataEntity" : "Unknown";
        let targetElement = el.axType === "AxDataEntityView" ? el.name : "";
        const extMatch = raw.match(/\[ExtensionOf\(\s*(dataEntityViewStr|formStr|tableStr)\s*\(\s*([A-Za-z0-9_]+)\s*\)\s*\)\]/i);
        if (extMatch) {
            targetKind = extMatch[1].toLowerCase() === "formstr" ? "Form" : "DataEntity";
            targetElement = extMatch[2];
        }

        // Collect all appendDescription('...') and appendFieldDescription(fieldStr(E, F), '...') strings
        const topDescriptions = [];
        for (const m of raw.matchAll(/\.appendDescription\s*\(([\s\S]*?)\)\s*;/g)) {
            const joined = [...m[1].matchAll(/['"]([^'"]*)['"]/g)].map((x) => x[1]).join("");
            if (joined) topDescriptions.push(joined);
        }
        const fieldDescriptions = [];
        for (const m of raw.matchAll(/\.appendFieldDescription\s*\(\s*(?:fieldStr\s*\(\s*[A-Za-z0-9_]+\s*,\s*([A-Za-z0-9_]+)\s*\)|['"]([A-Za-z0-9_]+)['"])\s*,([\s\S]*?)\)\s*;/g)) {
            const fieldName = m[1] || m[2] || "";
            const text = [...m[3].matchAll(/['"]([^'"]*)['"]/g)].map((x) => x[1]).join("");
            if (fieldName) {
                fieldDescriptions.push({
                    fieldName,
                    text,
                    chars: text.length,
                    overBudget: text.length > 500,
                });
            }
        }
        const topText = topDescriptions.join("\n");
        providers.push({
            sourceElementId: el.id,
            sourceElementName: el.name,
            modelName: el.modelName,
            targetKind,
            targetElement,
            topDescription: topText,
            topChars: topText.length,
            topOverBudget: topText.length > 1500,
            fields: fieldDescriptions,
        });
    }
    return providers;
}

// =========================================================================
// 3. LIVE F&O McpBusinessSkills ODATA CATALOG + LOCAL AI READINESS SUMMARY
// =========================================================================
export async function getLiveBusinessSkillsCatalog(workspaceRoot) {
    const aot = await scanCustomAot(workspaceRoot);
    const localSkills = aot.elements.filter((e) => e.axType === "AxSkills").map((e) => ({
        id: e.id,
        elementName: e.name,
        modelName: e.modelName,
        packageName: e.packageName,
        skillName: e.parsed?.skillName || e.name,
        description: e.parsed?.description || "",
        resources: e.parsed?.resources || [],
        lint: e.parsed?.lint || lintBusinessSkill({ skillName: e.name }),
        relativePath: e.relativePath,
    }));
    const aiProviders = extractAiDescriptionProviders(aot.elements);

    // Coverage check across custom public Data Entities / Extensions & Form Extensions
    const targetEntitiesAndForms = aot.elements
        .filter((e) => ["AxDataEntityView", "AxDataEntityViewExtension", "AxForm", "AxFormExtension"].includes(e.axType))
        .map((e) => {
            const baseName = e.parsed?.targetElement || e.name.split(".")[0];
            const matched = aiProviders.filter((p) => p.targetElement.toLowerCase() === baseName.toLowerCase());
            return {
                id: e.id,
                name: e.name,
                axType: e.axType,
                baseName,
                hasAiDescription: matched.length > 0,
                topChars: matched.reduce((acc, p) => acc + p.topChars, 0),
                fieldCount: matched.reduce((acc, p) => acc + p.fields.length, 0),
            };
        });

    // Live F&O OData query to McpBusinessSkills (verified PublicCollectionName in 10.0.2790.127!)
    let liveSkills = [];
    let liveOk = false;
    let liveError = "";
    try {
        const fnoBase = await resolveEnvVar(workspaceRoot, "FNO_BASE_URL");
        if (!fnoBase) {
            liveError = "FNO_BASE_URL not configured in .env.local.";
        } else {
            const token = await getFnoToken(fnoBase);
            const url = `${fnoBase}/data/McpBusinessSkills?$top=60`;
            const res = await fetch(url, {
                headers: {
                    Authorization: `Bearer ${token}`,
                    Accept: "application/json",
                },
            });
            const text = await res.text();
            if (res.ok) {
                const json = text ? JSON.parse(text) : {};
                liveOk = true;
                liveSkills = (json.value || []).map((s) => {
                    const source = s.Source || s.SkillSource || s.Origin || "Built-in";
                    const modifiedDrift = /modified/i.test(String(source));
                    return {
                        name: s.Name || s.UniqueName || s.SkillName || "",
                        description: s.Description || "",
                        source: String(source),
                        version: s.Version || "",
                        modifiedDrift,
                    };
                });
            } else {
                liveError = `HTTP ${res.status} querying /data/McpBusinessSkills (enable '(Preview) Business skills' in Feature Management if not yet active).`;
            }
        }
    } catch (err) {
        liveError = err.message;
    }

    return {
        ok: true,
        localSkills,
        aiProviders,
        coverage: targetEntitiesAndForms,
        liveOk,
        liveError,
        liveSkills,
        driftCount: liveSkills.filter((s) => s.modifiedDrift).length,
    };
}

// =========================================================================
// 4. HUMAN-CONFIRMED SCAFFOLDING & SAVING (AxSkill + AI Description Provider)
// =========================================================================
function xmlEsc(v) {
    return String(v ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
}

export async function saveBusinessSkill(workspaceRoot, { elementName, skillName, description, markdown, confirm } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    const cleanElem = String(elementName || "").trim();
    if (!/^[A-Za-z][A-Za-z0-9_]{2,70}$/.test(cleanElem)) {
        return { ok: false, error: "Invalid AOT skill element name (alphanumeric + underscore, e.g. CustHoldReviewSkill)." };
    }
    const cleanName = String(skillName || "").trim().toLowerCase();
    if (!/^[a-z][a-z0-9-]{2,60}$/.test(cleanName)) {
        return { ok: false, error: "Runtime skill Name must be lowercase kebab-case (e.g. cust-hold-review)." };
    }
    const env = await loadWorkspaceEnv(workspaceRoot);
    const customRoot = env.D365_CUSTOM_METADATA || path.join(workspaceRoot, "src", "xpp", "Metadata");
    const pkg = env.D365_PACKAGE || "MyFactory";
    const model = env.D365_MODEL || pkg;

    const skillDir = path.join(customRoot, pkg, model, "AxSkills", cleanElem);
    await mkdir(skillDir, { recursive: true });

    const mdBody = String(markdown || `## ${cleanElem}\n\n### Inputs\n- Legal entity (defaults to session company)\n\n### Steps\n1. Confirm entity structure before querying.\n2. Present summary before proposing any updates.\n\n### Guardrails\n- Always ask for explicit confirmation before modifying records.\n`).trim() + "\n";
    const metaObj = {
        name: cleanName,
        description: String(description || "Describe what this business skill does, when to trigger it, and 'Do NOT use for...' boundaries.").trim(),
    };
    await writeFile(path.join(skillDir, "SKILL.md"), mdBody, "utf8");
    await writeFile(path.join(skillDir, "skill.meta.json"), JSON.stringify(metaObj, null, 2) + "\n", "utf8");

    return {
        ok: true,
        elementName: cleanElem,
        relativePath: path.relative(workspaceRoot, path.join(skillDir, "SKILL.md")).replace(/\\/g, "/"),
        lint: lintBusinessSkill({ skillName: cleanName, description: metaObj.description, markdown: mdBody }),
    };
}

export async function scaffoldAiDescriptionProvider(workspaceRoot, { targetElement, targetKind = "DataEntity", confirm } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    const cleanTarget = String(targetElement || "").trim();
    if (!/^[A-Za-z][A-Za-z0-9_]{1,80}$/.test(cleanTarget)) {
        return { ok: false, error: "Invalid target Data Entity or Form name." };
    }
    const env = await loadWorkspaceEnv(workspaceRoot);
    const customRoot = env.D365_CUSTOM_METADATA || path.join(workspaceRoot, "src", "xpp", "Metadata");
    const pkg = env.D365_PACKAGE || "MyFactory";
    const model = env.D365_MODEL || pkg;
    const prefix = (env.D365_PREFIX || "MYF").toUpperCase();

    const isForm = targetKind === "Form";
    const clsName = `${cleanTarget}_${prefix}_AiDesc_Extension`;
    const attrStr = isForm ? `formStr(${cleanTarget})` : `dataEntityViewStr(${cleanTarget})`;
    const bodyLines = isForm
        ? `        _builder.appendDescription(\n            'Describes custom ${prefix} business rules and required fields on ${cleanTarget}.');`
        : `        _builder.appendDescription(\n            'Extends ${cleanTarget} with custom ${prefix} fields. Verify field metadata before updating.');\n\n        // Example field description (keep <= 500 chars; fieldStr() is compiler-checked):\n        // _builder.appendFieldDescription(fieldStr(${cleanTarget}, ${prefix}FieldName), 'Explain values and rules.');`;

    const xml = `<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
\t<Name>${xmlEsc(clsName)}</Name>
\t<SourceCode>
\t\t<Declaration><![CDATA[
/// <summary>
/// Provides Dynamics 365 ERP MCP AI descriptions for <c>${xmlEsc(cleanTarget)}</c>.
/// </summary>
[ExtensionOf(${attrStr})]
public final class ${xmlEsc(clsName)}
{
}
]]></Declaration>
\t\t<Methods>
\t\t\t<Method>
\t\t\t\t<Name>describe${xmlEsc(prefix)}AiContext</Name>
\t\t\t\t<Source><![CDATA[
    [McpAiDescriptionProviderAttribute]
    public static void describe${xmlEsc(prefix)}AiContext(McpIAiDescriptionBuilder _builder)
    {
${bodyLines}
    }
]]></Source>
\t\t\t</Method>
\t\t</Methods>
\t</SourceCode>
</AxClass>
`;

    const dir = path.join(customRoot, pkg, model, "AxClass");
    await mkdir(dir, { recursive: true });
    const fullPath = path.join(dir, `${clsName}.xml`);
    if (existsSync(fullPath)) {
        return { ok: false, error: `AI Description provider already exists: ${path.relative(workspaceRoot, fullPath)}` };
    }
    await writeFile(fullPath, xml, "utf8");
    return {
        ok: true,
        className: clsName,
        relativePath: path.relative(workspaceRoot, fullPath).replace(/\\/g, "/"),
        message: `Scaffolded ${clsName} with [McpAiDescriptionProviderAttribute] in ${pkg}/${model}.`,
    };
}
