import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { readFile, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import { loadWorkspaceEnv } from "./metadata.mjs";

const execFileAsync = promisify(execFile);
const dvTokenCache = new Map();

async function loadDataverseUrl(workspaceRoot) {
    let url = process.env.DATAVERSE_URL || "";
    const envFile = path.join(workspaceRoot, ".env.local");
    if (!url && existsSync(envFile)) {
        try {
            const raw = await readFile(envFile, "utf8");
            for (const line of raw.split(/\r?\n/)) {
                const t = line.trim();
                if (!t || t.startsWith("#")) continue;
                const m = t.match(/^DATAVERSE_URL=(.*)$/);
                if (m) {
                    url = m[1].trim().replace(/^["']|["']$/g, "");
                    break;
                }
            }
        } catch {
            // ignore
        }
    }
    return url.replace(/\/+$/, "");
}

async function getDataverseToken(dvUrl) {
    const clean = String(dvUrl || "").replace(/\/+$/, "");
    if (!/^https:\/\/[A-Za-z0-9._-]+$/i.test(clean)) {
        throw new Error("DATAVERSE_URL is not configured as a valid HTTPS URL in .env.local.");
    }
    const cached = dvTokenCache.get(clean);
    if (cached && cached.expiresAt > Date.now() + 60_000) return cached.token;
    const bin = process.platform === "win32" ? "az.cmd" : "az";
    const { stdout } = await execFileAsync(
        bin,
        ["account", "get-access-token", "--resource", clean, "--query", "accessToken", "-o", "tsv"],
        { timeout: 25_000, maxBuffer: 64 * 1024, shell: process.platform === "win32" }
    );
    const token = stdout.trim();
    if (!token) throw new Error("Failed to acquire Dataverse Entra ID token. Run 'az login' first.");
    dvTokenCache.set(clean, { token, expiresAt: Date.now() + 10 * 60_000 });
    return token;
}

async function dvGet(dvUrl, token, relPath, formatted = false) {
    const headers = {
        Authorization: `Bearer ${token}`,
        Accept: "application/json",
        "OData-MaxVersion": "4.0",
        "OData-Version": "4.0",
    };
    if (formatted) {
        headers.Prefer = 'odata.include-annotations="OData.Community.Display.V1.FormattedValue"';
    }
    const resp = await fetch(`${dvUrl}/api/data/v9.2/${relPath}`, { headers });
    if (!resp.ok) {
        const txt = await resp.text();
        throw new Error(`HTTP ${resp.status}: ${txt.slice(0, 300)}`);
    }
    return resp.json();
}

/* =========================================================================
 * 1. Power Platform Tools for VS Code parity: Auth Profiles & Environments
 * ========================================================================= */
export async function getPacAuthAndEnvironments(workspaceRoot) {
    const out = { ok: true, authRaw: "", envsRaw: "", authProfiles: [], environments: [] };
    try {
        const { stdout } = await execFileAsync("pac", ["auth", "list"], { cwd: workspaceRoot, timeout: 20_000, maxBuffer: 256 * 1024 });
        out.authRaw = stdout.trim();
        for (const line of stdout.split(/\r?\n/)) {
            const m = line.match(/^\[\s*(\d+)\s*\]\s+(\*?)\s*(\S+)\s+(\S+)\s+(\S+)\s+(.*)$/);
            if (m) {
                out.authProfiles.push({
                    index: Number(m[1]),
                    active: m[2] === "*",
                    kind: m[3],
                    name: m[4],
                    user: m[5],
                    detail: m[6].trim(),
                });
            }
        }
    } catch (err) {
        out.authRaw = (err.stdout || err.stderr || err.message || "pac auth list failed").trim();
    }

    try {
        const { stdout } = await execFileAsync("pac", ["env", "list"], { cwd: workspaceRoot, timeout: 25_000, maxBuffer: 256 * 1024 });
        out.envsRaw = stdout.trim();
        const lines = stdout.split(/\r?\n/);
        for (const line of lines) {
            if (!/https:\/\/[^\s]+dynamics\.com/i.test(line)) continue;
            const active = line.trim().startsWith("*");
            const urlMatch = line.match(/(https:\/\/[^\s]+dynamics\.com\/?)/i);
            const guidMatch = line.match(/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})/i);
            const namePart = line.replace(/^\s*\*?\s*/, "").split(/\s{2,}/)[0] || "";
            out.environments.push({
                active,
                displayName: namePart.trim(),
                environmentId: guidMatch ? guidMatch[1] : "",
                url: urlMatch ? urlMatch[1] : "",
            });
        }
    } catch (err) {
        out.envsRaw = (err.stdout || err.stderr || err.message || "pac env list failed").trim();
    }
    return out;
}

/* =========================================================================
 * 2. Power Platform Explorer (Visual Studio parity): Live Dataverse Inventory
 *    Solutions, Plug-in Assemblies, Plug-in Packages, Plug-in Steps,
 *    Custom APIs, Web Resources, Cloud Flows, Enabled F&O Virtual Entities
 * ========================================================================= */
export async function getLivePowerPlatformExplorer(workspaceRoot) {
    const dvUrl = await loadDataverseUrl(workspaceRoot);
    if (!dvUrl) {
        return { ok: false, error: "DATAVERSE_URL is not configured in .env.local." };
    }
    let token;
    try {
        token = await getDataverseToken(dvUrl);
    } catch (err) {
        return { ok: false, error: err?.message || String(err) };
    }

    const safeQuery = async (rel, formatted = false) => {
        try {
            const j = await dvGet(dvUrl, token, rel, formatted);
            return { ok: true, items: Array.isArray(j.value) ? j.value : [] };
        } catch (err) {
            return { ok: false, items: [], error: err?.message || String(err) };
        }
    };

    const [solutions, assemblies, packages, steps, customApis, webResources, cloudFlows, virtualEntities] = await Promise.all([
        safeQuery("solutions?$filter=isvisible eq true&$select=uniquename,friendlyname,version,ismanaged&$orderby=ismanaged asc,friendlyname asc&$top=40"),
        safeQuery("pluginassemblies?$filter=ishidden/Value eq false&$select=name,version,isolationmode,sourcetype&$orderby=name asc&$top=40", true),
        safeQuery("pluginpackages?$select=name,version,statecode&$orderby=name asc&$top=30", true),
        safeQuery("sdkmessageprocessingsteps?$filter=ishidden/Value eq false&$select=name,stage,mode,rank,statecode,filteringattributes&$orderby=name asc&$top=45", true),
        safeQuery("customapis?$select=uniquename,displayname,bindingtype,isfunction,isprivate&$orderby=uniquename asc&$top=40", true),
        safeQuery("webresourceset?$filter=ishidden/Value eq false and ismanaged eq false&$select=name,displayname,webresourcetype&$orderby=name asc&$top=40", true),
        safeQuery("workflows?$filter=category eq 5&$select=name,statecode,modifiedon&$orderby=modifiedon desc&$top=35", true),
        safeQuery("mserp_financeandoperationsentities?$filter=mserp_hasbeengenerated eq true&$select=mserp_physicalname,mserp_hasbeengenerated,mserp_changetrackingenabled&$orderby=mserp_physicalname asc&$top=50"),
    ]);

    return {
        ok: true,
        connected: true,
        solutions: solutions.items.map((s) => ({
            uniqueName: s.uniquename,
            friendlyName: s.friendlyname,
            version: s.version,
            managed: Boolean(s.ismanaged),
        })),
        pluginAssemblies: assemblies.items.map((a) => ({
            name: a.name,
            version: a.version,
            isolationMode: a["isolationmode@OData.Community.Display.V1.FormattedValue"] || String(a.isolationmode ?? ""),
            sourceType: a["sourcetype@OData.Community.Display.V1.FormattedValue"] || String(a.sourcetype ?? ""),
        })),
        pluginPackages: packages.items.map((p) => ({
            name: p.name,
            version: p.version,
            state: p["statecode@OData.Community.Display.V1.FormattedValue"] || String(p.statecode ?? ""),
        })),
        pluginSteps: steps.items.map((st) => ({
            name: st.name,
            stage: st["stage@OData.Community.Display.V1.FormattedValue"] || String(st.stage ?? ""),
            mode: st["mode@OData.Community.Display.V1.FormattedValue"] || String(st.mode ?? ""),
            rank: st.rank,
            state: st["statecode@OData.Community.Display.V1.FormattedValue"] || String(st.statecode ?? ""),
            filteringAttributes: st.filteringattributes || "",
        })),
        customApis: customApis.items.map((c) => ({
            uniqueName: c.uniquename,
            displayName: c.displayname,
            bindingType: c["bindingtype@OData.Community.Display.V1.FormattedValue"] || String(c.bindingtype ?? ""),
            kind: c.isfunction ? "Function" : "Action",
            isPrivate: Boolean(c.isprivate),
        })),
        webResources: webResources.items.map((w) => ({
            name: w.name,
            displayName: w.displayname || w.name,
            type: w["webresourcetype@OData.Community.Display.V1.FormattedValue"] || String(w.webresourcetype ?? ""),
        })),
        cloudFlows: cloudFlows.items.map((f) => ({
            name: f.name,
            state: f["statecode@OData.Community.Display.V1.FormattedValue"] || String(f.statecode ?? ""),
            modifiedOn: f.modifiedon || "",
        })),
        virtualEntities: virtualEntities.items.map((v) => ({
            physicalName: v.mserp_physicalname,
            logicalName: `mserp_${String(v.mserp_physicalname || "").toLowerCase()}`,
            changeTracking: Boolean(v.mserp_changetrackingenabled),
        })),
    };
}

/* =========================================================================
 * 3. Live Dataverse FetchXML Runner (FetchXML Studio / Builder parity)
 * ========================================================================= */
export async function executeFetchXml(workspaceRoot, { entitySet, fetchXml }) {
    const dvUrl = await loadDataverseUrl(workspaceRoot);
    if (!dvUrl) return { ok: false, error: "DATAVERSE_URL is not configured in .env.local." };

    const xml = String(fetchXml || "").trim();
    if (!xml || !/<fetch\b/i.test(xml)) {
        return { ok: false, error: "Provide a valid <fetch>...</fetch> XML query." };
    }

    let setName = String(entitySet || "").trim();
    if (!setName) {
        const m = xml.match(/<entity\s+name=["']([A-Za-z0-9_]+)["']/i);
        if (!m) return { ok: false, error: "Could not infer entity set from <entity name='...'>; supply entitySet." };
        const logical = m[1].toLowerCase();
        setName = logical.endsWith("y") ? `${logical.slice(0, -1)}ies` : `${logical}s`;
    }
    if (!/^[A-Za-z0-9_]+$/.test(setName)) {
        return { ok: false, error: "Invalid Dataverse entity set name." };
    }

    try {
        const token = await getDataverseToken(dvUrl);
        const rel = `${setName}?fetchXml=${encodeURIComponent(xml)}`;
        const json = await dvGet(dvUrl, token, rel, true);
        const rawRows = Array.isArray(json.value) ? json.value : [];
        const rows = rawRows.map((r) => {
            const clean = {};
            for (const [k, v] of Object.entries(r)) {
                if (k.startsWith("@odata") || k.includes("@OData.Community") || k.includes("@Microsoft.Dynamics")) continue;
                const fmt = r[`${k}@OData.Community.Display.V1.FormattedValue`];
                clean[k] = fmt !== undefined ? fmt : v;
            }
            return clean;
        });
        const columns = rows.length ? Object.keys(rows[0]).slice(0, 14) : [];
        return { ok: true, entitySet: setName, count: rows.length, columns, rows };
    } catch (err) {
        return { ok: false, error: err?.message || String(err) };
    }
}

/* =========================================================================
 * 4. Human-Confirmed Power Platform Solution ALM (pac solution parity)
 *    Strictly Human-UI-Only — never exposed as an unattended agent action!
 * ========================================================================= */
export async function runHumanPowerPlatformOp(workspaceRoot, { operation, solutionName = "MyFactoryCore", confirm = false }) {
    if (confirm !== true) {
        return { ok: false, error: "Explicit human confirmation is required for Power Platform ALM operations." };
    }
    const cleanSol = String(solutionName || "MyFactoryCore").trim();
    if (!/^[A-Za-z0-9_]+$/.test(cleanSol)) {
        return { ok: false, error: "Invalid solution name." };
    }
    const envVars = await loadWorkspaceEnv(workspaceRoot);
    const dvUrl = await loadDataverseUrl(workspaceRoot);
    const childEnv = { ...process.env, ...envVars, ...(dvUrl ? { DATAVERSE_URL: dvUrl } : {}) };
    const t0 = Date.now();

    try {
        if (operation === "export_unpack") {
            const tmpZip = path.join(os.tmpdir(), `${cleanSol}_studio_export_${Date.now()}.zip`);
            const srcDir = path.join(workspaceRoot, "src", "power-platform", "solutions", cleanSol, "src");
            try {
                const exp = await execFileAsync(
                    "pac",
                    ["solution", "export", "--name", cleanSol, "--path", tmpZip, "--managed", "false", "--overwrite"],
                    { cwd: workspaceRoot, env: childEnv, timeout: 180_000, maxBuffer: 1024 * 1024 }
                );
                const unp = await execFileAsync(
                    "pac",
                    ["solution", "unpack", "--zipfile", tmpZip, "--folder", srcDir, "--packagetype", "Unmanaged", "--clobber"],
                    { cwd: workspaceRoot, env: childEnv, timeout: 120_000, maxBuffer: 1024 * 1024 }
                );
                return {
                    ok: true,
                    operation,
                    durationMs: Date.now() - t0,
                    output: [exp.stdout, unp.stdout].filter(Boolean).join("\n").trim().slice(-12000),
                };
            } finally {
                await rm(tmpZip, { force: true }).catch(() => {});
            }
        }

        const scriptPath = path.join(workspaceRoot, "scripts", "Invoke-PowerPlatformValidateDeploy.ps1");
        const args = ["-NoProfile", "-File", scriptPath, "-SolutionName", cleanSol];
        if (operation === "deploy") args.push("-Deploy");
        else if (operation === "solution_checker") args.push("-RunSolutionChecker");
        else if (operation !== "validate_pack") return { ok: false, error: `Unsupported operation "${operation}".` };

        const { stdout, stderr } = await execFileAsync("pwsh", args, {
            cwd: workspaceRoot,
            env: childEnv,
            timeout: 240_000,
            maxBuffer: 1024 * 1024,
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
            error: err?.message || "Power Platform operation failed.",
            output: [err.stdout, err.stderr, err.message].filter(Boolean).join("\n").trim().slice(-12000),
        };
    }
}
