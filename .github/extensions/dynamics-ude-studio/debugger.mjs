import { execFile, spawn } from "node:child_process";
import { existsSync } from "node:fs";
import path from "node:path";
import { promisify } from "node:util";
import { loadWorkspaceEnv } from "./metadata.mjs";

const execFileAsync = promisify(execFile);

async function loadDebugEnv(workspaceRoot) {
    const base = await loadWorkspaceEnv(workspaceRoot);
    const extra = { FNO_BASE_URL: process.env.FNO_BASE_URL || "", DATAVERSE_URL: process.env.DATAVERSE_URL || "" };
    const envFile = path.join(workspaceRoot, ".env.local");
    if (existsSync(envFile)) {
        try {
            const { readFile } = await import("node:fs/promises");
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

async function resolveDebuggerProxyExe(refMetadataRoot) {
    if (!refMetadataRoot) return { found: false, exePath: "", vsixPath: "" };
    const versionRoot = path.dirname(path.resolve(refMetadataRoot));
    const exePath = path.join(versionRoot, "DebuggerProxy", "Microsoft.Dynamics.AX.DebuggerProxy.exe");
    const vsixPath = path.join(versionRoot, "Microsoft.Dynamics.FinOps.ToolsVS2022.vsix");
    if (existsSync(exePath)) {
        return { found: true, exePath, vsixPath };
    }
    if (existsSync(vsixPath)) {
        // Auto-extract DebuggerProxy/ from the already-downloaded FinOps Tools VSIX
        const ps = [
            "Add-Type -AssemblyName System.IO.Compression.FileSystem;",
            `$dest = '${path.join(versionRoot, "DebuggerProxy").replace(/'/g, "''")}';`,
            "New-Item -ItemType Directory -Force -Path $dest | Out-Null;",
            `$zip = [System.IO.Compression.ZipFile]::OpenRead('${vsixPath.replace(/'/g, "''")}');`,
            "foreach ($e in $zip.Entries) { if ($e.FullName -like 'DebuggerProxy/*' -and -not $e.FullName.EndsWith('/')) { $rel = $e.FullName.Substring(14); $p = Join-Path $dest $rel; $d = Split-Path $p -Parent; if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }; [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $p, $true) } };",
            "$zip.Dispose();",
        ].join(" ");
        try {
            await execFileAsync("pwsh", ["-NoProfile", "-Command", ps], { timeout: 60_000 });
            if (existsSync(exePath)) return { found: true, exePath, vsixPath };
        } catch {
            return { found: false, exePath, vsixPath };
        }
    }
    return { found: false, exePath, vsixPath };
}

async function acquireDataverseToken(dataverseUrl) {
    const clean = String(dataverseUrl || "").replace(/\/+$/, "");
    if (!/^https:\/\/[A-Za-z0-9._-]+$/i.test(clean)) {
        throw new Error("DATAVERSE_URL in .env.local must be a valid HTTPS URL.");
    }
    const bin = process.platform === "win32" ? "az.cmd" : "az";
    const { stdout } = await execFileAsync(
        bin,
        ["account", "get-access-token", "--resource", clean, "--query", "accessToken", "-o", "tsv"],
        { timeout: 25_000, maxBuffer: 64 * 1024, shell: process.platform === "win32" }
    );
    const token = stdout.trim();
    if (!token) throw new Error("Failed to acquire Entra ID token. Run 'az login' first.");
    return token;
}

export function buildXppDebugSourcePath(modelName, axType, elementName) {
    // Matches the exact source path recorded by xppc.exe in custom model PDBs (e:\source\<package>\<axtype>_<name>.xpp)
    return `e:\\source\\${String(modelName || "").toLowerCase()}\\${String(axType || "").toLowerCase()}_${String(elementName || "").toLowerCase()}.xpp`;
}

export class XppDebuggerManager {
    constructor(workspaceRoot, onUpdate) {
        this.workspaceRoot = workspaceRoot;
        this.onUpdate = onUpdate;
        this.child = null;
        this.seq = 1;
        this.pending = new Map();
        this.rawBuf = Buffer.alloc(0);
        this.status = "disconnected"; // disconnected | connecting | attached | paused | error
        this.error = "";
        this.aos = "aos1";
        this.includedModules = [];
        this.breakpoints = new Map(); // id -> { id, modelName, axType, elementName, xppPath, line, verified, message }
        this.stoppedThreadId = null;
        this.threads = [];
        this.stackFrames = [];
        this.selectedFrameId = null;
        this.variables = [];
        this.evalHistory = [];
        this.logs = [];
        this.capabilities = null;
        this._initWaiter = null;
        this._initializedSeen = false;
    }

    pushLog(line) {
        const ts = new Date().toISOString().slice(11, 19);
        this.logs.push(`[${ts}] ${String(line).trim()}`);
        if (this.logs.length > 200) this.logs.shift();
        this.onUpdate?.();
    }

    getSnapshot() {
        return {
            status: this.status,
            error: this.error,
            aos: this.aos,
            includedModules: this.includedModules,
            stoppedThreadId: this.stoppedThreadId,
            threads: this.threads.slice(0, 40),
            stackFrames: this.stackFrames.slice(0, 30),
            selectedFrameId: this.selectedFrameId,
            variables: this.variables.slice(0, 80),
            breakpoints: Array.from(this.breakpoints.values()),
            evalHistory: this.evalHistory.slice(-20),
            logs: this.logs.slice(-80),
            capabilities: this.capabilities ? {
                conditionalBreakpoints: Boolean(this.capabilities.supportsConditionalBreakpoints),
                evaluateForHovers: Boolean(this.capabilities.supportsEvaluateForHovers),
            } : null,
        };
    }

    async checkPrerequisites() {
        const env = await loadDebugEnv(this.workspaceRoot);
        const proxy = await resolveDebuggerProxyExe(env.D365_REF_METADATA);
        return {
            ok: proxy.found && Boolean(env.FNO_BASE_URL) && Boolean(env.DATAVERSE_URL),
            proxyFound: proxy.found,
            hasFnoUrl: Boolean(env.FNO_BASE_URL),
            hasDataverseUrl: Boolean(env.DATAVERSE_URL),
            defaultModules: [
                env.D365_PACKAGE ? `Dynamics.AX.${env.D365_PACKAGE}.dll` : "Dynamics.AX.MyFactory.dll",
                env.D365_PACKAGE ? `Dynamics.AX.${env.D365_PACKAGE}Test.dll` : "Dynamics.AX.MyFactoryTest.dll",
            ],
            hint: proxy.found
                ? "Microsoft.Dynamics.AX.DebuggerProxy.exe ready"
                : "Download FinOps Tools VSIX via scripts\\Get-UdeMetadata.ps1 -IncludeVsix",
        };
    }

    sendDap(command, args = {}, timeoutMs = 30_000) {
        if (!this.child || !this.child.stdin.writable) {
            return Promise.reject(new Error("DebuggerProxy is not running."));
        }
        const seq = this.seq++;
        const payload = JSON.stringify({ seq, type: "request", command, arguments: args });
        const frame = `Content-Length: ${Buffer.byteLength(payload, "utf8")}\r\n\r\n${payload}`;
        return new Promise((resolve, reject) => {
            const timer = setTimeout(() => {
                this.pending.delete(seq);
                reject(new Error(`DAP request '${command}' timed out after ${timeoutMs}ms`));
            }, timeoutMs);
            this.pending.set(seq, { resolve, reject, timer, command });
            this.child.stdin.write(frame, "utf8");
        });
    }

    handleStdoutChunk(chunk) {
        this.rawBuf = Buffer.concat([this.rawBuf, chunk]);
        while (true) {
            const sepIdx = this.rawBuf.indexOf("\r\n\r\n");
            if (sepIdx === -1) break;
            const header = this.rawBuf.slice(0, sepIdx).toString("ascii");
            const lenMatch = header.match(/Content-Length:\s*(\d+)/i);
            if (!lenMatch) {
                this.rawBuf = this.rawBuf.slice(sepIdx + 4);
                continue;
            }
            const bodyLen = Number(lenMatch[1]);
            const totalLen = sepIdx + 4 + bodyLen;
            if (this.rawBuf.length < totalLen) break;
            const bodyStr = this.rawBuf.slice(sepIdx + 4, totalLen).toString("utf8");
            this.rawBuf = this.rawBuf.slice(totalLen);
            try {
                this.handleDapMessage(JSON.parse(bodyStr));
            } catch (err) {
                this.pushLog(`DAP parse error: ${err.message}`);
            }
        }
    }

    async handleDapMessage(msg) {
        if (msg.type === "response") {
            const p = this.pending.get(msg.request_seq);
            if (p) {
                clearTimeout(p.timer);
                this.pending.delete(msg.request_seq);
                if (msg.success) p.resolve(msg.body || {});
                else p.reject(new Error(msg.message || `DAP '${msg.command}' failed`));
            }
            return;
        }
        if (msg.type === "event") {
            const ev = msg.event;
            const b = msg.body || {};
            if (ev === "output") {
                if (b.output && b.category !== "telemetry") {
                    this.pushLog(`[${b.category || "out"}] ${b.output}`);
                }
            } else if (ev === "initialized") {
                this._initializedSeen = true;
                if (this._initWaiter) {
                    const fn = this._initWaiter;
                    this._initWaiter = null;
                    fn();
                }
                this.pushLog("Remote UDE vsdbg initialized.");
            } else if (ev === "stopped") {
                this.status = "paused";
                this.stoppedThreadId = b.threadId ?? 1;
                this.pushLog(`Paused (${b.reason || "breakpoint"}) on thread #${this.stoppedThreadId}`);
                await this.refreshStoppedContext().catch((e) => this.pushLog(`Inspect error: ${e.message}`));
                this.onUpdate?.();
            } else if (ev === "continued") {
                this.status = "attached";
                this.stoppedThreadId = null;
                this.stackFrames = [];
                this.variables = [];
                this.pushLog("Execution resumed.");
                this.onUpdate?.();
            } else if (ev === "breakpoint" && b.breakpoint) {
                for (const bp of this.breakpoints.values()) {
                    if (bp.line === b.breakpoint.line) {
                        bp.verified = Boolean(b.breakpoint.verified);
                        bp.message = b.breakpoint.message || "";
                    }
                }
                this.onUpdate?.();
            } else if (ev === "terminated" || ev === "exited") {
                this.pushLog(`Remote debug session ${ev}.`);
                await this.disconnect();
            }
        }
    }

    async refreshStoppedContext() {
        const th = await this.sendDap("threads", {}, 15_000);
        this.threads = th.threads || [];
        const tid = this.stoppedThreadId || this.threads[0]?.id;
        if (!tid) return;
        const st = await this.sendDap("stackTrace", { threadId: tid, startFrame: 0, levels: 25 }, 15_000);
        this.stackFrames = (st.stackFrames || []).map((f) => ({
            id: f.id,
            name: f.name,
            line: f.line,
            column: f.column,
            sourcePath: f.source?.path || f.source?.name || "",
        }));
        if (this.stackFrames.length > 0) {
            await this.selectFrame(this.stackFrames[0].id);
        }
    }

    async selectFrame(frameId) {
        this.selectedFrameId = frameId;
        this.variables = [];
        const sc = await this.sendDap("scopes", { frameId }, 15_000);
        const firstScope = (sc.scopes || [])[0];
        if (firstScope?.variablesReference) {
            const v = await this.sendDap("variables", { variablesReference: firstScope.variablesReference }, 15_000);
            this.variables = (v.variables || []).map((x) => ({
                name: x.name,
                value: x.value,
                type: x.type || "",
            }));
        }
        this.onUpdate?.();
    }

    async syncBreakpointsForPath(xppPath, force = false) {
        if (!force && this.status !== "attached" && this.status !== "paused") return;
        const matching = Array.from(this.breakpoints.values()).filter((b) => b.xppPath === xppPath);
        const res = await this.sendDap(
            "setBreakpoints",
            {
                source: { path: xppPath, name: path.basename(xppPath) },
                breakpoints: matching.map((b) => ({ line: b.line })),
            },
            15_000
        );
        const returned = res.breakpoints || [];
        matching.forEach((bp, i) => {
            if (returned[i]) {
                bp.verified = Boolean(returned[i].verified);
                bp.message = returned[i].message || "";
            }
        });
        this.onUpdate?.();
    }

    async toggleBreakpoint({ modelName, axType, elementName, line }) {
        const lineNum = Math.max(1, Number(line) || 1);
        const xppPath = buildXppDebugSourcePath(modelName, axType, elementName);
        const id = `${xppPath}:${lineNum}`;
        if (this.breakpoints.has(id)) {
            this.breakpoints.delete(id);
            this.pushLog(`Removed breakpoint ${elementName}:${lineNum}`);
        } else {
            this.breakpoints.set(id, {
                id,
                modelName,
                axType,
                elementName,
                xppPath,
                line: lineNum,
                verified: false,
                message: "Pending attach",
            });
            this.pushLog(`Set breakpoint ${elementName}:${lineNum}`);
        }
        await this.syncBreakpointsForPath(xppPath).catch((e) => this.pushLog(`Breakpoint sync: ${e.message}`));
        this.onUpdate?.();
        return this.getSnapshot();
    }

    async verifyUdeTunnel({ aos = "aos1" } = {}) {
        if (this.child) await this.disconnect();
        const env = await loadDebugEnv(this.workspaceRoot);
        if (!env.FNO_BASE_URL || !env.DATAVERSE_URL) {
            throw new Error("FNO_BASE_URL and DATAVERSE_URL must be configured in .env.local.");
        }
        const proxy = await resolveDebuggerProxyExe(env.D365_REF_METADATA);
        if (!proxy.found) {
            throw new Error("Microsoft.Dynamics.AX.DebuggerProxy.exe not found. Run scripts\\Get-UdeMetadata.ps1 -IncludeVsix first.");
        }

        const fnoHost = new URL(env.FNO_BASE_URL).hostname;
        const cleanAos = /^[A-Za-z0-9_-]{2,20}$/.test(String(aos || "")) ? String(aos) : "aos1";
        this.status = "connecting";
        this.error = "";
        this.aos = cleanAos;
        this.logs = [];
        this.onUpdate?.();

        this.pushLog("Acquiring Entra ID token for Dataverse UDE…");
        const token = await acquireDataverseToken(env.DATAVERSE_URL);
        const ephemeralPort = 52000 + Math.floor(Math.random() * 5000);
        this.pushLog(`Testing live WebSocket tunnel via DebuggerProxy -> ${fnoHost} (${cleanAos})…`);

        const child = spawn(
            proxy.exePath,
            [
                "--port", String(ephemeralPort),
                "--remoteProxyHost", fnoHost,
                "--aos", cleanAos,
                "--VSVersion", "vsdbg",
                "--accessToken", token,
            ],
            { stdio: ["pipe", "pipe", "pipe"] }
        );
        this.child = child;
        this.rawBuf = Buffer.alloc(0);
        child.stdout.on("data", (d) => this.handleStdoutChunk(d));
        child.stderr.on("data", (d) => {
            for (const line of d.toString("utf8").split(/\r?\n/)) {
                if (line.trim()) this.pushLog(line.trim());
            }
        });

        try {
            await new Promise((r) => setTimeout(r, 1200));
            this.capabilities = await this.sendDap("initialize", {
                clientID: "fno-xpp-studio",
                clientName: "F&O Studio Canvas",
                adapterID: "clr",
                linesStartAt1: true,
                columnsStartAt1: true,
                pathFormat: "path",
            });
            this.status = "verified";
            this.pushLog("UDE remote-debugger WebSocket & DAP initialize VERIFIED! Press F5 in VS Code ('Attach to UDE AOS') for licensed vsdbg breakpoints.");
            await this.disconnect(false, "verified");
            return this.getSnapshot();
        } catch (err) {
            this.status = "error";
            this.error = err?.message || String(err);
            this.pushLog(`Tunnel check failed: ${this.error}`);
            await this.disconnect(true);
            throw err;
        }
    }

    async attach({ modules, aos = "aos1", confirm = false }) {
        if (confirm !== true) {
            throw new Error("Explicit human confirmation is required to attach the debugger to a live UDE AOS.");
        }
        if (this.child) await this.disconnect();

        const env = await loadDebugEnv(this.workspaceRoot);
        if (!env.FNO_BASE_URL || !env.DATAVERSE_URL) {
            throw new Error("FNO_BASE_URL and DATAVERSE_URL must be configured in .env.local.");
        }
        const proxy = await resolveDebuggerProxyExe(env.D365_REF_METADATA);
        if (!proxy.found) {
            throw new Error("Microsoft.Dynamics.AX.DebuggerProxy.exe not found. Run scripts\\Get-UdeMetadata.ps1 -IncludeVsix first.");
        }

        const fnoHost = new URL(env.FNO_BASE_URL).hostname;
        const cleanAos = /^[A-Za-z0-9_-]{2,20}$/.test(String(aos || "")) ? String(aos) : "aos1";
        const defaultMods = [
            env.D365_PACKAGE ? `Dynamics.AX.${env.D365_PACKAGE}.dll` : "Dynamics.AX.MyFactory.dll",
            env.D365_PACKAGE ? `Dynamics.AX.${env.D365_PACKAGE}Test.dll` : "Dynamics.AX.MyFactoryTest.dll",
        ];
        const modList = Array.isArray(modules) && modules.length
            ? modules.map((m) => String(m).trim()).filter(Boolean)
            : defaultMods;

        this.status = "connecting";
        this.error = "";
        this.aos = cleanAos;
        this.includedModules = modList;
        this.logs = [];
        this.threads = [];
        this.stackFrames = [];
        this.variables = [];
        this.onUpdate?.();

        this.pushLog(`Acquiring Entra ID token for Dataverse UDE…`);
        const token = await acquireDataverseToken(env.DATAVERSE_URL);
        const ephemeralPort = 52000 + Math.floor(Math.random() * 5000);

        this.pushLog(`Starting Microsoft.Dynamics.AX.DebuggerProxy.exe -> ${fnoHost} (${cleanAos})…`);
        const child = spawn(
            proxy.exePath,
            [
                "--port", String(ephemeralPort),
                "--remoteProxyHost", fnoHost,
                "--aos", cleanAos,
                "--VSVersion", "vsdbg",
                "--accessToken", token,
            ],
            { stdio: ["pipe", "pipe", "pipe"] }
        );
        this.child = child;
        this.rawBuf = Buffer.alloc(0);

        child.stdout.on("data", (d) => this.handleStdoutChunk(d));
        child.stderr.on("data", (d) => {
            for (const line of d.toString("utf8").split(/\r?\n/)) {
                if (line.trim()) this.pushLog(line.trim());
            }
        });
        child.on("exit", (code) => {
            if (this.child === child) {
                this.child = null;
                if (this.status !== "disconnected") {
                    this.status = "disconnected";
                    this.pushLog(`DebuggerProxy exited (code ${code}).`);
                }
                for (const p of this.pending.values()) {
                    clearTimeout(p.timer);
                    p.reject(new Error("DebuggerProxy exited"));
                }
                this.pending.clear();
                this.onUpdate?.();
            }
        });

        try {
            // Official DAP + vsdbg handshake:
            // 1. initialize -> 2. start attach -> 3. wait for 'initialized' event -> 4. setBreakpoints + configurationDone -> 5. await attach
            this._initializedSeen = false;
            await new Promise((r) => setTimeout(r, 1200));
            this.capabilities = await this.sendDap("initialize", {
                clientID: "fno-xpp-studio",
                clientName: "F&O Studio Canvas",
                adapterID: "clr",
                linesStartAt1: true,
                columnsStartAt1: true,
                pathFormat: "path",
                supportsVariableType: true,
            });
            this.pushLog("DAP initialize succeeded. Sending attach to AXHost.exe…");

            const attachPromise = this.sendDap(
                "attach",
                {
                    name: "AXHostAttach",
                    type: "clr",
                    request: "attach",
                    processName: "AXHost.exe",
                    console: "internalConsole",
                    symbolOptions: {
                        moduleFilter: {
                            mode: "loadOnlyIncluded",
                            includedModules: modList,
                            includeSymbolsNextToModules: false,
                        },
                    },
                },
                45_000
            );

            if (!this._initializedSeen) {
                await new Promise((resolve) => {
                    const t = setTimeout(resolve, 12_000);
                    this._initWaiter = () => {
                        clearTimeout(t);
                        resolve();
                    };
                });
            }

            const uniquePaths = new Set(Array.from(this.breakpoints.values()).map((b) => b.xppPath));
            for (const p of uniquePaths) {
                await this.syncBreakpointsForPath(p, true).catch((e) => this.pushLog(`Breakpoint sync (${path.basename(p)}): ${e.message}`));
            }
            await this.sendDap("configurationDone", {}, 25_000);
            await attachPromise;

            this.status = "attached";
            this.pushLog(`Attached cleanly to remote AXHost.exe (${modList.join(", ")})!`);

            const th = await this.sendDap("threads", {}, 15_000).catch(() => ({ threads: [] }));
            this.threads = th.threads || [];
            this.onUpdate?.();
            return this.getSnapshot();
        } catch (err) {
            this.status = "error";
            this.error = err?.message || String(err);
            this.pushLog(`Attach failed: ${this.error}`);
            await this.disconnect(true);
            throw err;
        }
    }

    async control(action, params = {}) {
        const tid = this.stoppedThreadId || this.threads[0]?.id || 1;
        if (action === "continue") {
            await this.sendDap("continue", { threadId: tid });
            this.status = "attached";
            this.stoppedThreadId = null;
        } else if (action === "next") {
            await this.sendDap("next", { threadId: tid });
        } else if (action === "stepIn") {
            await this.sendDap("stepIn", { threadId: tid });
        } else if (action === "stepOut") {
            await this.sendDap("stepOut", { threadId: tid });
        } else if (action === "pause") {
            await this.sendDap("pause", { threadId: tid });
        } else if (action === "threads") {
            const th = await this.sendDap("threads", {});
            this.threads = th.threads || [];
        } else if (action === "selectFrame") {
            await this.selectFrame(Number(params.frameId));
        } else if (action === "evaluate") {
            const expr = String(params.expression || "").trim();
            if (!expr) throw new Error("Expression is required.");
            const res = await this.sendDap("evaluate", {
                expression: expr,
                frameId: this.selectedFrameId || this.stackFrames[0]?.id,
                context: "watch",
            });
            this.evalHistory.push({ expr, result: res.result ?? "", type: res.type || "" });
        } else {
            throw new Error(`Unknown debug control action: ${action}`);
        }
        this.onUpdate?.();
        return this.getSnapshot();
    }

    async disconnect(preserveError = false, overrideStatus = "disconnected") {
        const c = this.child;
        if (c) {
            try {
                await this.sendDap("disconnect", { restart: false, terminateDebuggee: false }, 2500).catch(() => {});
            } catch {
                // ignore
            }
            this.child = null;
            try {
                c.kill();
            } catch {
                // ignore
            }
        }
        for (const p of this.pending.values()) {
            clearTimeout(p.timer);
            p.reject(new Error("Disconnected"));
        }
        this.pending.clear();
        if (!preserveError) {
            this.status = overrideStatus;
            this.error = "";
        }
        this.stoppedThreadId = null;
        this.threads = [];
        this.stackFrames = [];
        this.variables = [];
        this.onUpdate?.();
        return this.getSnapshot();
    }
}
