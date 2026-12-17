// Extension: dynamics-ude-studio
// Standalone Dynamics 365 F&O X++ and Microsoft Power Platform Same-UDE Studio canvas for the Agents window.

import { existsSync, watch as fsWatch } from "node:fs";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { CanvasError, createCanvas, joinSession } from "@microsoft/copilot-sdk/extension";

const EXT_DIR = path.dirname(fileURLToPath(import.meta.url));
const CLIENT_JS_PATH = path.join(EXT_DIR, "client.js");
const PP_CLIENT_JS_PATH = path.join(EXT_DIR, "pp-client.js");
import manifest from "./extension.json" with { type: "json" };
import { XppDebuggerManager } from "./debugger.mjs";
import {
    clearDoctorCache,
    getCommitDetail,
    getGitGraph,
    getGitHubOverview,
    getWorkflowCockpit,
    parseXppDiagnostics,
    runDevDoctor,
    runDoctorQuickFix,
    scaffoldFromReference,
} from "./dx-flow.mjs";
import {
    clearFeaturesCaches,
    createExtensionScaffold,
    findReferences,
    queryLiveUdeData,
    runHumanUdeOperation,
    saveCustomClassMethod,
    saveLabelEntry,
} from "./features.mjs";
import {
    assertEnvironmentWritable,
    listAvailableEnvironments,
    listReferenceElements,
    listReferenceModels,
    loadReferenceElementDetail,
    queryReferenceMetadata,
    resolveActiveEnvironment,
    runValidationSuite,
    scanCustomAot,
    scanPowerPlatformSolutions,
    searchReferenceFiles,
    switchActiveEnvironment,
} from "./metadata.mjs";
import {
    clearPowerPlatformCaches,
    executeFetchXml,
    getLivePowerPlatformExplorer,
    getPacAuthAndEnvironments,
    runHumanPowerPlatformOp,
} from "./powerplatform.mjs";
import {
    checkPrincipalAccess,
    clearPpToolsCaches,
    executeDataverseRequest,
    executeSqlQuery,
    generateDataverseCode,
    getCloudFlowRuns,
    getSolutionFlowsCatalog,
    getDataverseTableMetadata,
    getEnvVarsAndConnections,
    getPluginTraceLogs,
    getSecurityRoleMatrix,
    getSolutionLayers,
    inspectRibbonAndWebResources,
    listDataverseTables,
    publishWebResource,
    removeActiveSolutionLayer,
    scanDataverseTranslations,
    scanProCodeArtifacts,
    transpileSqlToFetchXml,
    updateEnvVarValue,
} from "./pp-tools.mjs";
import {
    clearPpPlatformExtCaches,
    exportSeedData,
    getCodeAppsAndPages,
    getConnectorsAndAiPrompts,
    getCopilotAgentComponents,
    getCopilotStudioAgents,
    getGovernanceAndPipelines,
    listSeedDataFiles,
    runPacCopilotOp,
    upsertSeedData,
} from "./pp-platform-ext.mjs";
import {
    clearFnoSkillsCaches,
    extractAiDescriptionProviders,
    getLiveBusinessSkillsCatalog,
    lintBusinessSkill,
    saveBusinessSkill,
    scaffoldAiDescriptionProvider,
} from "./fno-skills.mjs";
import { loadWorkspaceState, saveWorkspaceState } from "./storage.mjs";
import { renderStudioHtml } from "./ui.mjs";

const instances = new Map();

async function loadVsCodeHost() {
    let mod;
    try {
        mod = await import("@vscode/agent-host");
    } catch (error) {
        if (error?.code === "ERR_MODULE_NOT_FOUND" || error?.code === "MODULE_NOT_FOUND") {
            return undefined;
        }
        return undefined;
    }
    try {
        return mod.getHost();
    } catch {
        return undefined;
    }
}

async function probeVsCodeCapabilities() {
    const host = await loadVsCodeHost();
    if (!host) {
        return { host: undefined, canOpen: false, canOpenDesigner: false, canOpenFormDesigner: false, xppCommands: [] };
    }
    try {
        const cmds = await host.commands.list();
        const list = Array.isArray(cmds) ? cmds : [];
        const xppCommands = list.filter((c) => typeof c === "string" && c.startsWith("xpp."));
        return {
            host,
            canOpen: list.includes("vscode.open"),
            canOpenDesigner: list.includes("xpp.openDesigner"),
            canOpenFormDesigner: list.includes("xpp.openFormDesigner"),
            xppCommands,
        };
    } catch {
        return { host: undefined, canOpen: false, canOpenDesigner: false, canOpenFormDesigner: false, xppCommands: [] };
    }
}

function readJsonBody(req) {
    return new Promise((resolve, reject) => {
        let raw = "";
        req.on("data", (chunk) => {
            raw += chunk;
            if (raw.length > 256 * 1024) {
                reject(new Error("Request body too large"));
                req.destroy();
            }
        });
        req.on("end", () => {
            try {
                resolve(raw ? JSON.parse(raw) : {});
            } catch (err) {
                reject(err);
            }
        });
        req.on("error", reject);
    });
}

function sendJson(res, status, data) {
    res.writeHead(status, { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" });
    res.end(JSON.stringify(data));
}

async function enforceWritableEnvironment(res, workspaceRoot) {
    const check = await assertEnvironmentWritable(workspaceRoot);
    if (!check.allowed) {
        sendJson(res, 403, {
            ok: false,
            error: `Read-Only Safety Lock: ${check.reason}. Writes and deployments are blocked.`,
            protectionReason: check.reason,
        });
        return false;
    }
    return true;
}

function broadcastUpdate(entry) {
    for (const client of entry.sseClients) {
        try {
            client.write("event: update\ndata: {}\n\n");
        } catch {
            entry.sseClients.delete(client);
        }
    }
}

async function createInstanceServer(instanceId, workspaceRoot, session, logFn) {
    const state = await loadWorkspaceState(workspaceRoot);
    const caps = await probeVsCodeCapabilities();

    const entry = {
        instanceId,
        workspaceRoot,
        session,
        state,
        refResult: null,
        refSearchResults: null,
        findRefsResult: null,
        fetchXmlResult: null,
        snapshotCache: null,
        vscodeHost: caps.host,
        vscodeCanOpen: caps.canOpen,
        vscodeCaps: {
            canOpen: caps.canOpen,
            canOpenDesigner: caps.canOpenDesigner,
            canOpenFormDesigner: caps.canOpenFormDesigner,
            xppCommandCount: caps.xppCommands.length,
        },
        sseClients: new Set(),
        watchers: [],
        watchTimer: null,
        sessionUnsub: null,
        debugger: null,
        server: null,
        url: "",
    };
    entry.debugger = new XppDebuggerManager(workspaceRoot, () => broadcastUpdate(entry));

    // Watch custom X++ metadata & unpacked Power Platform solutions for live Chat -> Canvas refresh
    const scheduleRefresh = (changedRelPath = "") => {
        entry.snapshotCache = null;
        if (entry.watchTimer) clearTimeout(entry.watchTimer);
        entry.watchTimer = setTimeout(async () => {
            try {
                if (entry.state.autoFollowChat !== false && changedRelPath) {
                    const norm = String(changedRelPath).replace(/\\/g, "/");
                    const m = norm.match(/([^/]+)\/(Ax[A-Za-z0-9]+)\/([^/]+)\.xml$/i);
                    if (m) {
                        const candidateId = `${m[1]}/${m[2]}/${m[3]}`;
                        if (entry.state.selectedElementId !== candidateId) {
                            entry.state = await saveWorkspaceState(entry.workspaceRoot, {
                                ...entry.state,
                                tab: "aot",
                                selectedElementId: candidateId,
                                activeRefElement: null,
                                selectedNodeKey: "root",
                            });
                        }
                    } else if (/src\/power-platform\/solutions\//i.test(norm)) {
                        // Keep current tab or refresh Power Platform snapshot automatically
                    }
                }
            } catch {
                // ignore auto-follow errors
            }
            broadcastUpdate(entry);
        }, 320);
    };

    const watchDirs = [
        path.join(workspaceRoot, "src", "xpp", "Metadata"),
        path.join(workspaceRoot, "src", "power-platform", "solutions"),
    ];
    for (const dir of watchDirs) {
        if (!existsSync(dir)) continue;
        try {
            const w = fsWatch(dir, { recursive: true }, (_ev, filename) => {
                if (!filename) return;
                const fn = String(filename);
                if (/\.(xml|txt)$/i.test(fn) && !/\\(bin|XppMetadata)\\/i.test(fn) && !fn.includes(".tmp-")) {
                    scheduleRefresh(path.join(dir, fn));
                }
            });
            w.on("error", () => {});
            entry.watchers.push(w);
        } catch {
            // Recursive fs.watch may not be available on every OS; graceful fallback
        }
    }

    // Subscribe to live Copilot session events so chat tool calls on X++ files auto-sync the panel
    if (session && typeof session.on === "function") {
        try {
            entry.sessionUnsub = session.on((event) => {
                if (entry.state.autoFollowChat === false) return;
                const evType = event?.type || "";
                if (evType === "tool.execution_complete") {
                    const d = event?.data || {};
                    const toolName = String(d.toolName || d.name || "");
                    if (["edit", "create", "apply_patch"].includes(toolName)) {
                        scheduleRefresh("");
                    }
                }
            });
        } catch {
            // ignore if session.on unavailable
        }
    }

    const server = createServer(async (req, res) => {
        const u = new URL(req.url || "/", "http://127.0.0.1");
        try {
            if (req.method === "GET" && u.pathname === "/") {
                res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
                res.end(renderStudioHtml());
                return;
            }

            if (req.method === "GET" && u.pathname === "/client.js") {
                const js = await readFile(CLIENT_JS_PATH, "utf8");
                res.writeHead(200, { "Content-Type": "application/javascript; charset=utf-8", "Cache-Control": "no-store" });
                res.end(js);
                return;
            }

            if (req.method === "GET" && u.pathname === "/pp-client.js") {
                const js = await readFile(PP_CLIENT_JS_PATH, "utf8");
                res.writeHead(200, { "Content-Type": "application/javascript; charset=utf-8", "Cache-Control": "no-store" });
                res.end(js);
                return;
            }

            if (req.method === "GET" && u.pathname === "/events") {
                res.writeHead(200, {
                    "Content-Type": "text/event-stream",
                    "Cache-Control": "no-cache",
                    Connection: "keep-alive",
                });
                res.write(": connected\n\n");
                entry.sseClients.add(res);
                req.on("close", () => entry.sseClients.delete(res));
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/snapshot") {
                const force = u.searchParams.get("force") === "1";
                if (force || !entry.snapshotCache || Date.now() - entry.snapshotCache.at > 15_000) {
                    const [aot, powerPlatform, debugPrereqs] = await Promise.all([
                        scanCustomAot(entry.workspaceRoot),
                        scanPowerPlatformSolutions(entry.workspaceRoot),
                        entry.debugger.checkPrerequisites(),
                    ]);
                    aot.aiProviders = extractAiDescriptionProviders(aot.elements);
                    for (const el of aot.elements) {
                        if (el.axType === "AxSkills" && el.parsed) {
                            el.parsed.lint = lintBusinessSkill({
                                skillName: el.parsed.skillName,
                                description: el.parsed.description,
                                markdown: el.parsed.markdown,
                            });
                        }
                    }
                    entry.snapshotCache = { at: Date.now(), aot, powerPlatform, debugPrereqs };
                }
                const activeEnv = await resolveActiveEnvironment(entry.workspaceRoot);
                sendJson(res, 200, {
                    state: entry.state,
                    activeEnv,
                    aot: entry.snapshotCache.aot,
                    powerPlatform: entry.snapshotCache.powerPlatform,
                    refResult: entry.refResult,
                    refSearchResults: entry.refSearchResults,
                    findRefsResult: entry.findRefsResult,
                    fetchXmlResult: entry.fetchXmlResult,
                    debug: entry.debugger.getSnapshot(),
                    debugPrereqs: entry.snapshotCache.debugPrereqs,
                    vscodeCanOpen: entry.vscodeCanOpen,
                    vscodeCaps: entry.vscodeCaps,
                });
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/environments") {
                try {
                    const environments = await listAvailableEnvironments(entry.workspaceRoot);
                    const active = await resolveActiveEnvironment(entry.workspaceRoot);
                    sendJson(res, 200, { ok: true, active, environments });
                } catch (err) {
                    const active = await resolveActiveEnvironment(entry.workspaceRoot);
                    sendJson(res, 200, {
                        ok: false,
                        active,
                        environments: [],
                        error: err?.message || "Failed to list available environments.",
                    });
                }
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/environments/switch") {
                const body = await readJsonBody(req);
                const result = await switchActiveEnvironment(entry.workspaceRoot, body);
                if (result.ok) {
                    entry.snapshotCache = null;
                    entry.fetchXmlResult = null;
                    clearDoctorCache(entry.workspaceRoot);
                    clearPowerPlatformCaches();
                    clearPpToolsCaches();
                    clearPpPlatformExtCaches();
                    clearFnoSkillsCaches();
                    clearFeaturesCaches();
                    broadcastUpdate(entry);
                }
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/state") {
                const patch = await readJsonBody(req);
                const validTabs = new Set(["cockpit", "aot", "ref", "skills", "labels", "data", "debug", "power_platform", "build"]);
                const next = { ...entry.state };
                if (patch.tab && validTabs.has(patch.tab)) next.tab = patch.tab;
                if (patch.viewMode === "model" || patch.viewMode === "classic" || patch.viewMode === "project") next.viewMode = patch.viewMode;
                if (typeof patch.aotFilter === "string") next.aotFilter = patch.aotFilter.slice(0, 120);
                if (typeof patch.labelFilter === "string") next.labelFilter = patch.labelFilter.slice(0, 120);
                if (patch.selectedElementId === null || typeof patch.selectedElementId === "string") {
                    next.selectedElementId = patch.selectedElementId;
                }
                if (typeof patch.selectedNodeKey === "string") {
                    next.selectedNodeKey = patch.selectedNodeKey.slice(0, 120);
                }
                if (patch.activeRefElement === null || (patch.activeRefElement && typeof patch.activeRefElement === "object")) {
                    next.activeRefElement = patch.activeRefElement
                        ? {
                              id: String(patch.activeRefElement.id || ""),
                              packageName: String(patch.activeRefElement.packageName || ""),
                              modelName: String(patch.activeRefElement.modelName || ""),
                              axType: String(patch.activeRefElement.axType || ""),
                              name: String(patch.activeRefElement.name || ""),
                          }
                        : null;
                }
                if (typeof patch.autoFollowChat === "boolean") {
                    next.autoFollowChat = patch.autoFollowChat;
                }
                entry.state = await saveWorkspaceState(entry.workspaceRoot, next);
                sendJson(res, 200, entry.state);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/ask-chat") {
                const body = await readJsonBody(req);
                const prompt = String(body.prompt || "").trim();
                if (!prompt) {
                    sendJson(res, 400, { error: "Prompt is required." });
                    return;
                }
                if (!entry.session || typeof entry.session.send !== "function") {
                    sendJson(res, 400, { error: "Live Copilot chat session bridge is not available in this host." });
                    return;
                }
                const messageId = await entry.session.send({ prompt: prompt.slice(0, 2000) });
                sendJson(res, 200, { ok: true, messageId });
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/ref-view") {
                const body = await readJsonBody(req);
                const result = await queryReferenceMetadata(entry.workspaceRoot, body);
                entry.refResult = result;
                entry.state = await saveWorkspaceState(entry.workspaceRoot, {
                    ...entry.state,
                    tab: "ref",
                    refQuery: {
                        element: String(body.element || ""),
                        type: String(body.type || ""),
                        mode: String(body.mode || "Outline"),
                        methodName: String(body.methodName || ""),
                        filter: String(body.filter || ""),
                    },
                });
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/ref-search") {
                const q = u.searchParams.get("q") || "";
                const result = await searchReferenceFiles(entry.workspaceRoot, q);
                entry.refSearchResults = result;
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/ref-aot/models") {
                const result = await listReferenceModels(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/ref-aot/elements") {
                const result = await listReferenceElements(entry.workspaceRoot, {
                    packageName: u.searchParams.get("package") || "",
                    modelName: u.searchParams.get("model") || "",
                    axType: u.searchParams.get("type") || "",
                    query: u.searchParams.get("q") || "",
                    offset: Number(u.searchParams.get("offset") || 0),
                    limit: Number(u.searchParams.get("limit") || 120),
                });
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/ref-element") {
                const result = await loadReferenceElementDetail(entry.workspaceRoot, {
                    packageName: u.searchParams.get("package") || "",
                    modelName: u.searchParams.get("model") || "",
                    axType: u.searchParams.get("type") || "",
                    name: u.searchParams.get("name") || "",
                });
                sendJson(res, result.ok ? 200 : 404, result);
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/find-refs") {
                const symbol = u.searchParams.get("symbol") || "";
                const scope = u.searchParams.get("scope") || "both";
                const result = await findReferences(entry.workspaceRoot, { symbol, scope });
                entry.findRefsResult = result;
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/labels/save") {
                const body = await readJsonBody(req);
                const result = await saveLabelEntry(entry.workspaceRoot, body);
                if (result.ok) broadcastUpdate(entry);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/create-extension") {
                const body = await readJsonBody(req);
                const result = await createExtensionScaffold(entry.workspaceRoot, body);
                if (result.ok) {
                    entry.state = await saveWorkspaceState(entry.workspaceRoot, {
                        ...entry.state,
                        tab: "aot",
                        selectedElementId: result.id,
                    });
                    broadcastUpdate(entry);
                }
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/class/save-method") {
                const body = await readJsonBody(req);
                const result = await saveCustomClassMethod(entry.workspaceRoot, body);
                if (result.ok) broadcastUpdate(entry);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/data-query") {
                const body = await readJsonBody(req);
                const result = await queryLiveUdeData(entry.workspaceRoot, body);
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/debug/verify") {
                const body = await readJsonBody(req);
                const snap = await entry.debugger.verifyUdeTunnel(body);
                sendJson(res, 200, { ok: true, debug: snap });
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/debug/attach") {
                const body = await readJsonBody(req);
                const snap = await entry.debugger.attach(body);
                sendJson(res, 200, { ok: true, debug: snap });
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/debug/disconnect") {
                const snap = await entry.debugger.disconnect();
                sendJson(res, 200, { ok: true, debug: snap });
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/debug/breakpoint") {
                const body = await readJsonBody(req);
                const snap = await entry.debugger.toggleBreakpoint(body);
                sendJson(res, 200, { ok: true, debug: snap });
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/debug/control") {
                const body = await readJsonBody(req);
                const snap = await entry.debugger.control(body.action, body);
                sendJson(res, 200, { ok: true, debug: snap });
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/pp/auth-envs") {
                const result = await getPacAuthAndEnvironments(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "GET" && u.pathname === "/api/pp/explorer") {
                const result = await getLivePowerPlatformExplorer(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/pp/fetchxml") {
                const body = await readJsonBody(req);
                const result = await executeFetchXml(entry.workspaceRoot, body);
                entry.fetchXmlResult = result;
                sendJson(res, 200, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/pp/alm") {
                const body = await readJsonBody(req);
                if (body.operation === "deploy") {
                    if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                }
                const result = await runHumanPowerPlatformOp(entry.workspaceRoot, body);
                if (result.ok) broadcastUpdate(entry);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            // === Standalone Power Platform Visual Studio Tools (12 tools) ===
            if (req.method === "GET" && u.pathname === "/api/pp/metadata/tables") {
                const result = await listDataverseTables(entry.workspaceRoot, u.searchParams.get("q") || "");
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/metadata/table") {
                const result = await getDataverseTableMetadata(entry.workspaceRoot, u.searchParams.get("name") || "");
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/plugin-traces") {
                const result = await getPluginTraceLogs(entry.workspaceRoot, {
                    top: Number(u.searchParams.get("top") || 40),
                    filter: u.searchParams.get("q") || "",
                    errorsOnly: u.searchParams.get("errorsOnly") === "1",
                });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/layers") {
                const result = await getSolutionLayers(entry.workspaceRoot, {
                    solutionName: u.searchParams.get("solution") || "",
                });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/layers/remove-active") {
                if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                const body = await readJsonBody(req);
                const result = await removeActiveSolutionLayer(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/envvars-conns") {
                const result = await getEnvVarsAndConnections(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/envvars/update") {
                if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                const body = await readJsonBody(req);
                const result = await updateEnvVarValue(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/request") {
                const body = await readJsonBody(req);
                if (String(body.method || "GET").trim().toUpperCase() !== "GET") {
                    if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                }
                const result = await executeDataverseRequest(entry.workspaceRoot, body);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/sql") {
                const body = await readJsonBody(req);
                if (body.transpileOnly) {
                    try {
                        sendJson(res, 200, { ok: true, ...transpileSqlToFetchXml(body.sql) });
                    } catch (err) {
                        sendJson(res, 200, { ok: false, error: err.message });
                    }
                    return;
                }
                const result = await executeSqlQuery(entry.workspaceRoot, body);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/security/roles") {
                const result = await getSecurityRoleMatrix(entry.workspaceRoot, {
                    roleId: u.searchParams.get("roleId") || "",
                });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/security/access") {
                const body = await readJsonBody(req);
                const result = await checkPrincipalAccess(entry.workspaceRoot, body);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/flows-catalog") {
                const result = await getSolutionFlowsCatalog(entry.workspaceRoot, {
                    solutionUniqueName: u.searchParams.get("solution") || "",
                    workflowId: u.searchParams.get("workflowId") || "",
                    includeSecondary: u.searchParams.get("includeSecondary") === "1",
                });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/flow-runs") {
                const result = await getCloudFlowRuns(entry.workspaceRoot, {
                    workflowId: u.searchParams.get("workflowId") || "",
                    solutionUniqueName: u.searchParams.get("solution") || "",
                });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/ribbon-webres") {
                const result = await inspectRibbonAndWebResources(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/webres/publish") {
                if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                const body = await readJsonBody(req);
                const result = await publishWebResource(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/codegen") {
                const body = await readJsonBody(req);
                const result = await generateDataverseCode(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/translations") {
                const result = await scanDataverseTranslations(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/procode") {
                const result = await scanProCodeArtifacts(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/copilot-agents") {
                const result = await getCopilotStudioAgents(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/copilot-agents/components") {
                const result = await getCopilotAgentComponents(entry.workspaceRoot, u.searchParams.get("botId") || "");
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/copilot-agents/pac") {
                const body = await readJsonBody(req);
                if (body.operation === "push") {
                    if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                }
                const result = await runPacCopilotOp(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/pages-codeapps") {
                const result = await getCodeAppsAndPages(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/connectors-ai") {
                const result = await getConnectorsAndAiPrompts(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/pp/governance") {
                const [gov, seeds] = await Promise.all([
                    getGovernanceAndPipelines(entry.workspaceRoot),
                    listSeedDataFiles(entry.workspaceRoot),
                ]);
                sendJson(res, 200, { ...gov, seedFiles: seeds.files });
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/seed-data/export") {
                const body = await readJsonBody(req);
                const result = await exportSeedData(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/pp/seed-data/upsert") {
                if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                const body = await readJsonBody(req);
                const result = await upsertSeedData(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            // === F&O Business Skills (AxSkills) & AI Descriptions Endpoints ===
            if (req.method === "GET" && u.pathname === "/api/fno/business-skills") {
                const result = await getLiveBusinessSkillsCatalog(entry.workspaceRoot);
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/fno/business-skills/save") {
                const body = await readJsonBody(req);
                const result = await saveBusinessSkill(entry.workspaceRoot, body);
                if (result.ok) {
                    entry.snapshotCache = null;
                    broadcastUpdate(entry);
                }
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/fno/ai-description/scaffold") {
                const body = await readJsonBody(req);
                const result = await scaffoldAiDescriptionProvider(entry.workspaceRoot, body);
                if (result.ok) {
                    entry.snapshotCache = null;
                    broadcastUpdate(entry);
                }
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            // === Dev-Flow DX Smoothness Endpoints ===
            if (req.method === "GET" && u.pathname === "/api/dx/doctor") {
                const result = await runDevDoctor(entry.workspaceRoot, { force: u.searchParams.get("force") === "1" });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/dx/git-graph") {
                const result = await getGitGraph(entry.workspaceRoot, {
                    limit: Number(u.searchParams.get("limit") || 35),
                    skip: Number(u.searchParams.get("skip") || 0),
                    scope: u.searchParams.get("scope") === "all" ? "all" : "active",
                });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/dx/github") {
                const result = await getGitHubOverview(entry.workspaceRoot, { force: u.searchParams.get("force") === "1" });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/dx/cockpit") {
                const result = await getWorkflowCockpit(entry.workspaceRoot, { force: u.searchParams.get("force") === "1" });
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "GET" && u.pathname === "/api/dx/commit") {
                const result = await getCommitDetail(entry.workspaceRoot, u.searchParams.get("sha") || "");
                sendJson(res, 200, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/dx/doctor-fix") {
                const body = await readJsonBody(req);
                const result = await runDoctorQuickFix(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }
            if (req.method === "POST" && u.pathname === "/api/dx/extend-ref") {
                const body = await readJsonBody(req);
                const result = await scaffoldFromReference(entry.workspaceRoot, body);
                if (result.ok) broadcastUpdate(entry);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            if (req.method === "POST" && (u.pathname === "/api/ude-deploy" || u.pathname === "/api/ude-op")) {
                const body = await readJsonBody(req);
                if (body.operation !== "compile") {
                    if (!(await enforceWritableEnvironment(res, entry.workspaceRoot))) return;
                }
                const result = await runHumanUdeOperation(entry.workspaceRoot, body);
                sendJson(res, result.ok ? 200 : 400, result);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/validate") {
                const body = await readJsonBody(req);
                const target = body.target === "power_platform" ? "power_platform" : "xpp";
                const run = await runValidationSuite(entry.workspaceRoot, target);
                if (target === "xpp") {
                    run.diagnostics = parseXppDiagnostics(run.output);
                }
                const lastValidation = { ...(entry.state.lastValidation || {}) };
                if (target === "xpp") lastValidation.xpp = run;
                else lastValidation.powerPlatform = run;
                entry.state = await saveWorkspaceState(entry.workspaceRoot, {
                    ...entry.state,
                    tab: "build",
                    lastValidation,
                });
                broadcastUpdate(entry);
                sendJson(res, 200, run);
                return;
            }

            if (req.method === "POST" && u.pathname === "/api/open-vscode") {
                const body = await readJsonBody(req);
                const requested = path.resolve(String(body.filePath || ""));
                const wsNorm = path.resolve(entry.workspaceRoot).toLowerCase();
                const envVars = await (await import("./metadata.mjs")).loadWorkspaceEnv(entry.workspaceRoot);
                const refNorm = envVars.D365_REF_METADATA ? path.resolve(envVars.D365_REF_METADATA).toLowerCase() : "";
                const inWs = requested.toLowerCase().startsWith(wsNorm);
                const inRef = Boolean(refNorm) && requested.toLowerCase().startsWith(refNorm);
                if (!inWs && !inRef) {
                    sendJson(res, 403, { error: "File must reside inside workspace or configured D365_REF_METADATA." });
                    return;
                }
                const mode = String(body.mode || "file");
                const fileUri = pathToFileURL(requested).toString();
                if (entry.vscodeHost && mode === "formDesigner" && entry.vscodeCaps?.canOpenFormDesigner) {
                    await entry.vscodeHost.commands.execute("xpp.openFormDesigner", fileUri);
                    sendJson(res, 200, { ok: true, used: "xpp.openFormDesigner" });
                    return;
                }
                if (entry.vscodeHost && mode === "designer" && entry.vscodeCaps?.canOpenDesigner) {
                    await entry.vscodeHost.commands.execute("xpp.openDesigner", fileUri);
                    sendJson(res, 200, { ok: true, used: "xpp.openDesigner" });
                    return;
                }
                if (entry.vscodeHost && entry.vscodeCanOpen) {
                    await entry.vscodeHost.commands.execute("vscode.open", fileUri);
                    sendJson(res, 200, { ok: true, used: "vscode.open" });
                    return;
                }
                sendJson(res, 200, {
                    ok: false,
                    fallbackUrl: "vscode://file/" + requested.replace(/\\/g, "/"),
                    message: "Use vscode:// link to open in VS Code Editor window.",
                });
                return;
            }

            sendJson(res, 404, { error: "Not found" });
        } catch (err) {
            logFn?.(`F&O Studio HTTP error: ${err?.message || String(err)}`);
            sendJson(res, 500, { error: err?.message || "Internal server error" });
        }
    });

    await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
    const address = server.address();
    const port = typeof address === "object" && address ? address.port : 0;
    entry.server = server;
    entry.url = `http://127.0.0.1:${port}/`;
    return entry;
}

function requireEntry(instanceId) {
    const entry = instances.get(instanceId);
    if (!entry) {
        throw new CanvasError("INSTANCE_NOT_FOUND", `Canvas instance "${instanceId}" is not open.`);
    }
    return entry;
}

const actionHandlers = {
    inspect_element: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        const name = String(input.element || "").trim();
        if (!name) {
            throw new CanvasError("INVALID_INPUT", "element is required.");
        }
        const source = input.source || "auto";
        const aot = await scanCustomAot(entry.workspaceRoot);

        const matchCustom = aot.elements.find(
            (e) =>
                e.name.toLowerCase() === name.toLowerCase() &&
                (!input.type || e.axType.toLowerCase() === String(input.type).toLowerCase())
        );

        if (source === "custom" || (source === "auto" && matchCustom)) {
            if (!matchCustom) {
                throw new CanvasError("ELEMENT_NOT_FOUND", `Custom element "${name}" not found in workspace metadata.`);
            }
            entry.state = await saveWorkspaceState(entry.workspaceRoot, {
                ...entry.state,
                tab: "aot",
                selectedElementId: matchCustom.id,
            });
            broadcastUpdate(entry);
            return {
                source: "custom",
                id: matchCustom.id,
                name: matchCustom.name,
                axType: matchCustom.axType,
                model: matchCustom.modelName,
                relativePath: matchCustom.relativePath,
                summary: matchCustom.parsed?.kind,
            };
        }

        const refQuery = {
            element: name,
            type: input.type || "",
            mode: input.refMode || "Outline",
            methodName: input.methodName || "",
            filter: input.filter || "",
        };
        const res = await queryReferenceMetadata(entry.workspaceRoot, refQuery);
        entry.refResult = res;
        entry.state = await saveWorkspaceState(entry.workspaceRoot, {
            ...entry.state,
            tab: "ref",
            refQuery,
        });
        broadcastUpdate(entry);
        if (!res.ok) {
            throw new CanvasError("REF_LOOKUP_FAILED", res.error || "Reference metadata lookup failed.");
        }
        return {
            source: "reference",
            element: res.element,
            mode: res.mode,
            previewLines: res.output.split(/\r?\n/).slice(0, 12),
        };
    },

    switch_tab: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        const validTabs = new Set(["aot", "ref", "labels", "data", "debug", "power_platform", "build"]);
        if (!validTabs.has(input.tab)) {
            throw new CanvasError("INVALID_INPUT", `Unsupported tab "${String(input.tab)}".`);
        }
        const next = { ...entry.state, tab: input.tab };
        if (input.viewMode === "model" || input.viewMode === "classic") {
            next.viewMode = input.viewMode;
        }
        entry.state = await saveWorkspaceState(entry.workspaceRoot, next);
        broadcastUpdate(entry);
        return { tab: entry.state.tab, viewMode: entry.state.viewMode };
    },

    search_metadata: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        const query = String(input.query || "").trim();
        if (!query) {
            throw new CanvasError("INVALID_INPUT", "query is required.");
        }
        const scope = input.scope || "custom";

        if (scope === "reference") {
            const sr = await searchReferenceFiles(entry.workspaceRoot, query);
            entry.refSearchResults = sr;
            entry.state = await saveWorkspaceState(entry.workspaceRoot, { ...entry.state, tab: "ref" });
            broadcastUpdate(entry);
            return { scope, count: sr.results?.length || 0, results: (sr.results || []).slice(0, 15) };
        }

        const aot = await scanCustomAot(entry.workspaceRoot);
        const qLower = query.toLowerCase();
        if (scope === "labels") {
            const matches = aot.labels.filter(
                (l) => l.key.toLowerCase().includes(qLower) || l.text.toLowerCase().includes(qLower)
            );
            entry.state = await saveWorkspaceState(entry.workspaceRoot, {
                ...entry.state,
                tab: "labels",
                labelFilter: query,
            });
            broadcastUpdate(entry);
            return { scope, count: matches.length, labels: matches.slice(0, 20).map((l) => ({ token: l.token, text: l.text })) };
        }

        const matches = aot.elements.filter(
            (e) => e.name.toLowerCase().includes(qLower) || e.axType.toLowerCase().includes(qLower)
        );
        entry.state = await saveWorkspaceState(entry.workspaceRoot, {
            ...entry.state,
            tab: "aot",
            aotFilter: query,
            selectedElementId: matches[0]?.id || entry.state.selectedElementId,
        });
        broadcastUpdate(entry);
        return { scope, count: matches.length, elements: matches.map((m) => ({ id: m.id, axType: m.axType, model: m.modelName })) };
    },

    run_validation: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const target = ctx.input?.target || "both";
        const lastValidation = { ...(entry.state.lastValidation || {}) };
        const summary = {};

        if (target === "xpp" || target === "both") {
            const xppRun = await runValidationSuite(entry.workspaceRoot, "xpp");
            lastValidation.xpp = xppRun;
            summary.xpp = { ok: xppRun.ok, durationMs: xppRun.durationMs, rows: xppRun.rows };
        }
        if (target === "power_platform" || target === "both") {
            const ppRun = await runValidationSuite(entry.workspaceRoot, "power_platform");
            lastValidation.powerPlatform = ppRun;
            summary.powerPlatform = { ok: ppRun.ok, durationMs: ppRun.durationMs, rows: ppRun.rows };
        }

        entry.state = await saveWorkspaceState(entry.workspaceRoot, {
            ...entry.state,
            tab: "build",
            lastValidation,
        });
        broadcastUpdate(entry);
        return summary;
    },

    find_references: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        const result = await findReferences(entry.workspaceRoot, {
            symbol: input.symbol,
            scope: input.scope || "both",
        });
        entry.findRefsResult = result;
        entry.state = await saveWorkspaceState(entry.workspaceRoot, { ...entry.state, tab: "ref" });
        broadcastUpdate(entry);
        if (!result.ok) {
            throw new CanvasError("FIND_REFS_FAILED", result.error || "Find references failed.");
        }
        return {
            symbol: result.symbol,
            counts: result.counts,
            cocSample: result.cocHits.slice(0, 6).map((x) => `${x.modelName}/${x.element}:${x.line}`),
            extSample: result.extHits.slice(0, 6).map((x) => `${x.modelName}/${x.element}`),
        };
    },

    run_fetchxml: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        const result = await executeFetchXml(entry.workspaceRoot, {
            entitySet: input.entitySet || "",
            fetchXml: input.fetchXml || "",
        });
        entry.fetchXmlResult = result;
        entry.state = await saveWorkspaceState(entry.workspaceRoot, { ...entry.state, tab: "power_platform" });
        broadcastUpdate(entry);
        if (!result.ok) {
            throw new CanvasError("FETCHXML_FAILED", result.error || "FetchXML execution failed.");
        }
        return {
            entitySet: result.entitySet,
            count: result.count,
            columns: result.columns,
            sampleRows: result.rows.slice(0, 5),
        };
    },

    inspect_dataverse_metadata: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        if (input.logicalName) {
            const res = await getDataverseTableMetadata(entry.workspaceRoot, input.logicalName);
            if (!res.ok) throw new CanvasError("METADATA_FAILED", res.error || "Failed to load table metadata.");
            return {
                entity: res.entity,
                attributeCount: res.attributes.length,
                customAttributes: res.attributes.filter((a) => a.isCustom).slice(0, 30),
                relationships: {
                    oneToMany: res.oneToMany.length,
                    manyToOne: res.manyToOne.length,
                    manyToMany: res.manyToMany.length,
                },
                keys: res.keys,
            };
        }
        const res = await listDataverseTables(entry.workspaceRoot, input.filter || "");
        if (!res.ok) throw new CanvasError("METADATA_FAILED", res.error || "Failed to list tables.");
        return { total: res.total, tables: res.tables.slice(0, 30) };
    },

    query_plugin_traces: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        const res = await getPluginTraceLogs(entry.workspaceRoot, {
            top: input.top || 25,
            filter: input.filter || "",
            errorsOnly: Boolean(input.errorsOnly),
        });
        if (!res.ok) throw new CanvasError("TRACE_FAILED", res.error || "Failed to query plug-in trace logs.");
        return { count: res.count, logs: res.logs.slice(0, 15) };
    },

    inspect_solution_layers: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const input = ctx.input || {};
        const res = await getSolutionLayers(entry.workspaceRoot, { solutionName: input.solutionName || "" });
        if (!res.ok) throw new CanvasError("LAYERS_FAILED", res.error || "Failed to inspect solution layers.");
        return {
            selectedSolution: res.selectedSolution,
            activeLayerWarningCount: res.activeLayerWarnings.length,
            components: res.components.slice(0, 15),
        };
    },

    run_dev_doctor: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        return await runDevDoctor(entry.workspaceRoot);
    },

    inspect_copilot_agents: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const res = await getCopilotStudioAgents(entry.workspaceRoot);
        if (!res.ok) throw new CanvasError("COPILOT_AGENTS_FAILED", res.error || "Failed to list Copilot Studio agents.");
        return {
            agentCount: res.agents.length,
            agents: res.agents.slice(0, 20).map((a) => ({
                name: a.name,
                schemaName: a.schemaName,
                state: a.state,
                topics: a.topicCount,
                tools: a.toolCount,
                knowledge: a.knowledgeCount,
                triggers: a.triggerCount,
                publishedOn: a.publishedOn,
            })),
            localWorkspaces: res.localWorkspaces,
        };
    },

    inspect_power_platform_governance: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const [gov, connAi] = await Promise.all([
            getGovernanceAndPipelines(entry.workspaceRoot),
            getConnectorsAndAiPrompts(entry.workspaceRoot),
        ]);
        return {
            pipelinesOk: gov.pipelines.ok,
            dlpOk: gov.dlpPolicies.ok,
            storageOk: gov.storageWarnings.ok,
            customConnectors: connAi.connectors.length,
            aiPrompts: connAi.aiPrompts.length,
            powerFxPlugins: connAi.powerFxPlugins.length,
        };
    },

    inspect_erp_ai_readiness: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const res = await getLiveBusinessSkillsCatalog(entry.workspaceRoot);
        return {
            localSkillCount: res.localSkills.length,
            aiProviderCount: res.aiProviders.length,
            entityFormCoverage: res.coverage,
            liveODataOk: res.liveOk,
            liveSkillCount: res.liveSkills.length,
            modifiedDriftCount: res.driftCount,
            liveNote: res.liveError || "Connected to /data/McpBusinessSkills",
        };
    },

    get_state: async (ctx) => {
        const entry = requireEntry(ctx.instanceId);
        const [aot, pp] = await Promise.all([
            scanCustomAot(entry.workspaceRoot),
            scanPowerPlatformSolutions(entry.workspaceRoot),
        ]);
        return {
            tab: entry.state.tab,
            viewMode: entry.state.viewMode,
            autoFollowChat: entry.state.autoFollowChat !== false,
            selectedElementId: entry.state.selectedElementId,
            selectedNodeKey: entry.state.selectedNodeKey || "root",
            activeRefElement: entry.state.activeRefElement || null,
            models: aot.models.map((m) => ({ name: m.modelName, elements: m.elementCount })),
            customElementCount: aot.elements.length,
            labelCount: aot.labels.length,
            powerPlatformSolutions: pp.solutions.map((s) => ({
                name: s.uniqueName,
                entities: s.entities.length,
                apps: s.apps.length,
                roles: s.roles.length,
            })),
            lastValidation: {
                xppOk: entry.state.lastValidation?.xpp?.ok ?? null,
                powerPlatformOk: entry.state.lastValidation?.powerPlatform?.ok ?? null,
            },
        };
    },
};

const [declaration] = manifest.canvases;

await joinSession({
    canvases: {
        definitions: [
            createCanvas({
                ...declaration,
                actions: declaration.actions?.map((action) => {
                    const handler = Object.hasOwn(actionHandlers, action.name) ? actionHandlers[action.name] : undefined;
                    if (typeof handler !== "function") {
                        throw new Error(`No handler for action "${action.name}" declared in extension.json`);
                    }
                    return { ...action, handler };
                }),
                open: async (ctx) => {
                    const workspaceRoot = path.resolve(ctx.workingDirectory || process.cwd());
                    const logFn = (msg) => ctx.session?.log?.(msg);
                    let entry = instances.get(ctx.instanceId);
                    if (!entry) {
                        entry = await createInstanceServer(ctx.instanceId, workspaceRoot, ctx.session, logFn);
                        instances.set(ctx.instanceId, entry);
                    } else {
                        entry.session = ctx.session;
                        const probe = await probeVsCodeCapabilities();
                        entry.vscodeHost = probe.host;
                        entry.vscodeCanOpen = probe.canOpen;
                        entry.vscodeCaps = {
                            canOpen: probe.canOpen,
                            canOpenDesigner: probe.canOpenDesigner,
                            canOpenFormDesigner: probe.canOpenFormDesigner,
                            xppCommandCount: probe.xppCommands.length,
                        };
                        entry.state = await loadWorkspaceState(entry.workspaceRoot);
                    }

                    const input = ctx.input && typeof ctx.input === "object" ? ctx.input : {};
                    let changed = false;
                    const next = { ...entry.state };
                    if (input.tab && ["aot", "ref", "labels", "data", "debug", "power_platform", "build"].includes(input.tab)) {
                        next.tab = input.tab;
                        changed = true;
                    }
                    if (input.viewMode === "model" || input.viewMode === "classic") {
                        next.viewMode = input.viewMode;
                        changed = true;
                    }
                    if (input.element) {
                        const aot = await scanCustomAot(entry.workspaceRoot);
                        const found = aot.elements.find((e) => e.name.toLowerCase() === String(input.element).toLowerCase());
                        if (found) {
                            next.tab = "aot";
                            next.selectedElementId = found.id;
                            changed = true;
                        }
                    }
                    if (changed) {
                        entry.state = await saveWorkspaceState(entry.workspaceRoot, next);
                        broadcastUpdate(entry);
                    }

                    return {
                        title: declaration.displayName,
                        url: entry.url,
                    };
                },
                onClose: async (ctx) => {
                    const entry = instances.get(ctx.instanceId);
                    if (entry) {
                        instances.delete(ctx.instanceId);
                        if (entry.watchTimer) clearTimeout(entry.watchTimer);
                        for (const w of entry.watchers || []) {
                            try { w.close(); } catch { /* ignore */ }
                        }
                        try { entry.sessionUnsub?.(); } catch { /* ignore */ }
                        await entry.debugger?.disconnect().catch(() => {});
                        for (const client of entry.sseClients) {
                            try {
                                client.end();
                            } catch {
                                // Ignore
                            }
                        }
                        entry.sseClients.clear();
                        await new Promise((resolve) => entry.server.close(() => resolve()));
                    }
                },
            }),
        ],
    },
});

