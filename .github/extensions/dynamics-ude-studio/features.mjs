import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import { existsSync } from "node:fs";
import { mkdir, readFile, rename, unlink, writeFile } from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";
import { loadWorkspaceEnv } from "./metadata.mjs";

const execFileAsync = promisify(execFile);
const tokenCache = new Map(); // resource -> { token, expiresAt }

async function loadExtendedEnv(workspaceRoot) {
    const base = await loadWorkspaceEnv(workspaceRoot);
    const extra = { FNO_BASE_URL: process.env.FNO_BASE_URL || "", DATAVERSE_URL: process.env.DATAVERSE_URL || "" };
    const envFile = path.join(workspaceRoot, ".env.local");
    if (existsSync(envFile)) {
        try {
            const raw = await readFile(envFile, "utf8");
            for (const line of raw.split(/\r?\n/)) {
                const t = line.trim();
                if (!t || t.startsWith("#")) continue;
                const eq = t.indexOf("=");
                if (eq <= 0) continue;
                const k = t.slice(0, eq).trim();
                if (!(k in extra)) continue;
                let v = t.slice(eq + 1).trim();
                if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
                    v = v.slice(1, -1);
                }
                if (!extra[k]) extra[k] = v.replace(/\/+$/, "");
            }
        } catch {
            // ignore
        }
    }
    return { ...base, ...extra };
}

async function atomicWrite(filePath, content) {
    const dir = path.dirname(filePath);
    await mkdir(dir, { recursive: true });
    const tmp = path.join(dir, `.tmp-${randomUUID()}`);
    try {
        await writeFile(tmp, content, "utf8");
        await rename(tmp, filePath);
    } catch (err) {
        await unlink(tmp).catch(() => {});
        throw err;
    }
}

async function getAzToken(resource) {
    const clean = String(resource || "").replace(/\/+$/, "");
    if (!/^https:\/\/[A-Za-z0-9._-]+$/i.test(clean)) {
        throw new Error(`Invalid HTTPS resource URL: ${clean}`);
    }
    const cached = tokenCache.get(clean);
    if (cached && cached.expiresAt > Date.now() + 60_000) {
        return cached.token;
    }
    const bin = process.platform === "win32" ? "az.cmd" : "az";
    const { stdout } = await execFileAsync(
        bin,
        ["account", "get-access-token", "--resource", clean, "--query", "accessToken", "-o", "tsv"],
        { timeout: 25_000, maxBuffer: 64 * 1024, shell: process.platform === "win32" }
    );
    const token = stdout.trim();
    if (!token) throw new Error(`Failed to acquire Entra ID token for ${clean}. Run 'az login' first.`);
    tokenCache.set(clean, { token, expiresAt: Date.now() + 10 * 60_000 });
    return token;
}

/* =========================================================================
 * 1. Find References / Where-Used & CoC Implementations (Read-Only, Bounded)
 * ========================================================================= */
export async function findReferences(workspaceRoot, { symbol, scope = "both" }) {
    const sym = String(symbol || "").trim();
    if (!sym || sym.length < 2 || !/^[A-Za-z0-9_.:@]+$/.test(sym)) {
        return { ok: false, symbol: sym, error: "Provide a valid symbol name (2+ chars, letters/digits/underscore/dot)." };
    }
    const env = await loadWorkspaceEnv(workspaceRoot);
    const roots = [];
    if ((scope === "both" || scope === "custom") && env.D365_CUSTOM_METADATA && existsSync(env.D365_CUSTOM_METADATA)) {
        roots.push({ kind: "Custom", root: env.D365_CUSTOM_METADATA });
    }
    if ((scope === "both" || scope === "reference") && env.D365_REF_METADATA && existsSync(env.D365_REF_METADATA)) {
        roots.push({ kind: "Reference", root: env.D365_REF_METADATA });
    }
    if (!roots.length) {
        return { ok: false, symbol: sym, error: "No configured metadata root found." };
    }

    const cocHits = [];
    const extHits = [];
    const refHits = [];
    const cleanName = sym.split(".")[0];

    for (const { kind, root } of roots) {
        // Fast excluded rg for exact word / substring references (capped per file)
        const args = [
            "-n",
            "-F",
            "--max-count", "3",
            "--iglob", "*.xml",
            "--iglob", "!**/XppMetadata/**",
            "--iglob", "!**/bin/**",
            "--iglob", "!**/AxIgnoreDiagnosticList/**",
            "--iglob", "!**/AxReport/**",
            sym,
            root,
        ];
        try {
            const { stdout } = await execFileAsync("rg", args, {
                cwd: workspaceRoot,
                timeout: 20_000,
                maxBuffer: 2 * 1024 * 1024,
            });
            for (const line of stdout.split(/\r?\n/)) {
                if (!line) continue;
                // Format on Windows: C:\path\file.xml:123:snippet
                const m = line.match(/^([A-Za-z]:[^:]+|[^:]+):(\d+):(.*)$/);
                if (!m) continue;
                const full = m[1];
                const lineNo = Number(m[2]);
                const snippet = m[3].trim().slice(0, 140);
                const rel = path.relative(root, full).replace(/\\/g, "/");
                const parts = rel.split("/");
                const axType = parts.find((p) => /^ax[a-z]/i.test(p)) || "";
                const elName = path.basename(full, ".xml");
                const item = {
                    source: kind,
                    packageName: parts[0] || "",
                    modelName: parts[1] || "",
                    axType,
                    element: elName,
                    line: lineNo,
                    snippet,
                    relativePath: rel,
                };
                if (/\[ExtensionOf\(/i.test(snippet)) {
                    if (cocHits.length < 40) cocHits.push(item);
                } else if (/Extension$/i.test(axType) && elName.toLowerCase().startsWith(cleanName.toLowerCase() + ".")) {
                    if (extHits.length < 40) extHits.push(item);
                } else if (refHits.length < 80) {
                    refHits.push(item);
                }
            }
        } catch (err) {
            if (err.code !== 1) {
                // Non-empty timeout/error: continue gracefully with partial results
            }
        }
    }

    return {
        ok: true,
        symbol: sym,
        scope,
        counts: { coc: cocHits.length, extensions: extHits.length, references: refHits.length },
        cocHits,
        extHits,
        refHits,
    };
}

/* =========================================================================
 * 2A. Interactive Label Editor (Human-UI-Only, Atomic Write)
 * ========================================================================= */
export async function saveLabelEntry(workspaceRoot, { fileId, locale = "en-US", key, text, comment = "" }) {
    const cleanKey = String(key || "").trim();
    const cleanText = String(text || "").trim();
    const cleanComment = String(comment || "").replace(/\r?\n/g, " ").trim();
    if (!/^[A-Za-z][A-Za-z0-9_]{1,80}$/.test(cleanKey)) {
        return { ok: false, error: "Label key must start with a letter and use only letters, digits, or underscore." };
    }
    if (!cleanText) {
        return { ok: false, error: "Label text cannot be empty." };
    }

    const env = await loadWorkspaceEnv(workspaceRoot);
    const pkg = env.D365_PACKAGE || "MyFactory";
    const mod = env.D365_MODEL || pkg;
    const lblFileId = String(fileId || env.D365_LABEL_FILE || "MyFactory").trim();
    if (!/^[A-Za-z0-9_]+$/.test(lblFileId) || !/^[A-Za-z0-9-]+$/.test(locale)) {
        return { ok: false, error: "Invalid label file ID or locale." };
    }

    const targetPath = path.resolve(
        env.D365_CUSTOM_METADATA,
        pkg,
        mod,
        "AxLabelFile",
        "LabelResources",
        locale,
        `${lblFileId}.${locale}.label.txt`
    );
    if (!targetPath.toLowerCase().startsWith(path.resolve(env.D365_CUSTOM_METADATA).toLowerCase())) {
        return { ok: false, error: "Target label path escapes custom metadata root." };
    }

    let raw = "";
    if (existsSync(targetPath)) {
        raw = (await readFile(targetPath, "utf8")).replace(/^\uFEFF/, "");
    }
    const lines = raw.split(/\r?\n/);
    const entries = [];
    let current = null;
    for (const line of lines) {
        if (/^\s*;/.test(line)) {
            if (current) current.comment = line.replace(/^\s*;\s*/, "").trim();
            continue;
        }
        const eq = line.indexOf("=");
        if (eq > 0) {
            current = { key: line.slice(0, eq).trim(), text: line.slice(eq + 1).trim(), comment: "" };
            entries.push(current);
        }
    }

    const existing = entries.find((e) => e.key.toLowerCase() === cleanKey.toLowerCase());
    let action = "added";
    if (existing) {
        existing.key = cleanKey;
        existing.text = cleanText;
        if (cleanComment) existing.comment = cleanComment;
        action = "updated";
    } else {
        entries.push({ key: cleanKey, text: cleanText, comment: cleanComment });
    }

    const outLines = [];
    for (const e of entries) {
        outLines.push(`${e.key}=${e.text}`);
        if (e.comment) outLines.push(` ;${e.comment}`);
    }
    const finalText = "\uFEFF" + outLines.join("\r\n") + "\r\n";
    await atomicWrite(targetPath, finalText);

    return { ok: true, action, token: `@${lblFileId}:${cleanKey}`, filePath: targetPath };
}

/* =========================================================================
 * 2B. One-Click "Create Extension" Scaffolding (Human-UI-Only, Custom Model Only)
 * ========================================================================= */
export async function createExtensionScaffold(workspaceRoot, { targetElement, extensionKind, newName = "" }) {
    const env = await loadWorkspaceEnv(workspaceRoot);
    const customRoot = env.D365_CUSTOM_METADATA;
    if (!customRoot) return { ok: false, error: "D365_CUSTOM_METADATA is not configured." };
    const pkg = env.D365_PACKAGE || "MyFactory";
    const mod = env.D365_MODEL || pkg;
    const prefix = (env.D365_PREFIX || "MYF").toUpperCase();
    const target = String(targetElement || "").trim();
    const cleanNew = String(newName || "").trim();

    if (!/^[A-Za-z][A-Za-z0-9_]*$/.test(target) && !["enum", "edt"].includes(extensionKind)) {
        return { ok: false, error: "Invalid target element name." };
    }

    let axType = "";
    let fileName = "";
    let xml = "";

    if (extensionKind === "table_extension") {
        axType = "AxTableExtension";
        fileName = `${target}.${prefix}Extension.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\r\n<AxTableExtension xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\r\n\t<Name>${target}.${prefix}Extension</Name>\r\n\t<FieldGroupExtensions />\r\n\t<FieldGroups />\r\n\t<FieldModifications />\r\n\t<Fields />\r\n\t<FullTextIndexes />\r\n\t<Indexes />\r\n\t<Mappings />\r\n\t<PropertyModifications />\r\n\t<RelationExtensions />\r\n\t<RelationModifications />\r\n\t<Relations />\r\n</AxTableExtension>\r\n`;
    } else if (extensionKind === "form_extension") {
        axType = "AxFormExtension";
        fileName = `${target}.${prefix}Extension.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\r\n<AxFormExtension xmlns:i="http://www.w3.org/2001/XMLSchema-instance" xmlns="Microsoft.Dynamics.AX.Metadata.V6">\r\n\t<Name>${target}.${prefix}Extension</Name>\r\n\t<ControlModifications />\r\n\t<Controls />\r\n\t<DataSourceModifications />\r\n\t<DataSourceReferences />\r\n\t<DataSources />\r\n\t<Parts />\r\n\t<PropertyModifications />\r\n</AxFormExtension>\r\n`;
    } else if (extensionKind === "data_entity_extension") {
        axType = "AxDataEntityViewExtension";
        fileName = `${target}.${prefix}Extension.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\r\n<AxDataEntityViewExtension xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\r\n\t<Name>${target}.${prefix}Extension</Name>\r\n\t<DataSources />\r\n\t<FieldGroupExtensions />\r\n\t<FieldGroups />\r\n\t<FieldModifications />\r\n\t<Fields />\r\n\t<Mappings />\r\n\t<PropertyModifications />\r\n\t<Relations />\r\n</AxDataEntityViewExtension>\r\n`;
    } else if (extensionKind === "coc_table" || extensionKind === "coc_class" || extensionKind === "coc_form") {
        axType = "AxClass";
        const clsName = `${target}_${prefix}_Extension`;
        fileName = `${clsName}.xml`;
        const attrFn = extensionKind === "coc_table" ? "tableStr" : extensionKind === "coc_form" ? "formStr" : "classStr";
        xml = `<?xml version="1.0" encoding="utf-8"?>\r\n<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\r\n\t<Name>${clsName}</Name>\r\n\t<SourceCode>\r\n\t\t<Declaration><![CDATA[\r\n/// <summary>\r\n/// Chain of Command extension for <c>${target}</c>.\r\n/// </summary>\r\n[ExtensionOf(${attrFn}(${target}))]\r\nfinal class ${clsName}\r\n{\r\n}\r\n]]></Declaration>\r\n\t\t<Methods />\r\n\t</SourceCode>\r\n</AxClass>\r\n`;
    } else if (extensionKind === "enum") {
        if (!/^[A-Za-z][A-Za-z0-9_]{1,60}$/.test(cleanNew)) return { ok: false, error: "Provide a valid enum name." };
        const eName = cleanNew.toUpperCase().startsWith(prefix) ? cleanNew : `${prefix}${cleanNew}`;
        axType = "AxEnum";
        fileName = `${eName}.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\r\n<AxEnum xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\r\n\t<Name>${eName}</Name>\r\n\t<UseEnumValue>No</UseEnumValue>\r\n\t<EnumValues>\r\n\t\t<AxEnumValue>\r\n\t\t\t<Name>None</Name>\r\n\t\t</AxEnumValue>\r\n\t</EnumValues>\r\n\t<IsExtensible>true</IsExtensible>\r\n</AxEnum>\r\n`;
    } else if (extensionKind === "edt") {
        if (!/^[A-Za-z][A-Za-z0-9_]{1,60}$/.test(cleanNew)) return { ok: false, error: "Provide a valid EDT name." };
        const edtName = cleanNew.toUpperCase().startsWith(prefix) ? cleanNew : `${prefix}${cleanNew}`;
        axType = "AxEdt";
        fileName = `${edtName}.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\r\n<AxEdt xmlns=""\r\n\ti:type="AxEdtString" xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\r\n\t<Name>${edtName}</Name>\r\n\t<ArrayElements />\r\n\t<Relations />\r\n\t<TableReferences />\r\n\t<StringSize>60</StringSize>\r\n</AxEdt>\r\n`;
    } else {
        return { ok: false, error: `Unsupported extensionKind "${extensionKind}".` };
    }

    const destPath = path.resolve(customRoot, pkg, mod, axType, fileName);
    if (!destPath.toLowerCase().startsWith(path.resolve(customRoot).toLowerCase())) {
        return { ok: false, error: "Path escapes D365_CUSTOM_METADATA." };
    }
    if (existsSync(destPath)) {
        return { ok: false, error: `Element ${axType}/${fileName} already exists in ${mod}.` };
    }

    await atomicWrite(destPath, xml);
    const elName = fileName.replace(/\.xml$/i, "");
    return {
        ok: true,
        id: `${mod}/${axType}/${elName}`,
        name: elName,
        axType,
        relativePath: path.relative(workspaceRoot, destPath).replace(/\\/g, "/"),
    };
}

/* =========================================================================
 * 2C. In-Canvas X++ Method / Declaration Editor (Human-UI-Only, Custom Model Only)
 * ========================================================================= */
export async function saveCustomClassMethod(workspaceRoot, { filePath, methodName, newSource }) {
    const env = await loadWorkspaceEnv(workspaceRoot);
    const customRoot = path.resolve(env.D365_CUSTOM_METADATA || "");
    const targetPath = path.resolve(String(filePath || ""));
    if (!customRoot || !targetPath.toLowerCase().startsWith(customRoot.toLowerCase()) || !existsSync(targetPath)) {
        return { ok: false, error: "Can only save X++ methods inside D365_CUSTOM_METADATA." };
    }
    if (String(newSource || "").includes("]]>")) {
        return { ok: false, error: "Source code cannot contain raw CDATA terminator ']]>'." };
    }

    const xml = await readFile(targetPath, "utf8");
    const cleanSrc = `\r\n${String(newSource || "").replace(/\r?\n/g, "\r\n").trimEnd()}\r\n`;
    let updated;

    if (methodName === "__DECLARATION__") {
        if (!/<Declaration><!\[CDATA\[[\s\S]*?\]\]><\/Declaration>/.test(xml)) {
            return { ok: false, error: "Declaration CDATA block not found in XML." };
        }
        updated = xml.replace(
            /<Declaration><!\[CDATA\[[\s\S]*?\]\]><\/Declaration>/,
            () => `<Declaration><![CDATA[${cleanSrc}]]></Declaration>`
        );
    } else {
        const escapedName = String(methodName || "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        const re = new RegExp(
            `(<Method>\\s*<Name>${escapedName}<\\/Name>\\s*<Source><!\\[CDATA\\[)[\\s\\S]*?(\\]\\]><\\/Source>\\s*<\\/Method>)`
        );
        if (!re.test(xml)) {
            return { ok: false, error: `Method "${methodName}" not found in class XML.` };
        }
        updated = xml.replace(re, (_, pre, post) => `${pre}${cleanSrc}${post}`);
    }

    await atomicWrite(targetPath, updated);
    return { ok: true, methodName, savedAt: new Date().toISOString() };
}

/* =========================================================================
 * 3. Live UDE Data Browser (F&O OData + Dataverse Web API via az login)
 * ========================================================================= */
export async function queryLiveUdeData(workspaceRoot, { source = "fno", entity, company = "usmf", filter = "", select = "", top = 25 }) {
    const env = await loadExtendedEnv(workspaceRoot);
    const cleanEntity = String(entity || "").trim();
    if (!/^[A-Za-z0-9_]+$/.test(cleanEntity)) {
        return { ok: false, error: "Entity / table set name must be alphanumeric/underscore (e.g. CustomersV3 or mserp_custcustomerv3entities)." };
    }
    const cap = Math.min(100, Math.max(1, Number(top) || 25));

    try {
        if (source === "dataverse") {
            if (!env.DATAVERSE_URL) return { ok: false, error: "DATAVERSE_URL is not set in .env.local." };
            const token = await getAzToken(env.DATAVERSE_URL);
            const params = new URLSearchParams({ $top: String(cap) });
            if (filter && String(filter).trim()) params.set("$filter", String(filter).trim());
            if (select && String(select).trim()) params.set("$select", String(select).trim());
            const url = `${env.DATAVERSE_URL}/api/data/v9.2/${cleanEntity}?${params.toString()}`;
            const resp = await fetch(url, {
                headers: {
                    Authorization: `Bearer ${token}`,
                    Accept: "application/json",
                    "OData-MaxVersion": "4.0",
                    "OData-Version": "4.0",
                    Prefer: 'odata.include-annotations="OData.Community.Display.V1.FormattedValue"',
                },
            });
            if (!resp.ok) {
                const errTxt = await resp.text();
                return { ok: false, error: `Dataverse HTTP ${resp.status}: ${errTxt.slice(0, 400)}` };
            }
            const json = await resp.json();
            const rawRows = Array.isArray(json.value) ? json.value : [];
            const rows = rawRows.map((r) => {
                const clean = {};
                for (const [k, v] of Object.entries(r)) {
                    if (k.startsWith("@odata") || k.includes("@OData.Community")) continue;
                    const fmt = r[`${k}@OData.Community.Display.V1.FormattedValue`];
                    clean[k] = fmt !== undefined ? fmt : v;
                }
                return clean;
            });
            const columns = rows.length ? Object.keys(rows[0]).slice(0, 14) : [];
            return { ok: true, source, entity: cleanEntity, count: rows.length, columns, rows };
        }

        // Default: F&O OData
        if (!env.FNO_BASE_URL) return { ok: false, error: "FNO_BASE_URL is not set in .env.local." };
        const token = await getAzToken(env.FNO_BASE_URL);
        const params = new URLSearchParams({ "cross-company": "true", $top: String(cap) });
        const filters = [];
        if (company && /^[A-Za-z0-9]{2,8}$/.test(company.trim())) {
            filters.push(`dataAreaId eq '${company.trim().toLowerCase()}'`);
        }
        if (filter && String(filter).trim()) filters.push(`(${String(filter).trim()})`);
        if (filters.length) params.set("$filter", filters.join(" and "));
        if (select && String(select).trim()) params.set("$select", String(select).trim());
        const url = `${env.FNO_BASE_URL}/data/${cleanEntity}?${params.toString()}`;
        const resp = await fetch(url, {
            headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
        });
        if (!resp.ok) {
            const errTxt = await resp.text();
            return { ok: false, error: `F&O OData HTTP ${resp.status}: ${errTxt.slice(0, 400)}` };
        }
        const json = await resp.json();
        const rawRows = Array.isArray(json.value) ? json.value : [];
        const rows = rawRows.map((r) => {
            const clean = {};
            for (const [k, v] of Object.entries(r)) {
                if (!k.startsWith("@odata")) clean[k] = v;
            }
            return clean;
        });
        const columns = rows.length ? Object.keys(rows[0]).slice(0, 14) : [];
        return { ok: true, source: "fno", entity: cleanEntity, company, count: rows.length, columns, rows };
    } catch (err) {
        return { ok: false, error: err?.message || String(err) };
    }
}

/* =========================================================================
 * 4. Human-Confirmed UDE Deploy / DB Sync / Virtual Table Refresh
 *    (Strictly Human-UI-Only — NEVER registered as an agent canvas action!)
 * ========================================================================= */
export async function runHumanUdeOperation(workspaceRoot, { operation, entityName = "CustCustomerV3Entity", confirm = false }) {
    if (confirm !== true) {
        return { ok: false, error: "Explicit human confirmation is required before running UDE deploy/sync operations." };
    }
    const env = await loadExtendedEnv(workspaceRoot);
    const t0 = Date.now();

    if (operation === "refresh_vt") {
        if (!env.DATAVERSE_URL) return { ok: false, error: "DATAVERSE_URL is not set in .env.local." };
        const cleanName = String(entityName || "CustCustomerV3Entity").trim();
        if (!/^[A-Za-z0-9_]+$/.test(cleanName)) return { ok: false, error: "Invalid F&O Data Entity physical name." };
        try {
            const token = await getAzToken(env.DATAVERSE_URL);
            const hdr = {
                Authorization: `Bearer ${token}`,
                Accept: "application/json",
                "OData-MaxVersion": "4.0",
                "OData-Version": "4.0",
                "Content-Type": "application/json; charset=utf-8",
            };
            const qUrl = `${env.DATAVERSE_URL}/api/data/v9.2/mserp_financeandoperationsentities?$filter=mserp_physicalname eq '${cleanName}'&$select=mserp_financeandoperationsentityid,mserp_hasbeengenerated`;
            const found = await (await fetch(qUrl, { headers: hdr })).json();
            const row = found?.value?.[0];
            if (!row) return { ok: false, error: `Virtual entity catalog entry '${cleanName}' not found in Dataverse.` };
            const id = row.mserp_financeandoperationsentityid;
            const body = row.mserp_hasbeengenerated ? { mserp_refresh: true } : { mserp_hasbeengenerated: true };
            const patch = await fetch(`${env.DATAVERSE_URL}/api/data/v9.2/mserp_financeandoperationsentities(${id})`, {
                method: "PATCH",
                headers: hdr,
                body: JSON.stringify(body),
            });
            if (!patch.ok) {
                return { ok: false, error: `Virtual Table refresh HTTP ${patch.status}: ${(await patch.text()).slice(0, 400)}` };
            }
            return {
                ok: true,
                operation,
                durationMs: Date.now() - t0,
                output: `Dataverse Virtual Table '${cleanName}' (${row.mserp_hasbeengenerated ? "refreshed" : "generated"}) cleanly on UDE.`,
            };
        } catch (err) {
            return { ok: false, operation, durationMs: Date.now() - t0, error: err?.message || String(err) };
        }
    }

    const cmdMap = {
        compile: ["package", "compile", "--package-type", "erp"],
        deploy: ["package", "deploy", "--package-type", "erp", "--db-sync", "None"],
        dbsync: ["package", "db-sync", "--db-sync", "Full"],
    };
    const args = cmdMap[operation];
    if (!args) return { ok: false, error: `Unsupported UDE operation "${operation}".` };

    try {
        const { stdout, stderr } = await execFileAsync("pac", args, {
            cwd: workspaceRoot,
            timeout: operation === "dbsync" ? 900_000 : 300_000,
            maxBuffer: 2 * 1024 * 1024,
        });
        return {
            ok: true,
            operation,
            durationMs: Date.now() - t0,
            output: [stdout, stderr].filter(Boolean).join("\n").trim().slice(-12000),
        };
    } catch (err) {
        return {
            ok: false,
            operation,
            durationMs: Date.now() - t0,
            output: [err.stdout, err.stderr, err.message].filter(Boolean).join("\n").trim().slice(-12000),
            error: `pac ${args.join(" ")} failed.`,
        };
    }
}
