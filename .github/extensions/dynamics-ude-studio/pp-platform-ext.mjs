// Standalone Extended Power Platform & Copilot Studio Backend (zero external dependencies)
// Covers:
//  1. Copilot Studio Agents & Components (live Dataverse bots/botcomponents + local workspaces + human-confirmed pac copilot clone/pull/push/pack)
//  2. Power Apps Code Apps (pac code list + local scan) & Power Pages (mspp_websites + Table Permissions security audit + human-confirmed pac pages download)
//  3. Custom Connectors & MCP Connectors (live Dataverse connectors + OpenAPI op parsing)
//  4. Governance, DLP Policies, Power Platform Pipelines & Capacity/Licensing (pac pipeline / governance / licensing)
//  5. AI Builder Custom Prompts (msdyn_aimodels) & Power Fx Low-Code Plug-ins (fxexpressions)
//  6. Configuration / Reference Seed Data ALM (export & human-confirmed upsert under src/power-platform/seed-data/)
//  7. Admin-grade Cloud Flow run history fallback via `pac power-automate`

import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, readdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);
const tokenCache = new Map();
const tokenInFlight = new Map();

function azExe() { return process.platform === "win32" ? "az.cmd" : "az"; }
function pacExe() { return process.platform === "win32" ? "pac.exe" : "pac"; }

async function runPac(args, cwd, timeout = 25000) {
    try {
        const { stdout, stderr } = await execFileAsync(pacExe(), args, {
            cwd, timeout, maxBuffer: 4 * 1024 * 1024, windowsHide: true,
        });
        return { ok: true, output: [stdout, stderr].filter(Boolean).join("\n").trim() };
    } catch (err) {
        return { ok: false, output: [err.stdout, err.stderr, err.message].filter(Boolean).join("\n").trim() };
    }
}

async function resolveDataverseUrl(workspaceRoot) {
    let url = process.env.DATAVERSE_URL || "";
    const envFile = path.join(workspaceRoot, ".env.local");
    if (!url && existsSync(envFile)) {
        const raw = await readFile(envFile, "utf8");
        for (const line of raw.split(/\r?\n/)) {
            const m = line.trim().match(/^DATAVERSE_URL=(.*)$/);
            if (m) { url = m[1].trim().replace(/^["']|["']$/g, ""); break; }
        }
    }
    return url.replace(/\/+$/, "");
}

async function getAccessToken(resourceUrl) {
    const clean = String(resourceUrl || "").replace(/\/+$/, "");
    if (!/^https:\/\/[A-Za-z0-9.-]+$/.test(clean)) throw new Error(`Invalid HTTPS URL: ${clean}`);
    const cached = tokenCache.get(clean);
    if (cached && cached.expiresAt > Date.now() + 60_000) return cached.token;
    if (tokenInFlight.has(clean)) return await tokenInFlight.get(clean);
    const p = execFileAsync(
        azExe(),
        ["account", "get-access-token", "--resource", clean, "--query", "accessToken", "-o", "tsv"],
        { timeout: 25000, maxBuffer: 1024 * 1024, windowsHide: true, shell: process.platform === "win32" }
    ).then(({ stdout }) => {
        const t = stdout.trim();
        if (!t) throw new Error("Empty Entra token. Run `az login`.");
        tokenCache.set(clean, { token: t, expiresAt: Date.now() + 10 * 60_000 });
        return t;
    }).finally(() => tokenInFlight.delete(clean));
    tokenInFlight.set(clean, p);
    return await p;
}

async function dvFetch(workspaceRoot, relPath, { method = "GET", body = null } = {}) {
    const base = await resolveDataverseUrl(workspaceRoot);
    if (!base) throw new Error("DATAVERSE_URL is not configured in .env.local.");
    const token = await getAccessToken(base);
    const rel = relPath.startsWith("/") ? relPath : `/${relPath}`;
    const url = `${base}/api/data/v9.2${rel}`;
    const headers = {
        Authorization: `Bearer ${token}`,
        Accept: "application/json",
        "OData-MaxVersion": "4.0",
        "OData-Version": "4.0",
        Prefer: 'odata.include-annotations="*"',
    };
    const init = { method, headers };
    if (body !== null && method !== "GET" && method !== "DELETE") {
        headers["Content-Type"] = "application/json; charset=utf-8";
        init.body = typeof body === "string" ? body : JSON.stringify(body);
    }
    const res = await fetch(url, init);
    const text = await res.text();
    let json = null;
    try { json = text ? JSON.parse(text) : null; } catch { /* ignore */ }
    return { ok: res.ok, status: res.status, json, text };
}

// =========================================================================
// 1. COPILOT STUDIO AGENTS & COMPONENTS (bots + botcomponents + local workspaces)
// =========================================================================
const BOT_COMP_TYPES = {
    0: "Topic (Classic)", 1: "Skill", 2: "File", 3: "Entity", 4: "Dialog", 5: "Variable",
    9: "Topic", 10: "Action / Tool", 11: "Variable", 12: "Entity", 13: "Knowledge / File",
    14: "Knowledge Source", 15: "Instructions / GPT", 16: "Knowledge (SharePoint/Web)",
    17: "External Trigger",
};

export async function getCopilotStudioAgents(workspaceRoot) {
    try {
        const [botsRes, compsRes] = await Promise.all([
            dvFetch(workspaceRoot, "/bots?$select=botid,name,schemaname,language,statecode,statuscode,authenticationmode,modifiedon,publishedon,ismanaged&$orderby=ismanaged asc,modifiedon desc&$top=60"),
            dvFetch(workspaceRoot, "/botcomponents?$select=botcomponentid,name,schemaname,componenttype,_parentbotid_value,statecode,modifiedon&$orderby=modifiedon desc&$top=500"),
        ]);

        const compsByBot = new Map();
        for (const c of compsRes.json?.value || []) {
            const bid = c._parentbotid_value;
            if (!bid) continue;
            if (!compsByBot.has(bid)) compsByBot.set(bid, []);
            compsByBot.get(bid).push({
                id: c.botcomponentid,
                name: c.name || c.schemaname,
                schemaName: c.schemaname || "",
                typeCode: c.componenttype,
                typeLabel: BOT_COMP_TYPES[c.componenttype] || `Component (${c.componenttype})`,
                active: c.statecode === 0,
            });
        }

        const agents = (botsRes.json?.value || []).map((b) => {
            const comps = compsByBot.get(b.botid) || [];
            const topicCount = comps.filter((c) => c.typeCode === 9 || c.typeCode === 0).length;
            const toolCount = comps.filter((c) => c.typeCode === 10 || c.typeCode === 1).length;
            const knowledgeCount = comps.filter((c) => [2, 13, 14, 16].includes(c.typeCode)).length;
            const triggerCount = comps.filter((c) => c.typeCode === 17).length;
            return {
                id: b.botid,
                name: b.name,
                schemaName: b.schemaname,
                state: b.statecode === 0 ? "Active" : "Inactive",
                publishedOn: b.publishedon || "",
                modifiedOn: b.modifiedon || "",
                managed: Boolean(b.ismanaged),
                componentCount: comps.length,
                topicCount,
                toolCount,
                knowledgeCount,
                triggerCount,
                components: comps.slice(0, 60),
            };
        }).sort((a, b) => {
            if ((b.componentCount > 0) !== (a.componentCount > 0)) return b.componentCount > 0 ? 1 : -1;
            if (a.managed !== b.managed) return a.managed ? 1 : -1;
            return b.componentCount - a.componentCount;
        });

        // Scan local agent specs under copilot-studio/ and src/power-platform/agents/
        const localWorkspaces = [];
        for (const relBase of ["copilot-studio", "src/power-platform/agents"]) {
            const dir = path.join(workspaceRoot, relBase);
            if (!existsSync(dir)) continue;
            for (const d of await readdir(dir, { withFileTypes: true })) {
                if (!d.isDirectory()) continue;
                localWorkspaces.push({
                    name: d.name,
                    relativePath: `${relBase}/${d.name}`,
                    kind: relBase === "copilot-studio" ? "Factory Intake" : "Business Agent",
                });
            }
        }

        return {
            ok: botsRes.ok,
            error: botsRes.ok ? "" : `HTTP ${botsRes.status}: ${botsRes.text.slice(0, 260)}`,
            agents,
            localWorkspaces,
        };
    } catch (err) {
        return { ok: false, error: err.message, agents: [], localWorkspaces: [] };
    }
}

export async function getCopilotAgentComponents(workspaceRoot, botId) {
    const clean = String(botId || "").trim();
    if (!/^[0-9a-f-]{36}$/i.test(clean)) return { ok: false, error: "Invalid bot GUID.", components: [] };
    try {
        const res = await dvFetch(
            workspaceRoot,
            `/botcomponents?$select=botcomponentid,name,schemaname,componenttype,statecode,modifiedon&$filter=_parentbotid_value eq ${clean}&$orderby=componenttype asc,name asc&$top=120`
        );
        if (!res.ok) return { ok: false, error: `HTTP ${res.status}: ${res.text.slice(0, 240)}`, components: [] };
        const components = (res.json?.value || []).map((c) => ({
            id: c.botcomponentid,
            name: c.name || c.schemaname,
            schemaName: c.schemaname || "",
            typeCode: c.componenttype,
            typeLabel: BOT_COMP_TYPES[c.componenttype] || `Component (${c.componenttype})`,
            active: c.statecode === 0,
        }));
        return {
            ok: true,
            botId: clean,
            componentCount: components.length,
            topicCount: components.filter((c) => c.typeCode === 9 || c.typeCode === 0).length,
            toolCount: components.filter((c) => c.typeCode === 10 || c.typeCode === 1).length,
            knowledgeCount: components.filter((c) => [2, 13, 14, 16].includes(c.typeCode)).length,
            triggerCount: components.filter((c) => c.typeCode === 17).length,
            components,
        };
    } catch (err) {
        return { ok: false, error: err.message, components: [] };
    }
}

export async function runPacCopilotOp(workspaceRoot, { operation, schemaName, confirm } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    const clean = String(schemaName || "").trim();
    if (!/^[A-Za-z0-9_.-]{2,90}$/.test(clean)) return { ok: false, error: "Invalid Copilot schema name." };
    const targetDir = path.join(workspaceRoot, "src", "power-platform", "agents", clean);
    await mkdir(targetDir, { recursive: true });

    let args;
    if (operation === "clone") {
        args = ["copilot", "clone", "--schemaName", clean, "--outputDirectory", targetDir];
    } else if (operation === "pull") {
        args = ["copilot", "pull", "--outputDirectory", targetDir];
    } else if (operation === "push") {
        args = ["copilot", "push", "--outputDirectory", targetDir];
    } else {
        return { ok: false, error: `Unsupported pac copilot operation: ${operation}` };
    }
    const res = await runPac(args, workspaceRoot, 90000);
    return {
        ok: res.ok,
        operation,
        relativePath: path.relative(workspaceRoot, targetDir).replace(/\\/g, "/"),
        output: res.output,
    };
}

// =========================================================================
// 2. POWER PAGES (Sites + Table Permissions Security Audit) & CODE APPS
// =========================================================================
export async function getCodeAppsAndPages(workspaceRoot) {
    const [codeListRes, msppSitesRes, msppPermsRes, msppRolesRes] = await Promise.all([
        runPac(["code", "list"], workspaceRoot, 18000),
        dvFetch(workspaceRoot, "/mspp_websites?$select=mspp_websiteid,mspp_name,mspp_primarydomainname,mspp_website_language,statecode&$top=25").catch(() => ({ ok: false })),
        dvFetch(workspaceRoot, "/mspp_entitypermissions?$select=mspp_entitypermissionid,mspp_entityname,mspp_entitylogicalname,mspp_scope,mspp_read,mspp_write,mspp_create,mspp_delete,mspp_append&$top=80").catch(() => ({ ok: false })),
        dvFetch(workspaceRoot, "/mspp_webroles?$select=mspp_webroleid,mspp_name,mspp_anonymoususersrole,mspp_authenticatedusersrole&$top=30").catch(() => ({ ok: false })),
    ]);

    const SCOPE_LBL = { 756150000: "Global (All Records)", 756150001: "Contact", 756150002: "Account", 756150003: "Parent", 756150004: "Self" };
    const sites = (msppSitesRes.ok ? msppSitesRes.json?.value : [] || []).map((s) => ({
        id: s.mspp_websiteid,
        name: s.mspp_name,
        domain: s.mspp_primarydomainname || "",
        state: s.statecode === 0 ? "Active" : "Inactive",
    }));
    const tablePermissions = (msppPermsRes.ok ? msppPermsRes.json?.value : [] || []).map((p) => {
        const scope = SCOPE_LBL[p.mspp_scope] || String(p.mspp_scope ?? "");
        const risky = p.mspp_scope === 756150000 && (p.mspp_write || p.mspp_delete || p.mspp_create);
        return {
            name: p.mspp_entityname || p.mspp_entitylogicalname,
            entity: p.mspp_entitylogicalname || "",
            scope,
            read: Boolean(p.mspp_read),
            create: Boolean(p.mspp_create),
            write: Boolean(p.mspp_write),
            del: Boolean(p.mspp_delete),
            risky,
        };
    });
    const webRoles = (msppRolesRes.ok ? msppRolesRes.json?.value : [] || []).map((r) => ({
        name: r.mspp_name,
        anonymous: Boolean(r.mspp_anonymoususersrole),
        authenticated: Boolean(r.mspp_authenticatedusersrole),
    }));

    return {
        ok: true,
        codeAppsRaw: codeListRes.output || "(no Code Apps found)",
        codeAppsOk: codeListRes.ok,
        powerPagesAvailable: Boolean(msppSitesRes.ok),
        sites,
        webRoles,
        tablePermissions,
        riskyPermissionsCount: tablePermissions.filter((p) => p.risky).length,
    };
}

// =========================================================================
// 3. CUSTOM CONNECTORS, AI BUILDER CUSTOM PROMPTS & POWER FX LOW-CODE PLUG-INS
// =========================================================================
export async function getConnectorsAndAiPrompts(workspaceRoot) {
    try {
        const [connRes, aiRes, fxRes] = await Promise.all([
            dvFetch(workspaceRoot, "/connectors?$select=connectorid,name,displayname,connectortype,description,modifiedon,ismanaged,openapidefinition&$orderby=ismanaged asc,displayname asc&$top=40").catch((e) => ({ ok: false, text: e.message })),
            dvFetch(workspaceRoot, "/msdyn_aimodels?$select=msdyn_aimodelid,msdyn_name,statecode,modifiedon,ismanaged&$orderby=modifiedon desc&$top=40").catch((e) => ({ ok: false, text: e.message })),
            dvFetch(workspaceRoot, "/fxexpressions?$select=fxexpressionid,name,uniquename,category,entitylogicalname,modifiedon&$orderby=modifiedon desc&$top=40").catch((e) => ({ ok: false, text: e.message })),
        ]);

        const connectors = (connRes.ok ? connRes.json?.value : [] || []).map((c) => {
            let opCount = 0;
            try {
                const oa = typeof c.openapidefinition === "string" ? JSON.parse(c.openapidefinition) : c.openapidefinition;
                if (oa?.paths) opCount = Object.keys(oa.paths).length;
            } catch { /* ignore */ }
            return {
                id: c.connectorid,
                name: c.name,
                displayName: c.displayname || c.name,
                type: c.connectortype === 1 ? "Custom" : String(c.connectortype ?? "Custom"),
                operations: opCount,
                managed: Boolean(c.ismanaged),
                modifiedOn: c.modifiedon || "",
            };
        });

        const aiPrompts = (aiRes.ok ? aiRes.json?.value : [] || []).map((a) => ({
            id: a.msdyn_aimodelid,
            name: a.msdyn_name,
            state: a.statecode === 1 ? "Published" : "Draft",
            managed: Boolean(a.ismanaged),
            modifiedOn: a.modifiedon || "",
        }));

        const powerFxPlugins = (fxRes.ok ? fxRes.json?.value : [] || []).map((f) => ({
            id: f.fxexpressionid,
            name: f.name || f.uniquename,
            uniqueName: f.uniquename || "",
            entity: f.entitylogicalname || "(global)",
            modifiedOn: f.modifiedon || "",
        }));

        return { ok: true, connectors, aiPrompts, powerFxPlugins };
    } catch (err) {
        return { ok: false, error: err.message, connectors: [], aiPrompts: [], powerFxPlugins: [] };
    }
}

// =========================================================================
// 4. GOVERNANCE, DLP POLICIES, PIPELINES & CAPACITY (pac CLI)
// =========================================================================
export async function getGovernanceAndPipelines(workspaceRoot) {
    const [pipeRes, dlpRes, storageRes] = await Promise.all([
        runPac(["pipeline", "list"], workspaceRoot, 20000),
        runPac(["governance", "list-rule-based-policies"], workspaceRoot, 20000),
        runPac(["licensing", "list-storage-warnings"], workspaceRoot, 20000),
    ]);
    return {
        ok: true,
        pipelines: { ok: pipeRes.ok, raw: pipeRes.output },
        dlpPolicies: { ok: dlpRes.ok, raw: dlpRes.output },
        storageWarnings: { ok: storageRes.ok, raw: storageRes.output },
    };
}

// =========================================================================
// 5. CONFIGURATION / REFERENCE SEED DATA ALM (Export & Human-Confirmed Upsert)
// =========================================================================
export async function listSeedDataFiles(workspaceRoot) {
    const dir = path.join(workspaceRoot, "src", "power-platform", "seed-data");
    if (!existsSync(dir)) return { ok: true, files: [] };
    const entries = await readdir(dir, { withFileTypes: true });
    const files = [];
    for (const f of entries) {
        if (!f.isFile() || !f.name.endsWith(".seed.json")) continue;
        const full = path.join(dir, f.name);
        try {
            const parsed = JSON.parse(await readFile(full, "utf8"));
            files.push({
                fileName: f.name,
                relativePath: path.relative(workspaceRoot, full).replace(/\\/g, "/"),
                entitySet: parsed.entitySet || f.name.replace(/\.seed\.json$/, ""),
                recordCount: Array.isArray(parsed.records) ? parsed.records.length : 0,
            });
        } catch {
            files.push({ fileName: f.name, relativePath: path.relative(workspaceRoot, full).replace(/\\/g, "/"), entitySet: "invalid", recordCount: 0 });
        }
    }
    return { ok: true, files };
}

export async function exportSeedData(workspaceRoot, { entitySet, select = "", top = 25, confirm = false } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    const cleanSet = String(entitySet || "").trim();
    if (!/^[a-z0-9_]+$/i.test(cleanSet)) return { ok: false, error: "Invalid Dataverse entitySet name." };
    const cap = Math.max(1, Math.min(100, Number(top) || 25));
    const sel = String(select || "").trim();
    const qs = sel ? `?$select=${encodeURIComponent(sel)}&$top=${cap}` : `?$top=${cap}`;
    const res = await dvFetch(workspaceRoot, `/${cleanSet}${qs}`);
    if (!res.ok) return { ok: false, error: `HTTP ${res.status}: ${res.text.slice(0, 300)}` };
    const records = (res.json?.value || []).map((row) => {
        const clean = {};
        for (const [k, v] of Object.entries(row)) {
            if (k.startsWith("@") || k.includes("@")) continue;
            if (v !== null && v !== undefined) clean[k] = v;
        }
        return clean;
    });
    const dir = path.join(workspaceRoot, "src", "power-platform", "seed-data");
    await mkdir(dir, { recursive: true });
    const outPath = path.join(dir, `${cleanSet}.seed.json`);
    const payload = {
        format: "dynamics-ude-seed-data-v1",
        entitySet: cleanSet,
        exportedAt: new Date().toISOString(),
        records,
    };
    await writeFile(outPath, JSON.stringify(payload, null, 2) + "\n", "utf8");
    return {
        ok: true,
        entitySet: cleanSet,
        count: records.length,
        relativePath: path.relative(workspaceRoot, outPath).replace(/\\/g, "/"),
    };
}

export async function upsertSeedData(workspaceRoot, { fileName, confirm = false } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    const cleanFile = path.basename(String(fileName || ""));
    if (!/^[A-Za-z0-9_.-]+\.seed\.json$/.test(cleanFile)) return { ok: false, error: "Invalid seed file name." };
    const full = path.join(workspaceRoot, "src", "power-platform", "seed-data", cleanFile);
    if (!existsSync(full)) return { ok: false, error: `Seed file not found: ${cleanFile}` };
    const parsed = JSON.parse(await readFile(full, "utf8"));
    const entitySet = String(parsed.entitySet || "");
    if (!/^[a-z0-9_]+$/i.test(entitySet)) return { ok: false, error: "Invalid entitySet in seed file." };
    const records = Array.isArray(parsed.records) ? parsed.records : [];
    let succeeded = 0;
    const errors = [];
    for (const rec of records.slice(0, 50)) {
        const r = await dvFetch(workspaceRoot, `/${entitySet}`, { method: "POST", body: rec });
        if (r.ok) succeeded++;
        else errors.push(`HTTP ${r.status}: ${r.text.slice(0, 120)}`);
    }
    return { ok: errors.length === 0, entitySet, attempted: Math.min(records.length, 50), succeeded, errors: errors.slice(0, 5) };
}

// =========================================================================
// 6. ADMIN CLOUD FLOW RUN HISTORY FALLBACK (pac power-automate)
// =========================================================================
export async function getAdminFlowRunsFallback(workspaceRoot, workflowUniqueId) {
    if (!/^[0-9a-f-]{36}$/i.test(String(workflowUniqueId || ""))) {
        return { ok: false, raw: "Invalid flow GUID." };
    }
    const [runsRes, actsRes] = await Promise.all([
        runPac(["power-automate", "list-flow-runs", "--flow-id", workflowUniqueId], workspaceRoot, 20000),
        runPac(["power-automate", "list-flow-actions", "--flow-id", workflowUniqueId], workspaceRoot, 20000),
    ]);
    return {
        ok: runsRes.ok || actsRes.ok,
        runsRaw: runsRes.output,
        actionsRaw: actsRes.output,
    };
}
