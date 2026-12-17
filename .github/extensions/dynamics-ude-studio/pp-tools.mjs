// Standalone Power Platform Pro-Code & Admin Visual Tools (zero external dependencies)
// Covers: Live Dataverse Metadata Browser, Plug-in Trace Log Viewer, Solution Layers & Dependencies,
// Environment Variables & Connection References Manager, Dataverse Request Studio (REST Builder),
// SQL-to-FetchXML Transpiler + Live Execution, Security Role Matrix & RetrievePrincipalAccess Checker,
// Cloud Flow Run History, Ribbon/Command Bar & Web Resource Diff/Publisher, Early-Bound C# / TypeScript Codegen,
// Multi-Language Dataverse Translation Manager, and PCF / Canvas (.pa.yaml) / Generative Pages (.tsx) Inspector.

import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, readdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";
import { loadWorkspaceEnv, parseFlowDefinitionJson, resolveActiveEnvironment } from "./metadata.mjs";

const execFileAsync = promisify(execFile);
const tokenCache = new Map();
const tokenInFlight = new Map();

export function clearPpToolsCaches() {
    tokenCache.clear();
    tokenInFlight.clear();
}

function azExe() {
    return process.platform === "win32" ? "az.cmd" : "az";
}

function pacExe() {
    return process.platform === "win32" ? "pac.exe" : "pac";
}

async function resolveDataverseUrl(workspaceRoot) {
    const active = await resolveActiveEnvironment(workspaceRoot);
    return active.dataverseUrl;
}

async function getAccessToken(resourceUrl) {
    const clean = String(resourceUrl || "").replace(/\/+$/, "");
    if (!/^https:\/\/[A-Za-z0-9.-]+$/.test(clean)) {
        throw new Error(`Invalid HTTPS resource URL: ${clean}`);
    }
    const cached = tokenCache.get(clean);
    if (cached && cached.expiresAt > Date.now() + 60_000) return cached.token;
    if (tokenInFlight.has(clean)) return await tokenInFlight.get(clean);

    const promise = execFileAsync(
        azExe(),
        ["account", "get-access-token", "--resource", clean, "--query", "accessToken", "-o", "tsv"],
        { timeout: 25000, maxBuffer: 1024 * 1024, windowsHide: true, shell: process.platform === "win32" }
    )
        .then(({ stdout }) => {
            const token = stdout.trim();
            if (!token) throw new Error("Empty Entra ID token. Run `az login` first.");
            tokenCache.set(clean, { token, expiresAt: Date.now() + 10 * 60_000 });
            return token;
        })
        .finally(() => {
            tokenInFlight.delete(clean);
        });

    tokenInFlight.set(clean, promise);
    return await promise;
}

async function dvFetch(workspaceRoot, relativePath, { method = "GET", body = null, extraHeaders = {} } = {}) {
    const base = await resolveDataverseUrl(workspaceRoot);
    if (!base) throw new Error("DATAVERSE_URL is not configured in .env.local.");
    const token = await getAccessToken(base);
    const rel = relativePath.startsWith("/") ? relativePath : `/${relativePath}`;
    const url = rel.startsWith("/api/") ? `${base}${rel}` : `${base}/api/data/v9.2${rel}`;
    const headers = {
        Authorization: `Bearer ${token}`,
        Accept: "application/json",
        "OData-MaxVersion": "4.0",
        "OData-Version": "4.0",
        Prefer: 'odata.include-annotations="*"',
        ...extraHeaders,
    };
    const init = { method, headers };
    if (body !== null && method !== "GET" && method !== "DELETE") {
        headers["Content-Type"] = "application/json; charset=utf-8";
        init.body = typeof body === "string" ? body : JSON.stringify(body);
    }
    const res = await fetch(url, init);
    const text = await res.text();
    let json = null;
    try { json = text ? JSON.parse(text) : null; } catch { /* non-json */ }
    return { ok: res.ok, status: res.status, statusText: res.statusText, url, json, text, base };
}

function labelText(lbl) {
    return lbl?.UserLocalizedLabel?.Label || lbl?.LocalizedLabels?.[0]?.Label || "";
}

// =========================================================================
// 1. LIVE DATAVERSE METADATA BROWSER (EntityDefinitions, Columns, Choices, Rels, Keys)
// =========================================================================
export async function listDataverseTables(workspaceRoot, filter = "") {
    try {
        const res = await dvFetch(
            workspaceRoot,
            "/EntityDefinitions?$select=LogicalName,SchemaName,EntitySetName,DisplayName,PrimaryIdAttribute,PrimaryNameAttribute,IsCustomEntity,IsManaged,DataProviderId,IsActivity,OwnershipType"
        );
        if (!res.ok) return { ok: false, error: `HTTP ${res.status}: ${res.text.slice(0, 300)}`, tables: [] };

        // Detect workspace publisher prefix (e.g. std_) from .env.local if configured
        let wsPrefix = (process.env.PP_PREFIX || "").trim().toLowerCase();
        const envFile = path.join(workspaceRoot, ".env.local");
        if (!wsPrefix && existsSync(envFile)) {
            const raw = await readFile(envFile, "utf8");
            const m = raw.match(/^PP_PREFIX=(.*)$/m);
            if (m) wsPrefix = m[1].trim().replace(/^["']|["']$/g, "").toLowerCase();
        }
        const prefixToken = wsPrefix ? `${wsPrefix}_` : "";

        const q = String(filter || "").trim().toLowerCase();
        const CORE_STD = new Set(["account", "contact", "systemuser", "team", "businessunit", "lead", "opportunity", "incident", "salesorder", "quote", "product", "task", "email", "annotation"]);
        let tables = (res.json?.value || []).map((e) => {
            const ln = String(e.LogicalName || "");
            const isVirtual = Boolean(e.DataProviderId) || ln.startsWith("mserp_");
            const isManaged = Boolean(e.IsManaged);
            const isCustom = Boolean(e.IsCustomEntity);
            const isWorkspace = Boolean(prefixToken && ln.startsWith(prefixToken)) || (isCustom && !isManaged && !isVirtual);
            const kind = isWorkspace ? "Unmanaged" : isVirtual ? "Virtual" : !isCustom ? "Standard" : "Managed";
            const rank = (prefixToken && ln.startsWith(prefixToken)) ? 0
                : isWorkspace ? 1
                : CORE_STD.has(ln) ? 2
                : isVirtual ? 3
                : !isCustom ? 4
                : 5;
            return {
                logicalName: ln,
                schemaName: e.SchemaName,
                entitySetName: e.EntitySetName || "",
                displayName: labelText(e.DisplayName) || ln,
                primaryId: e.PrimaryIdAttribute || "",
                primaryName: e.PrimaryNameAttribute || "",
                isCustom,
                isManaged,
                isWorkspace,
                isVirtual,
                kind,
                rank,
                ownership: e.OwnershipType || "",
            };
        });
        if (q === "__workspace__") {
            tables = tables.filter((t) => t.isWorkspace);
        } else if (q === "__virtual__") {
            tables = tables.filter((t) => t.isVirtual);
        } else if (q === "__standard__") {
            tables = tables.filter((t) => !t.isCustom && !t.isVirtual);
        } else if (q) {
            tables = tables.filter((t) =>
                t.logicalName.toLowerCase().includes(q) ||
                t.displayName.toLowerCase().includes(q) ||
                t.entitySetName.toLowerCase().includes(q)
            );
        }
        tables.sort((a, b) => (a.rank !== b.rank ? a.rank - b.rank : a.logicalName.localeCompare(b.logicalName)));
        return { ok: true, total: tables.length, tables: tables.slice(0, 250) };
    } catch (err) {
        return { ok: false, error: err.message, tables: [] };
    }
}

export async function getDataverseTableMetadata(workspaceRoot, logicalName) {
    const clean = String(logicalName || "").trim();
    if (!/^[a-z0-9_]+$/i.test(clean)) return { ok: false, error: "Invalid logical table name." };
    try {
        const [entRes, attrRes, pickRes, oneToManyRes, manyToOneRes, manyToManyRes, keysRes] = await Promise.all([
            dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${clean}')?$select=LogicalName,SchemaName,EntitySetName,DisplayName,Description,PrimaryIdAttribute,PrimaryNameAttribute,IsCustomEntity,IsAuditEnabled,ChangeTrackingEnabled,OwnershipType`),
            dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${clean}')/Attributes?$select=LogicalName,SchemaName,AttributeType,DisplayName,IsCustomAttribute,RequiredLevel,IsValidForRead,IsValidForCreate,IsValidForUpdate`),
            dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${clean}')/Attributes/Microsoft.Dynamics.CRM.PicklistAttributeMetadata?$select=LogicalName&$expand=OptionSet($select=Name,IsGlobal,Options)`),
            dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${clean}')/OneToManyRelationships?$select=SchemaName,ReferencedEntity,ReferencingEntity,ReferencingAttribute`),
            dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${clean}')/ManyToOneRelationships?$select=SchemaName,ReferencedEntity,ReferencingEntity,ReferencingAttribute`),
            dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${clean}')/ManyToManyRelationships?$select=SchemaName,Entity1LogicalName,Entity2LogicalName,IntersectEntityName`),
            dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${clean}')/Keys?$select=LogicalName,SchemaName,DisplayName,KeyAttributes,EntityKeyIndexStatus`),
        ]);
        if (!entRes.ok) return { ok: false, error: `HTTP ${entRes.status}: ${entRes.text.slice(0, 300)}` };

        // Map picklist options by attribute logical name
        const optionMap = new Map();
        for (const p of pickRes.json?.value || []) {
            const opts = (p.OptionSet?.Options || []).map((o) => ({
                value: o.Value,
                label: labelText(o.Label) || String(o.Value),
            }));
            optionMap.set(p.LogicalName, {
                name: p.OptionSet?.Name || "",
                isGlobal: Boolean(p.OptionSet?.IsGlobal),
                options: opts,
            });
        }

        // Detect polymorphic lookups (same referencing attribute pointing to >1 referenced entities)
        const lookupTargets = new Map();
        for (const r of manyToOneRes.json?.value || []) {
            const key = r.ReferencingAttribute;
            if (!key) continue;
            if (!lookupTargets.has(key)) lookupTargets.set(key, []);
            lookupTargets.get(key).push(r.ReferencedEntity);
        }

        const attributes = (attrRes.json?.value || [])
            .map((a) => ({
                logicalName: a.LogicalName,
                schemaName: a.SchemaName,
                displayName: labelText(a.DisplayName) || a.LogicalName,
                type: a.AttributeType || "",
                isCustom: Boolean(a.IsCustomAttribute),
                required: a.RequiredLevel?.Value || "None",
                choices: optionMap.get(a.LogicalName) || null,
                lookupTargets: lookupTargets.get(a.LogicalName) || [],
                isPolymorphic: (lookupTargets.get(a.LogicalName) || []).length > 1,
            }))
            .sort((a, b) => (a.isCustom !== b.isCustom ? (a.isCustom ? -1 : 1) : a.logicalName.localeCompare(b.logicalName)));

        const e = entRes.json;
        return {
            ok: true,
            entity: {
                logicalName: e.LogicalName,
                schemaName: e.SchemaName,
                entitySetName: e.EntitySetName,
                displayName: labelText(e.DisplayName) || e.LogicalName,
                description: labelText(e.Description) || "",
                primaryId: e.PrimaryIdAttribute,
                primaryName: e.PrimaryNameAttribute,
                isCustom: Boolean(e.IsCustomEntity),
                auditEnabled: Boolean(e.IsAuditEnabled?.Value),
                changeTracking: Boolean(e.ChangeTrackingEnabled),
                ownership: e.OwnershipType || "",
            },
            attributes,
            oneToMany: (oneToManyRes.json?.value || []).slice(0, 80).map((r) => ({
                schemaName: r.SchemaName, target: r.ReferencingEntity, field: r.ReferencingAttribute,
            })),
            manyToOne: (manyToOneRes.json?.value || []).slice(0, 80).map((r) => ({
                schemaName: r.SchemaName, target: r.ReferencedEntity, field: r.ReferencingAttribute,
            })),
            manyToMany: (manyToManyRes.json?.value || []).slice(0, 50).map((r) => ({
                schemaName: r.SchemaName, entity1: r.Entity1LogicalName, entity2: r.Entity2LogicalName, intersect: r.IntersectEntityName,
            })),
            keys: (keysRes.json?.value || []).map((k) => ({
                logicalName: k.LogicalName, displayName: labelText(k.DisplayName) || k.SchemaName,
                attributes: k.KeyAttributes || [], status: k.EntityKeyIndexStatus || "",
            })),
        };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

// =========================================================================
// 2. PLUG-IN TRACE LOG VIEWER (plugintracelogs)
// =========================================================================
export async function getPluginTraceLogs(workspaceRoot, { top = 40, filter = "", errorsOnly = false } = {}) {
    try {
        const cap = Math.max(1, Math.min(100, Number(top) || 40));
        const res = await dvFetch(
            workspaceRoot,
            `/plugintracelogs?$select=plugintracelogid,typename,messagename,primaryentity,mode,operationtype,depth,performanceexecutionduration,correlationid,createdon,exceptiondetails,messageblock&$orderby=createdon desc&$top=${cap}`
        );
        if (!res.ok) return { ok: false, error: `HTTP ${res.status}: ${res.text.slice(0, 300)}`, logs: [] };
        const q = String(filter || "").trim().toLowerCase();
        let logs = (res.json?.value || []).map((l) => ({
            id: l.plugintracelogid,
            typeName: l.typename || "",
            messageName: l.messagename || "",
            entity: l.primaryentity || "",
            mode: l.mode === 0 ? "Sync" : l.mode === 1 ? "Async" : String(l.mode ?? ""),
            depth: l.depth ?? 1,
            durationMs: l.performanceexecutionduration ?? 0,
            correlationId: l.correlationid || "",
            createdOn: l.createdon || "",
            hasError: Boolean(l.exceptiondetails && l.exceptiondetails.trim()),
            exception: l.exceptiondetails || "",
            trace: l.messageblock || "",
        }));
        if (errorsOnly) logs = logs.filter((l) => l.hasError);
        if (q) {
            logs = logs.filter((l) =>
                l.typeName.toLowerCase().includes(q) ||
                l.messageName.toLowerCase().includes(q) ||
                l.entity.toLowerCase().includes(q) ||
                l.exception.toLowerCase().includes(q) ||
                l.trace.toLowerCase().includes(q)
            );
        }
        return { ok: true, count: logs.length, logs };
    } catch (err) {
        return { ok: false, error: err.message, logs: [] };
    }
}

// =========================================================================
// 3. SOLUTION LAYERS & DEPENDENCY INSPECTOR (msdyn_componentlayers + RetrieveDependenciesForDelete)
// =========================================================================
const COMPONENT_TYPE_MAP = {
    1: { label: "Entity", layerName: "Entity" },
    2: { label: "Attribute", layerName: "Attribute" },
    9: { label: "OptionSet", layerName: "OptionSet" },
    20: { label: "Security Role", layerName: "Role" },
    24: { label: "Form", layerName: "SystemForm" },
    26: { label: "Saved View", layerName: "SavedQuery" },
    29: { label: "Workflow / Flow", layerName: "Workflow" },
    60: { label: "System Form", layerName: "SystemForm" },
    61: { label: "Web Resource", layerName: "WebResource" },
    62: { label: "SiteMap", layerName: "SiteMap" },
    80: { label: "Model-Driven App", layerName: "AppModule" },
    91: { label: "Plug-in Assembly", layerName: "PluginAssembly" },
    92: { label: "Plug-in Step", layerName: "SDKMessageProcessingStep" },
    380: { label: "Env Variable Def", layerName: "EnvironmentVariableDefinition" },
    381: { label: "Env Variable Val", layerName: "EnvironmentVariableValue" },
    10051: { label: "Custom API", layerName: "CustomAPI" },
};

export async function getSolutionLayers(workspaceRoot, { solutionName = "" } = {}) {
    try {
        const solRes = await dvFetch(
            workspaceRoot,
            `/solutions?$select=solutionid,uniquename,friendlyname,version,ismanaged&$filter=isvisible eq true&$orderby=ismanaged asc,friendlyname asc&$top=60`
        );
        if (!solRes.ok) return { ok: false, error: `HTTP ${solRes.status}: ${solRes.text.slice(0, 260)}` };
        const solutions = solRes.json?.value || [];
        let preferredLocal = process.env.PP_SOLUTION || "";
        if (!preferredLocal) {
            const solRoot = path.join(workspaceRoot, "src", "power-platform", "solutions");
            if (existsSync(solRoot)) {
                const dirs = (await readdir(solRoot, { withFileTypes: true })).filter((d) => d.isDirectory());
                if (dirs.length) preferredLocal = dirs[0].name;
            }
        }
        const picked = (solutionName
            ? solutions.find((s) => s.uniquename.toLowerCase() === solutionName.toLowerCase())
            : (preferredLocal && solutions.find((s) => s.uniquename.toLowerCase() === preferredLocal.toLowerCase())) ||
              solutions.find((s) => !s.ismanaged && s.uniquename !== "Default")) || solutions[0];

        if (!picked) return { ok: true, solutions: [], selectedSolution: null, components: [], activeLayerWarnings: [] };

        const compRes = await dvFetch(
            workspaceRoot,
            `/solutioncomponents?$select=solutioncomponentid,objectid,componenttype,rootcomponentbehavior&$filter=_solutionid_value eq ${picked.solutionid}&$top=40`
        );
        const rawComps = compRes.json?.value || [];

        // Probe solution layers for up to 15 components in parallel (bounded & fast!)
        const components = await Promise.all(
            rawComps.slice(0, 15).map(async (c) => {
                const meta = COMPONENT_TYPE_MAP[c.componenttype] || { label: `Type ${c.componenttype}`, layerName: "" };
                let layers = [];
                let hasActiveLayer = false;
                if (meta.layerName) {
                    const lr = await dvFetch(
                        workspaceRoot,
                        `/msdyn_componentlayers?$select=msdyn_name,msdyn_solutionname,msdyn_order,msdyn_publishername,msdyn_solutioncomponentname&$filter=msdyn_componentid eq ${c.objectid} and msdyn_solutioncomponentname eq '${meta.layerName}'`
                    );
                    if (lr.ok) {
                        layers = (lr.json?.value || [])
                            .map((x) => ({
                                name: x.msdyn_name || "",
                                solution: x.msdyn_solutionname || "",
                                order: x.msdyn_order ?? 0,
                                publisher: x.msdyn_publishername || "",
                            }))
                            .sort((a, b) => a.order - b.order);
                        hasActiveLayer = layers.some((l) => l.solution.toLowerCase() === "active");
                    }
                }
                let depCount = 0;
                const depRes = await dvFetch(
                    workspaceRoot,
                    `/RetrieveDependenciesForDelete(ObjectId=${c.objectid},ComponentType=${c.componenttype})`
                );
                if (depRes.ok) {
                    depCount = (depRes.json?.EntityCollection?.Entities || []).length;
                }
                return {
                    objectId: c.objectid,
                    componentType: c.componenttype,
                    typeLabel: meta.label,
                    layerComponentName: meta.layerName,
                    name: layers[0]?.name || c.objectid,
                    layers,
                    hasActiveLayer,
                    dependencyCount: depCount,
                };
            })
        );

        const activeLayerWarnings = components.filter((c) => c.hasActiveLayer);
        return {
            ok: true,
            solutions: solutions.map((s) => ({
                id: s.solutionid, uniqueName: s.uniquename, friendlyName: s.friendlyname || s.uniquename,
                version: s.version, managed: Boolean(s.ismanaged),
            })),
            selectedSolution: {
                uniqueName: picked.uniquename, friendlyName: picked.friendlyname || picked.uniquename,
                version: picked.version, managed: Boolean(picked.ismanaged), totalComponents: rawComps.length,
            },
            components,
            activeLayerWarnings,
        };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

export async function removeActiveSolutionLayer(workspaceRoot, { componentId, layerComponentName, confirm } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    if (!/^[0-9a-f-]{36}$/i.test(String(componentId || ""))) return { ok: false, error: "Invalid component GUID." };
    if (!/^[A-Za-z0-9_]+$/.test(String(layerComponentName || ""))) return { ok: false, error: "Invalid component type name." };
    try {
        const res = await dvFetch(workspaceRoot, "/RemoveActiveCustomizations", {
            method: "POST",
            body: {
                SolutionComponentName: layerComponentName,
                ComponentId: componentId,
            },
        });
        return {
            ok: res.ok,
            status: res.status,
            message: res.ok ? `Removed Active unmanaged layer for ${layerComponentName} (${componentId}).` : res.text.slice(0, 350),
        };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

// =========================================================================
// 4. ENVIRONMENT VARIABLES & CONNECTION REFERENCES MANAGER
// =========================================================================
export async function getEnvVarsAndConnections(workspaceRoot) {
    try {
        const [evRes, crRes] = await Promise.all([
            dvFetch(workspaceRoot, "/environmentvariabledefinitions?$select=environmentvariabledefinitionid,schemaname,displayname,type,defaultvalue,ismanaged&$expand=environmentvariabledefinition_environmentvariablevalue($select=environmentvariablevalueid,value)&$orderby=ismanaged asc,schemaname asc&$top=80"),
            dvFetch(workspaceRoot, "/connectionreferences?$select=connectionreferenceid,connectionreferencelogicalname,connectionreferencedisplayname,connectorid,connectionid,statecode,ismanaged&$orderby=ismanaged asc,connectionreferencelogicalname asc&$top=80"),
        ]);
        const TYPE_LBL = { 100000000: "String", 100000001: "Number", 100000002: "Yes/No", 100000003: "JSON", 100000004: "Data Source", 100000005: "Secret" };
        const envVars = (evRes.json?.value || []).map((v) => {
            const cur = v.environmentvariabledefinition_environmentvariablevalue?.[0];
            return {
                definitionId: v.environmentvariabledefinitionid,
                schemaName: v.schemaname,
                displayName: v.displayname || v.schemaname,
                type: TYPE_LBL[v.type] || String(v.type ?? ""),
                defaultValue: v.defaultvalue ?? "",
                currentValueId: cur?.environmentvariablevalueid || "",
                currentValue: cur?.value ?? "",
                managed: Boolean(v.ismanaged),
            };
        });
        const connectionReferences = (crRes.json?.value || []).map((c) => ({
            id: c.connectionreferenceid,
            logicalName: c.connectionreferencelogicalname,
            displayName: c.connectionreferencedisplayname || c.connectionreferencelogicalname,
            connector: String(c.connectorid || "").split("/").pop() || c.connectorid || "",
            connectionId: c.connectionid || "",
            status: c.connectionid ? "Bound" : "Unbound (Needs Rebind)",
            managed: Boolean(c.ismanaged),
        }));
        return { ok: true, envVars, connectionReferences };
    } catch (err) {
        return { ok: false, error: err.message, envVars: [], connectionReferences: [] };
    }
}

export async function updateEnvVarValue(workspaceRoot, { definitionId, schemaName, value, currentValueId, confirm } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    if (!/^[0-9a-f-]{36}$/i.test(String(definitionId || ""))) return { ok: false, error: "Invalid definitionId GUID." };
    try {
        let res;
        if (currentValueId && /^[0-9a-f-]{36}$/i.test(currentValueId)) {
            res = await dvFetch(workspaceRoot, `/environmentvariablevalues(${currentValueId})`, {
                method: "PATCH",
                body: { value: String(value ?? "") },
            });
        } else {
            res = await dvFetch(workspaceRoot, "/environmentvariablevalues", {
                method: "POST",
                body: {
                    schemaname: schemaName,
                    value: String(value ?? ""),
                    "EnvironmentVariableDefinitionId@odata.bind": `/environmentvariabledefinitions(${definitionId})`,
                },
            });
        }
        return { ok: res.ok, status: res.status, message: res.ok ? `Updated ${schemaName} value.` : res.text.slice(0, 300) };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

// =========================================================================
// 5. DATAVERSE REQUEST STUDIO (REST BUILDER) — Read-Only Default, Human-Confirmed Writes
// =========================================================================
export async function executeDataverseRequest(workspaceRoot, { method = "GET", relativePath = "/WhoAmI", body = null, allowWrite = false, confirm = false } = {}) {
    const m = String(method || "GET").toUpperCase();
    if (!["GET", "POST", "PATCH", "DELETE"].includes(m)) {
        return { ok: false, error: `Unsupported HTTP method: ${m}` };
    }
    if (m !== "GET" && (!allowWrite || confirm !== true)) {
        return { ok: false, error: `Write method ${m} is blocked until "Allow Writes" is enabled and human-confirmed.` };
    }
    const cleanPath = String(relativePath || "").trim();
    if (!cleanPath || /^https?:\/\//i.test(cleanPath) || cleanPath.includes("..")) {
        return { ok: false, error: "Provide a relative Dataverse Web API path (e.g. /WhoAmI or /accounts?$top=5)." };
    }
    const t0 = Date.now();
    try {
        const res = await dvFetch(workspaceRoot, cleanPath, { method: m, body });
        return {
            ok: res.ok,
            method: m,
            status: res.status,
            statusText: res.statusText,
            durationMs: Date.now() - t0,
            url: res.url,
            data: res.json ?? res.text,
        };
    } catch (err) {
        return { ok: false, method: m, durationMs: Date.now() - t0, error: err.message };
    }
}

// =========================================================================
// 6. STANDALONE ZERO-DEPENDENCY SQL-TO-FETCHXML TRANSPILER (SQL 4 CDS Style)
// =========================================================================
function xmlEsc(v) {
    return String(v ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&apos;");
}

function parseSqlCondition(expr) {
    const s = expr.trim();
    const isNull = s.match(/^([A-Za-z0-9_.]+)\s+IS\s+(NOT\s+)?NULL$/i);
    if (isNull) {
        const col = isNull[1].split(".").pop();
        return `<condition attribute='${xmlEsc(col)}' operator='${isNull[2] ? "not-null" : "null"}'/>`;
    }
    const inMatch = s.match(/^([A-Za-z0-9_.]+)\s+IN\s*\(([^)]+)\)$/i);
    if (inMatch) {
        const col = inMatch[1].split(".").pop();
        const vals = inMatch[2].split(",").map((x) => x.trim().replace(/^['"]|['"]$/g, ""));
        return `<condition attribute='${xmlEsc(col)}' operator='in'>${vals.map((v) => `<value>${xmlEsc(v)}</value>`).join("")}</condition>`;
    }
    const bin = s.match(/^([A-Za-z0-9_.]+)\s*(=|!=|<>|>=|<=|>|<|LIKE)\s*(.+)$/i);
    if (!bin) throw new Error(`Unsupported WHERE condition: ${s}`);
    const col = bin[1].split(".").pop();
    const rawOp = bin[2].toUpperCase();
    const opMap = { "=": "eq", "!=": "ne", "<>": "ne", ">": "gt", ">=": "ge", "<": "lt", "<=": "le", LIKE: "like" };
    const val = bin[3].trim().replace(/^['"]|['"]$/g, "");
    return `<condition attribute='${xmlEsc(col)}' operator='${opMap[rawOp]}' value='${xmlEsc(val)}'/>`;
}

export function transpileSqlToFetchXml(sql) {
    const clean = String(sql || "").trim().replace(/;+\s*$/, "").replace(/\s+/g, " ");
    const m = clean.match(/^SELECT\s+(?:TOP\s+(\d+)\s+)?(.+?)\s+FROM\s+([A-Za-z0-9_]+)(?:\s+(?:AS\s+)?([A-Za-z0-9_]+))?(.*)$/i);
    if (!m) {
        throw new Error("Expected syntax: SELECT [TOP N] col1, col2 FROM <entity> [JOIN ...] [WHERE ...] [ORDER BY ...]");
    }
    const top = Math.min(250, Math.max(1, Number(m[1]) || 25));
    const selectList = m[2].trim();
    const entity = m[3].trim();
    let rest = (m[5] || "").trim();

    // Extract optional JOIN clauses
    const joins = [];
    const joinRe = /^(INNER|LEFT)?\s*JOIN\s+([A-Za-z0-9_]+)(?:\s+(?:AS\s+)?([A-Za-z0-9_]+))?\s+ON\s+([A-Za-z0-9_.]+)\s*=\s*([A-Za-z0-9_.]+)\s*/i;
    while (joinRe.test(rest)) {
        const jm = rest.match(joinRe);
        joins.push({
            linkType: (jm[1] || "INNER").toLowerCase() === "left" ? "outer" : "inner",
            name: jm[2],
            alias: jm[3] || jm[2],
            left: jm[4].split(".").pop(),
            right: jm[5].split(".").pop(),
        });
        rest = rest.slice(jm[0].length).trim();
    }

    // Extract optional WHERE & ORDER BY
    let wherePart = "";
    let orderPart = "";
    const orderIdx = rest.search(/\bORDER\s+BY\b/i);
    if (orderIdx >= 0) {
        orderPart = rest.slice(orderIdx).replace(/^ORDER\s+BY\s+/i, "").trim();
        rest = rest.slice(0, orderIdx).trim();
    }
    if (/^WHERE\b/i.test(rest)) {
        wherePart = rest.replace(/^WHERE\s+/i, "").trim();
    }

    const attrs = selectList === "*"
        ? "    <all-attributes />"
        : selectList.split(",").map((c) => {
            const col = c.trim().split(/\s+/)[0].split(".").pop();
            return `    <attribute name='${xmlEsc(col)}' />`;
        }).join("\n");

    let filterXml = "";
    if (wherePart) {
        const isOr = /\s+OR\s+/i.test(wherePart) && !/\s+AND\s+/i.test(wherePart);
        const parts = wherePart.split(isOr ? /\s+OR\s+/i : /\s+AND\s+/i);
        const conds = parts.map((p) => `      ${parseSqlCondition(p)}`).join("\n");
        filterXml = `\n    <filter type='${isOr ? "or" : "and"}'>\n${conds}\n    </filter>`;
    }

    let orderXml = "";
    if (orderPart) {
        orderXml = "\n" + orderPart.split(",").map((o) => {
            const [rawCol, dir] = o.trim().split(/\s+/);
            const col = rawCol.split(".").pop();
            const desc = String(dir || "").toUpperCase() === "DESC" ? "true" : "false";
            return `    <order attribute='${xmlEsc(col)}' descending='${desc}' />`;
        }).join("\n");
    }

    let joinXml = "";
    if (joins.length) {
        joinXml = "\n" + joins.map((j) =>
            `    <link-entity name='${xmlEsc(j.name)}' from='${xmlEsc(j.right)}' to='${xmlEsc(j.left)}' alias='${xmlEsc(j.alias)}' link-type='${j.linkType}' />`
        ).join("\n");
    }

    const fetchXml = `<fetch top='${top}'>\n  <entity name='${xmlEsc(entity)}'>\n${attrs}${filterXml}${orderXml}${joinXml}\n  </entity>\n</fetch>`;
    return { entity, fetchXml };
}

export async function executeSqlQuery(workspaceRoot, { sql = "" } = {}) {
    try {
        const { entity, fetchXml } = transpileSqlToFetchXml(sql);
        // Resolve exact EntitySetName via metadata (falls back to standard pluralization)
        let entitySet = entity.endsWith("y") ? `${entity.slice(0, -1)}ies` : `${entity}s`;
        const meta = await dvFetch(workspaceRoot, `/EntityDefinitions(LogicalName='${entity}')?$select=EntitySetName`);
        if (meta.ok && meta.json?.EntitySetName) entitySet = meta.json.EntitySetName;

        const res = await dvFetch(workspaceRoot, `/${encodeURIComponent(entitySet)}?fetchXml=${encodeURIComponent(fetchXml)}`);
        if (!res.ok) return { ok: false, sql, fetchXml, entitySet, error: `HTTP ${res.status}: ${res.text.slice(0, 350)}` };
        const rows = (res.json?.value || []).map((row) => {
            const out = {};
            for (const [k, v] of Object.entries(row)) {
                if (k.startsWith("@odata")) continue;
                if (k.includes("@OData.Community.Display.V1.FormattedValue")) {
                    out[k.split("@")[0]] = v;
                } else if (k.includes("@Microsoft.Dynamics.CRM.")) {
                    continue;
                } else if (!(k in out)) {
                    out[k] = v;
                }
            }
            return out;
        });
        const columns = Array.from(new Set(rows.flatMap((r) => Object.keys(r)))).slice(0, 18);
        return { ok: true, sql, fetchXml, entitySet, count: rows.length, columns, rows };
    } catch (err) {
        return { ok: false, sql, error: err.message };
    }
}

// =========================================================================
// 7. SECURITY ROLE MATRIX & RETRIEVEPRINCIPALACCESS CHECKER
// =========================================================================
const DEPTH_MAP = { 1: "User", 2: "BU", 4: "Parent-Child BU", 8: "Org" };
const PRIV_PREFIXES = [
    ["prvCreate", "Create"],
    ["prvRead", "Read"],
    ["prvWrite", "Write"],
    ["prvDelete", "Delete"],
    ["prvAppendTo", "AppendTo"],
    ["prvAppend", "Append"],
    ["prvAssign", "Assign"],
    ["prvShare", "Share"],
];

export async function getSecurityRoleMatrix(workspaceRoot, { roleId = "" } = {}) {
    try {
        const [rolesRes, usersRes] = await Promise.all([
            dvFetch(workspaceRoot, "/roles?$select=roleid,name,ismanaged&$filter=_parentroleid_value eq null&$orderby=ismanaged asc,name asc&$top=80"),
            dvFetch(workspaceRoot, "/systemusers?$select=systemuserid,fullname,internalemailaddress&$filter=isdisabled eq false&$top=30"),
        ]);
        if (!rolesRes.ok) return { ok: false, error: `HTTP ${rolesRes.status}: ${rolesRes.text.slice(0, 260)}` };
        const roles = (rolesRes.json?.value || []).map((r) => ({
            id: r.roleid, name: r.name, managed: Boolean(r.ismanaged),
        }));
        const users = (usersRes.json?.value || []).map((u) => ({
            id: u.systemuserid, name: u.fullname, email: u.internalemailaddress || "",
        }));
        const picked = (roleId
            ? roles.find((r) => r.id === roleId)
            : roles.find((r) => !r.managed && !r.name.startsWith("(") && !/^Basic /i.test(r.name)) ||
              roles.find((r) => /^System Administrator$/i.test(r.name)) ||
              roles.find((r) => !r.managed)) || roles[0];
        if (!picked) return { ok: true, roles, users, selectedRole: null, matrix: [] };

        const privRes = await dvFetch(
            workspaceRoot,
            `/roleprivilegescollection?$select=privilegeid,privilegedepthmask&$filter=roleid eq ${picked.id}&$top=250`
        );
        const rolePrivs = privRes.json?.value || [];
        const depthById = new Map(rolePrivs.map((p) => [p.privilegeid, DEPTH_MAP[p.privilegedepthmask] || String(p.privilegedepthmask)]));

        // Fetch privilege names via role expand
        const expRes = await dvFetch(
            workspaceRoot,
            `/roles(${picked.id})/roleprivileges_association?$select=privilegeid,name&$top=250`
        );
        const byEntity = new Map();
        for (const p of expRes.json?.value || []) {
            const name = p.name || "";
            const depth = depthById.get(p.privilegeid) || "User";
            for (const [pref, col] of PRIV_PREFIXES) {
                if (name.startsWith(pref)) {
                    const ent = name.slice(pref.length);
                    if (!byEntity.has(ent)) byEntity.set(ent, { entity: ent });
                    byEntity.get(ent)[col] = depth;
                    break;
                }
            }
        }
        const matrix = Array.from(byEntity.values()).sort((a, b) => a.entity.localeCompare(b.entity));
        return { ok: true, roles, users, selectedRole: picked, matrix };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

export async function checkPrincipalAccess(workspaceRoot, { userId, entitySet, recordId } = {}) {
    if (!/^[0-9a-f-]{36}$/i.test(String(userId || ""))) return { ok: false, error: "Select a valid user GUID." };
    if (!/^[0-9a-f-]{36}$/i.test(String(recordId || ""))) return { ok: false, error: "Enter a valid record GUID." };
    if (!/^[a-z0-9_]+$/i.test(String(entitySet || ""))) return { ok: false, error: "Enter a valid entity set name (e.g. accounts)." };
    try {
        const target = encodeURIComponent(JSON.stringify({ "@odata.id": `${entitySet}(${recordId})` }));
        const res = await dvFetch(
            workspaceRoot,
            `/systemusers(${userId})/Microsoft.Dynamics.CRM.RetrievePrincipalAccess(Target=@t)?@t=${target}`
        );
        if (!res.ok) return { ok: false, error: `HTTP ${res.status}: ${res.text.slice(0, 320)}` };
        return {
            ok: true,
            accessRights: res.json?.AccessRights || "None",
        };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

// =========================================================================
// 8. CLOUD & AGENT FLOW CATALOG (SOLUTION MEMBERSHIP + DRIFT) & RUN HISTORY
// =========================================================================
async function resolveSolutionFlowIds(workspaceRoot, solutionUniqueName) {
    const cleanSol = String(solutionUniqueName || "").replace(/'/g, "''").trim();
    if (!cleanSol) return { solutionFound: false, ids: new Set() };
    const solRes = await dvFetch(
        workspaceRoot,
        `/solutions?$select=solutionid,uniquename,friendlyname&$filter=uniquename eq '${cleanSol}'&$top=1`
    );
    const solRow = solRes.ok ? solRes.json?.value?.[0] : null;
    if (!solRow?.solutionid) return { solutionFound: false, ids: new Set() };
    const compRes = await dvFetch(
        workspaceRoot,
        `/solutioncomponents?$select=objectid&$filter=_solutionid_value eq ${solRow.solutionid} and componenttype eq 29&$top=500`
    );
    const ids = new Set(
        (compRes.ok ? compRes.json?.value || [] : [])
            .map((c) => String(c.objectid || "").replace(/[{}]/g, "").toLowerCase())
            .filter(Boolean)
    );
    return { solutionFound: true, solutionId: solRow.solutionid, ids };
}

export async function getSolutionFlowsCatalog(workspaceRoot, { solutionUniqueName = "", workflowId = "", includeSecondary = false } = {}) {
    try {
        const catFilter = includeSecondary
            ? "(category eq 5 or category eq 6 or category eq 0 or category eq 4)"
            : "category eq 5";
        const [solMembership, wfRes] = await Promise.all([
            resolveSolutionFlowIds(workspaceRoot, solutionUniqueName),
            dvFetch(
                workspaceRoot,
                `/workflows?$select=workflowid,workflowidunique,name,category,statecode,ismanaged,modifiedon,description&$filter=${catFilter} and type eq 1&$orderby=modifiedon desc&$top=100`
            ),
        ]);
        if (!wfRes.ok) return { ok: false, error: `HTTP ${wfRes.status}: ${wfRes.text.slice(0, 260)}` };
        const CAT_LABEL = { 0: "Classic", 4: "BPF", 5: "Cloud", 6: "Desktop" };
        const flows = (wfRes.json?.value || []).map((f) => {
            const id = String(f.workflowid || "").toLowerCase();
            return {
                workflowId: id,
                uniqueId: String(f.workflowidunique || f.workflowid || "").toLowerCase(),
                name: f.name || id,
                category: f.category,
                flowKind: CAT_LABEL[f.category] || "Cloud",
                isSecondary: f.category !== 5,
                state: f.statecode === 1 ? "Activated" : f.statecode === 2 ? "Suspended" : "Draft",
                managed: Boolean(f.ismanaged),
                modifiedOn: f.modifiedon || "",
                description: f.description || "",
                inLiveSolution: solMembership.ids.has(id),
            };
        });

        let detail = null;
        if (workflowId && /^[0-9a-f-]{36}$/i.test(String(workflowId).trim())) {
            const dRes = await dvFetch(
                workspaceRoot,
                `/workflows(${workflowId.trim()})?$select=workflowid,workflowidunique,name,category,statecode,ismanaged,modifiedon,description,clientdata`
            );
            if (dRes.ok && dRes.json) {
                const row = dRes.json;
                const parsed = row.clientdata ? parseFlowDefinitionJson(row.clientdata) : null;
                detail = {
                    workflowId: String(row.workflowid || "").toLowerCase(),
                    name: row.name || "",
                    category: row.category,
                    flowKind: row.category === 6 ? "Desktop" : row.category === 5 ? (parsed?.flowKind || "Cloud") : (CAT_LABEL[row.category] || "Classic"),
                    state: row.statecode === 1 ? "Activated" : row.statecode === 2 ? "Suspended" : "Draft",
                    managed: Boolean(row.ismanaged),
                    modifiedOn: row.modifiedon || "",
                    description: row.description || "",
                    inLiveSolution: solMembership.ids.has(String(row.workflowid || "").toLowerCase()),
                    triggers: parsed?.triggers || [],
                    actions: parsed?.actions || [],
                    connectionReferences: parsed?.connectionReferences || [],
                    envVarRefs: parsed?.envVarRefs || [],
                    hygieneIssues: parsed?.hygieneIssues || [],
                    hasClientData: Boolean(row.clientdata),
                };
            }
        }

        return {
            ok: true,
            solutionUniqueName,
            solutionFound: solMembership.solutionFound,
            liveSolutionFlowIds: Array.from(solMembership.ids),
            flows,
            detail,
        };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

export async function getCloudFlowRuns(workspaceRoot, { workflowId = "", solutionUniqueName = "" } = {}) {
    try {
        const [flowsRes, solMembership] = await Promise.all([
            dvFetch(
                workspaceRoot,
                "/workflows?$select=workflowid,name,statecode,modifiedon,workflowidunique&$filter=category eq 5 and type eq 1&$orderby=modifiedon desc&$top=60"
            ),
            solutionUniqueName ? resolveSolutionFlowIds(workspaceRoot, solutionUniqueName) : Promise.resolve({ solutionFound: false, ids: new Set() }),
        ]);
        if (!flowsRes.ok) return { ok: false, error: `HTTP ${flowsRes.status}: ${flowsRes.text.slice(0, 260)}` };
        let flows = (flowsRes.json?.value || []).map((f) => {
            const id = String(f.workflowid || "").toLowerCase();
            return {
                id,
                uniqueId: f.workflowidunique || f.workflowid,
                name: f.name,
                state: f.statecode === 1 ? "Activated" : "Draft",
                modifiedOn: f.modifiedon,
                inSolution: solMembership.ids.has(id),
            };
        });
        const totalEnvFlows = flows.length;
        if (solutionUniqueName && solMembership.solutionFound) {
            flows = flows.filter((f) => f.inSolution);
        }
        const normWfId = String(workflowId || "").toLowerCase();
        const picked = (normWfId ? flows.find((f) => f.id === normWfId) : flows[0]) || null;
        if (!picked) {
            return {
                ok: true,
                flows,
                totalEnvFlows,
                solutionUniqueName,
                solutionFound: solMembership.solutionFound,
                selectedFlow: null,
                runs: [],
                note: solutionUniqueName
                    ? `No Cloud Flows found in solution '${solutionUniqueName}' (${totalEnvFlows} flow(s) exist environment-wide).`
                    : "No Cloud Flows found.",
            };
        }

        // Try Dataverse native flowruns table (available when Dataverse flow run history is enabled)
        const runsRes = await dvFetch(
            workspaceRoot,
            `/flowruns?$select=flowrunid,name,status,starttime,endtime,triggertype,errorcode,errormessage&$filter=_workflowid_value eq ${picked.id}&$orderby=starttime desc&$top=15`
        );
        if (runsRes.ok) {
            const runs = (runsRes.json?.value || []).map((r) => ({
                id: r.flowrunid || r.name,
                status: r.status || "Unknown",
                startTime: r.starttime || "",
                endTime: r.endtime || "",
                trigger: r.triggertype || "",
                errorCode: r.errorcode || "",
                errorMessage: r.errormessage || "",
            }));
            return {
                ok: true,
                flows,
                totalEnvFlows,
                solutionUniqueName,
                solutionFound: solMembership.solutionFound,
                selectedFlow: picked,
                runs,
                source: "Dataverse flowruns",
            };
        }
        // Fallback to `pac power-automate list-flow-runs` & `list-flow-actions` (works even when Dataverse flowruns is disabled!)
        let adminRunsRaw = "";
        let adminActionsRaw = "";
        try {
            const { stdout: runsOut } = await execFileAsync(
                pacExe(),
                ["power-automate", "list-flow-runs", "--flow-id", picked.uniqueId],
                { cwd: workspaceRoot, timeout: 18000, maxBuffer: 2 * 1024 * 1024, windowsHide: true }
            );
            adminRunsRaw = runsOut.trim();
        } catch (e) {
            adminRunsRaw = (e.stdout || e.stderr || "").trim();
        }
        try {
            const { stdout: actsOut } = await execFileAsync(
                pacExe(),
                ["power-automate", "list-flow-actions", "--flow-id", picked.uniqueId],
                { cwd: workspaceRoot, timeout: 18000, maxBuffer: 2 * 1024 * 1024, windowsHide: true }
            );
            adminActionsRaw = actsOut.trim();
        } catch (e) {
            adminActionsRaw = (e.stdout || e.stderr || "").trim();
        }
        return {
            ok: true,
            flows,
            totalEnvFlows,
            solutionUniqueName,
            solutionFound: solMembership.solutionFound,
            selectedFlow: picked,
            runs: [],
            adminRunsRaw,
            adminActionsRaw,
            source: "pac power-automate",
            note: adminRunsRaw
                ? "Loaded via `pac power-automate` admin fallback (Dataverse `flowruns` table unavailable)."
                : `Dataverse 'flowruns' returned HTTP ${runsRes.status} and \`pac power-automate\` returned no runs.`,
        };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

// =========================================================================
// 9. COMMAND BAR / RIBBON INSPECTOR & WEB RESOURCE DIFF / PUBLISHER
// =========================================================================
async function walkFiles(dir, out = []) {
    if (!existsSync(dir)) return out;
    for (const d of await readdir(dir, { withFileTypes: true })) {
        const full = path.join(dir, d.name);
        if (d.isDirectory()) await walkFiles(full, out);
        else out.push(full);
    }
    return out;
}

export async function inspectRibbonAndWebResources(workspaceRoot) {
    const ppRoot = path.join(workspaceRoot, "src", "power-platform");
    const allFiles = await walkFiles(ppRoot);
    const ribbons = [];
    for (const f of allFiles.filter((x) => path.basename(x).toLowerCase() === "ribbondiff.xml")) {
        const xml = await readFile(f, "utf8");
        const entity = path.basename(path.dirname(f));
        const customActions = [...xml.matchAll(/<CustomAction\s+[^>]*Id="([^"]+)"/g)].map((m) => m[1]);
        const commands = [...xml.matchAll(/<CommandDefinition\s+[^>]*Id="([^"]+)"/g)].map((m) => m[1]);
        const enableRules = [...xml.matchAll(/<EnableRule\s+[^>]*Id="([^"]+)"/g)].map((m) => m[1]);
        const displayRules = [...xml.matchAll(/<DisplayRule\s+[^>]*Id="([^"]+)"/g)].map((m) => m[1]);
        ribbons.push({
            entity,
            relativePath: path.relative(workspaceRoot, f).replace(/\\/g, "/"),
            customActions,
            commands,
            enableRules,
            displayRules,
            isCustomized: customActions.length > 0 || commands.length > 0,
        });
    }

    const localWebRes = [];
    for (const f of allFiles.filter((x) => x.replace(/\\/g, "/").includes("/WebResources/") && !x.endsWith(".data.xml"))) {
        const content = await readFile(f, "utf8");
        localWebRes.push({
            name: path.basename(f),
            relativePath: path.relative(workspaceRoot, f).replace(/\\/g, "/"),
            sizeBytes: Buffer.byteLength(content, "utf8"),
            content,
        });
    }

    let liveWebResources = [];
    let liveError = "";
    try {
        const res = await dvFetch(
            workspaceRoot,
            "/webresourceset?$select=webresourceid,name,displayname,webresourcetype,modifiedon&$filter=ismanaged eq false&$orderby=modifiedon desc&$top=40"
        );
        if (res.ok) {
            const TYPE = { 1: "HTML", 2: "CSS", 3: "JS", 4: "XML", 5: "PNG", 6: "JPG", 7: "GIF", 11: "SVG" };
            liveWebResources = (res.json?.value || []).map((w) => ({
                id: w.webresourceid,
                name: w.name,
                displayName: w.displayname || w.name,
                type: TYPE[w.webresourcetype] || String(w.webresourcetype),
                modifiedOn: w.modifiedon,
                inRepo: localWebRes.some((l) => l.name.toLowerCase() === String(w.name).toLowerCase()),
            }));
        } else {
            liveError = `HTTP ${res.status}`;
        }
    } catch (err) {
        liveError = err.message;
    }

    return { ok: true, ribbons, localWebRes, liveWebResources, liveError };
}

export async function publishWebResource(workspaceRoot, { webResourceId, name, content, confirm } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    if (!/^[0-9a-f-]{36}$/i.test(String(webResourceId || ""))) return { ok: false, error: "Invalid webResourceId GUID." };
    try {
        const b64 = Buffer.from(String(content ?? ""), "utf8").toString("base64");
        const patch = await dvFetch(workspaceRoot, `/webresourceset(${webResourceId})`, {
            method: "PATCH",
            body: { content: b64 },
        });
        if (!patch.ok) return { ok: false, error: `Update failed (${patch.status}): ${patch.text.slice(0, 300)}` };
        const pub = await dvFetch(workspaceRoot, "/PublishXml", {
            method: "POST",
            body: {
                ParameterXml: `<importexportxml><webresources><webresource>{${webResourceId}}</webresource></webresources></importexportxml>`,
            },
        });
        return {
            ok: pub.ok,
            message: pub.ok ? `Updated & published Web Resource '${name}'.` : `Updated but publish failed: ${pub.text.slice(0, 260)}`,
        };
    } catch (err) {
        return { ok: false, error: err.message };
    }
}

// =========================================================================
// 10. EARLY-BOUND C# (pac modelbuilder) & STANDALONE TYPESCRIPT CODEGEN
// =========================================================================
const TS_TYPE_MAP = {
    String: "string", Memo: "string", Uniqueidentifier: "string", EntityName: "string",
    Integer: "number", BigInt: "number", Decimal: "number", Double: "number", Money: "number",
    Picklist: "number", State: "number", Status: "number", Boolean: "boolean", DateTime: "string",
    Lookup: "string", Customer: "string", Owner: "string",
};

export async function generateDataverseCode(workspaceRoot, { mode = "typescript", entities = [], confirm = false } = {}) {
    const cleanEntities = (Array.isArray(entities) ? entities : String(entities || "").split(","))
        .map((e) => e.trim())
        .filter((e) => /^[a-z0-9_]+$/i.test(e));
    if (!cleanEntities.length) return { ok: false, error: "Provide at least one valid entity logical name." };

    if (mode === "typescript") {
        const blocks = [
            "// Auto-generated by Dynamics UDE Studio from live Dataverse EntityDefinitions",
            `// Entities: ${cleanEntities.join(", ")}`,
            "",
        ];
        for (const ent of cleanEntities.slice(0, 10)) {
            const meta = await getDataverseTableMetadata(workspaceRoot, ent);
            if (!meta.ok) return { ok: false, error: `Metadata fetch failed for ${ent}: ${meta.error}` };
            const ifaceName = meta.entity.schemaName.replace(/[^A-Za-z0-9_]/g, "");
            blocks.push(`export const ${ifaceName}EntitySet = "${meta.entity.entitySetName}" as const;`);
            blocks.push(`export interface ${ifaceName}Record {`);
            for (const a of meta.attributes) {
                const tsType = TS_TYPE_MAP[a.type] || "unknown";
                const fieldKey = a.type === "Lookup" || a.type === "Owner" || a.type === "Customer"
                    ? `_${a.logicalName}_value`
                    : a.logicalName;
                blocks.push(`  /** ${a.displayName} (${a.type}) */`);
                blocks.push(`  ${fieldKey}?: ${tsType} | null;`);
            }
            blocks.push("}", "");
        }
        const code = blocks.join("\n");
        let savedPath = "";
        if (confirm === true) {
            const outDir = path.join(workspaceRoot, "src", "power-platform", "generated");
            await mkdir(outDir, { recursive: true });
            const outFile = path.join(outDir, "dataverse.types.d.ts");
            await writeFile(outFile, code, "utf8");
            savedPath = path.relative(workspaceRoot, outFile).replace(/\\/g, "/");
        }
        return { ok: true, mode: "typescript", code, savedPath };
    }

    if (mode === "earlybound_cs") {
        if (confirm !== true) return { ok: false, error: "Explicit human confirmation required to run `pac modelbuilder build`." };
        const outDir = path.join(workspaceRoot, "src", "power-platform", "generated", "earlybound");
        await mkdir(outDir, { recursive: true });
        try {
            const { stdout, stderr } = await execFileAsync(
                pacExe(),
                [
                    "modelbuilder", "build",
                    "--outdirectory", outDir,
                    "--entitynamesfilter", cleanEntities.join(";"),
                    "--namespace", "DynamicsUde.EarlyBound",
                    "--emitfieldsclasses",
                ],
                { cwd: workspaceRoot, timeout: 120000, maxBuffer: 4 * 1024 * 1024, windowsHide: true }
            );
            return {
                ok: true,
                mode: "earlybound_cs",
                savedPath: path.relative(workspaceRoot, outDir).replace(/\\/g, "/"),
                output: [stdout, stderr].filter(Boolean).join("\n").trim(),
            };
        } catch (err) {
            return { ok: false, mode: "earlybound_cs", error: err.stdout || err.stderr || err.message };
        }
    }

    return { ok: false, error: `Unknown codegen mode: ${mode}` };
}

// =========================================================================
// 11. MULTI-LANGUAGE DATAVERSE TRANSLATION MANAGER (Easy Translator Style)
// =========================================================================
export async function scanDataverseTranslations(workspaceRoot) {
    const ppRoot = path.join(workspaceRoot, "src", "power-platform", "solutions");
    const xmlFiles = (await walkFiles(ppRoot)).filter((f) => f.endsWith(".xml"));
    const rows = [];
    const lcids = new Set();
    for (const f of xmlFiles) {
        const rel = path.relative(workspaceRoot, f).replace(/\\/g, "/");
        const xml = await readFile(f, "utf8");
        for (const m of xml.matchAll(/<(LocalizedName|Description|label)\s+[^>]*description="([^"]*)"[^>]*languagecode="(\d+)"/gi)) {
            const text = m[2].trim();
            if (!text) continue;
            lcids.add(m[3]);
            rows.push({ file: rel, tag: m[1], lcid: m[3], text });
        }
        for (const m of xml.matchAll(/<(LocalizedName|Description|label)\s+[^>]*languagecode="(\d+)"[^>]*description="([^"]*)"/gi)) {
            const text = m[3].trim();
            if (!text) continue;
            lcids.add(m[2]);
            rows.push({ file: rel, tag: m[1], lcid: m[2], text });
        }
    }
    // Deduplicate
    const seen = new Set();
    const dedup = [];
    for (const r of rows) {
        const k = `${r.file}|${r.tag}|${r.lcid}|${r.text}`;
        if (seen.has(k)) continue;
        seen.add(k);
        dedup.push(r);
    }
    return { ok: true, lcids: Array.from(lcids).sort(), count: dedup.length, rows: dedup.slice(0, 300) };
}

// =========================================================================
// 12. PCF / CANVAS APP (.pa.yaml) / GENERATIVE PAGES (.tsx) STUDIO INSPECTOR
// =========================================================================
export async function scanProCodeArtifacts(workspaceRoot) {
    const ppRoot = path.join(workspaceRoot, "src", "power-platform");
    const files = await walkFiles(ppRoot);

    const pcfControls = [];
    for (const f of files.filter((x) => path.basename(x).toLowerCase() === "controlmanifest.input.xml")) {
        const xml = await readFile(f, "utf8");
        const ctrl = xml.match(/<control\s+([^>]+)>/i)?.[1] || "";
        const ns = ctrl.match(/namespace="([^"]+)"/i)?.[1] || "";
        const constructor = ctrl.match(/constructor="([^"]+)"/i)?.[1] || "";
        const version = ctrl.match(/version="([^"]+)"/i)?.[1] || "";
        const props = [...xml.matchAll(/<property\s+[^>]*name="([^"]+)"[^>]*of-type="([^"]+)"/gi)].map((m) => ({
            name: m[1], type: m[2],
        }));
        pcfControls.push({
            namespace: ns, constructor, version, properties: props,
            relativePath: path.relative(workspaceRoot, f).replace(/\\/g, "/"),
        });
    }

    const canvasScreens = [];
    for (const f of files.filter((x) => /\.(pa|fx)\.yaml$/i.test(x))) {
        const content = await readFile(f, "utf8");
        const controls = [...content.matchAll(/^\s{0,4}([A-Za-z0-9_]+)\s+As\s+([A-Za-z0-9_.]+)/gm)].map((m) => ({
            name: m[1], type: m[2],
        }));
        canvasScreens.push({
            name: path.basename(f),
            relativePath: path.relative(workspaceRoot, f).replace(/\\/g, "/"),
            controls,
            preview: content.slice(0, 1800),
        });
    }

    const generativePages = [];
    for (const f of files.filter((x) => x.endsWith(".tsx") && !x.replace(/\\/g, "/").includes("/node_modules/"))) {
        const content = await readFile(f, "utf8");
        generativePages.push({
            name: path.basename(f),
            relativePath: path.relative(workspaceRoot, f).replace(/\\/g, "/"),
            lines: content.split(/\r?\n/).length,
            preview: content.slice(0, 1800),
        });
    }

    return { ok: true, pcfControls, canvasScreens, generativePages };
}
