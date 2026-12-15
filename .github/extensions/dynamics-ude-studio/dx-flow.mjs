// Dev-Flow Smoothness Upgrades for Dynamics UDE Studio (zero external dependencies)
// 1. Morning Doctor (parallel health checks: az, pac, UDE metadata version, LocalDB, gh, git)
// 2. Structured X++ Compiler & BP Diagnostics Parser (clickable file/line -> Fix in Chat)
// 3. Workflow Cockpit (active branch, commits, open issues/PRs, smart Next Action)
// 4. Smart `+ Extend` Scaffolding directly from any Standard Reference Element

import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";
import { loadWorkspaceEnv } from "./metadata.mjs";

const execFileAsync = promisify(execFile);
const doctorCache = new Map();
const githubCache = new Map();
const CACHE_TTL_MS = 60_000;

async function runQuick(cmd, args, cwd, { timeout = 12000, shell = false } = {}) {
    try {
        const { stdout, stderr } = await execFileAsync(cmd, args, {
            cwd,
            timeout,
            maxBuffer: 1024 * 1024,
            windowsHide: true,
            shell,
        });
        return { ok: true, stdout: stdout.trim(), stderr: stderr.trim() };
    } catch (err) {
        return { ok: false, stdout: (err.stdout || "").trim(), stderr: (err.stderr || err.message || "").trim() };
    }
}

// =========================================================================
// 1. MORNING DOCTOR (Auto-Heal Preflight)
// =========================================================================
export async function runDevDoctor(workspaceRoot, { force = false } = {}) {
    const cached = doctorCache.get(workspaceRoot);
    if (!force && cached && cached.expiresAt > Date.now()) {
        return cached.data;
    }
    const env = await loadWorkspaceEnv(workspaceRoot);
    const roots = {
        refRoot: env.D365_REF_METADATA || "",
        customRoot: env.D365_CUSTOM_METADATA || path.join(workspaceRoot, "src", "xpp", "Metadata"),
    };
    const checks = [];

    const [azRes, pacRes, ghRes, gitBranch, gitDirty, localDbRes] = await Promise.all([
        runQuick(
            process.platform === "win32" ? "az.cmd" : "az",
            ["account", "show", "--query", "{user:user.name,tenant:tenantId}", "-o", "json"],
            workspaceRoot,
            { timeout: 10000, shell: process.platform === "win32" }
        ),
        runQuick(process.platform === "win32" ? "pac.exe" : "pac", ["auth", "list"], workspaceRoot, { timeout: 12000 }),
        runQuick("gh", ["auth", "status"], workspaceRoot, { timeout: 8000 }),
        runQuick("git", ["rev-parse", "--abbrev-ref", "HEAD"], workspaceRoot, { timeout: 5000 }),
        runQuick("git", ["status", "--short"], workspaceRoot, { timeout: 5000 }),
        runQuick("sqllocaldb", ["info", "MSSQLLocalDB"], workspaceRoot, { timeout: 6000 }),
    ]);

    // Check 1: Entra ID / Azure CLI
    if (azRes.ok) {
        let user = "Signed in";
        try { user = JSON.parse(azRes.stdout).user || user; } catch { /* ignore */ }
        checks.push({ id: "az", name: "Azure CLI (Entra ID)", status: "pass", detail: user, fixHint: "" });
    } else {
        checks.push({ id: "az", name: "Azure CLI (Entra ID)", status: "fail", detail: "Token expired or not signed in", fixHint: "Run `az login` in terminal" });
    }

    // Check 2: PAC CLI active env vs .env.local DATAVERSE_URL
    let dvUrl = process.env.DATAVERSE_URL || env.DATAVERSE_URL || "";
    const envFile = path.join(workspaceRoot, ".env.local");
    if (!dvUrl && existsSync(envFile)) {
        const raw = await readFile(envFile, "utf8");
        const m = raw.match(/^DATAVERSE_URL=(.*)$/m);
        if (m) dvUrl = m[1].trim().replace(/^["']|["']$/g, "");
    }
    const dvHost = dvUrl.replace(/^https?:\/\//i, "").replace(/\/.*$/, "").toLowerCase();
    const activePacLine = (pacRes.stdout || "").split(/\r?\n/).find((l) => l.includes("*")) || "";
    if (!pacRes.ok) {
        checks.push({ id: "pac", name: "Power Platform CLI (pac)", status: "fail", detail: "Unable to query pac auth list", fixHint: "Run `pac auth create`" });
    } else if (dvHost && activePacLine.toLowerCase().includes(dvHost)) {
        checks.push({ id: "pac", name: "PAC Active UDE Match", status: "pass", detail: `Active profile matches ${dvHost}`, fixHint: "" });
    } else if (activePacLine) {
        checks.push({ id: "pac", name: "PAC Active UDE Match", status: "warn", detail: `Active PAC profile differs from .env.local (${dvHost || "unset"})`, fixHint: `Run \`pac auth create --environment ${dvUrl || "<DATAVERSE_URL>"}\`` });
    } else {
        checks.push({ id: "pac", name: "PAC Active UDE Match", status: "warn", detail: "No active PAC auth profile selected", fixHint: "Run `pac auth select`" });
    }

    // Check 3: Reference Metadata & xppc compiler
    const refVer = (roots.refRoot || "").match(/(\d+\.\d+\.\d+\.\d+)/)?.[1] || "";
    const hasXppc = Boolean(roots.refRoot && existsSync(path.join(roots.refRoot, "bin", "xppc.exe")));
    if (hasXppc) {
        checks.push({ id: "refmeta", name: "UDE Reference Metadata", status: "pass", detail: `Version ${refVer || "Connected"} (xppc.exe ready)`, fixHint: "" });
    } else {
        checks.push({ id: "refmeta", name: "UDE Reference Metadata", status: "fail", detail: "PackagesLocalDirectory or xppc.exe not found", fixHint: "Run `scripts\\Get-UdeMetadata.ps1` and set D365_REF_METADATA in .env.local" });
    }

    // Check 4: SQL LocalDB
    const ldbRunning = localDbRes.ok && /State:\s*Running/i.test(localDbRes.stdout);
    checks.push({
        id: "localdb",
        name: "SQL Server LocalDB",
        status: localDbRes.ok ? (ldbRunning ? "pass" : "warn") : "warn",
        detail: ldbRunning ? "MSSQLLocalDB is Running" : (localDbRes.ok ? "MSSQLLocalDB is Stopped (auto-starts on build)" : "sqllocaldb not detected"),
        fixHint: ldbRunning ? "" : "Run `sqllocaldb start MSSQLLocalDB`",
        quickFixId: !ldbRunning && localDbRes.ok ? "start_localdb" : "",
        quickFixLabel: !ldbRunning && localDbRes.ok ? "Start LocalDB" : "",
    });

    // Check 5: GitHub CLI
    checks.push({
        id: "gh",
        name: "GitHub CLI (gh)",
        status: ghRes.ok ? "pass" : "warn",
        detail: ghRes.ok ? "Authenticated" : "Not authenticated",
        fixHint: ghRes.ok ? "" : "Run `gh auth login`",
    });

    // Check 6: Git Branch Hygiene
    const br = gitBranch.stdout || "unknown";
    const dirtyCount = gitDirty.stdout ? gitDirty.stdout.split(/\r?\n/).filter(Boolean).length : 0;
    checks.push({
        id: "git",
        name: "Git Branch & Tree",
        status: "pass",
        detail: `Branch: ${br} · ${dirtyCount} modified file(s)`,
        fixHint: br === "main" ? "Create a `release/<ReleaseId>` (or `adr/<StoryId>`) branch before committing changes" : "",
    });

    const overall = checks.some((c) => c.status === "fail")
        ? "fail"
        : checks.some((c) => c.status === "warn")
        ? "warn"
        : "pass";

    const result = { ok: true, overall, checkedAt: new Date().toISOString(), branch: br, refVersion: refVer, checks };
    doctorCache.set(workspaceRoot, { data: result, expiresAt: Date.now() + CACHE_TTL_MS });
    return result;
}

// =========================================================================
// 2. CLICKABLE X++ COMPILER & BP DIAGNOSTICS PARSER
// =========================================================================
export function parseXppDiagnostics(rawOutput = "") {
    const diagnostics = [];
    const lines = String(rawOutput || "").split(/\r?\n/);
    for (const line of lines) {
        const trimmed = line.trim();
        if (!trimmed) continue;

        // Pattern A: MSBuild / xppc style: path(line,col): error/warning CODE: message
        const m1 = trimmed.match(/^(.+?)\((\d+)(?:,(\d+))?\)\s*:\s*(error|warning)\s*([A-Za-z0-9_-]*)\s*:\s*(.+)$/i);
        if (m1) {
            diagnostics.push({
                severity: m1[4].toLowerCase() === "error" ? "error" : "warning",
                code: m1[5] || "XPP",
                file: m1[1].trim(),
                element: path.basename(m1[1].trim()).replace(/\.(xml|xpp)$/i, ""),
                line: Number(m1[2]) || 1,
                message: m1[6].trim(),
            });
            continue;
        }

        // Pattern B: xppbp XML or log style: Error/Warning ... in ElementName
        const m2 = trimmed.match(/\b(Error|Warning)\b\s*[:\[]\s*([A-Za-z0-9_-]*)\s*\]?\s*(.+)$/i);
        if (m2 && !/0\s+(error|warning)/i.test(trimmed) && !/Errors:\s*0|Warnings:\s*0/i.test(trimmed)) {
            const elemMatch = m2[3].match(/\b([A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)?)\b/);
            diagnostics.push({
                severity: m2[1].toLowerCase() === "error" ? "error" : "warning",
                code: m2[2] || "BP",
                file: "",
                element: elemMatch ? elemMatch[1] : "",
                line: 1,
                message: m2[3].trim(),
            });
        }
    }
    return diagnostics.slice(0, 80);
}

// =========================================================================
// 3. WORKFLOW COCKPIT + VS CODE-STYLE GIT GRAPH
// =========================================================================
export async function runDoctorQuickFix(workspaceRoot, { fixId, confirm } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required." };
    if (fixId === "start_localdb") {
        const res = await runQuick("sqllocaldb", ["start", "MSSQLLocalDB"], workspaceRoot, { timeout: 15000 });
        return { ok: res.ok, message: res.ok ? (res.stdout || "MSSQLLocalDB started.") : (res.stderr || "Failed to start LocalDB.") };
    }
    return { ok: false, error: `Unsupported quick fix: ${fixId}` };
}

export async function getCommitDetail(workspaceRoot, sha) {
    const clean = String(sha || "").trim();
    if (!/^[0-9a-f]{6,40}$/i.test(clean)) return { ok: false, error: "Invalid commit SHA." };
    const res = await runQuick("git", ["show", "--name-status", "--format=%H%x1f%an%x1f%ad%x1f%s", "--date=short", clean], workspaceRoot, { timeout: 6000 });
    if (!res.ok) return { ok: false, error: res.stderr || "git show failed." };
    const lines = res.stdout.split(/\r?\n/);
    const [hash, author, date, subject] = (lines[0] || "").split("\x1f");
    const files = lines.slice(1).filter((l) => l.trim()).map((l) => {
        const [status, ...rest] = l.split(/\t/);
        return { status: status.trim(), path: rest.join("\t").trim() };
    });
    return { ok: true, hash, author, date, subject, files };
}

export async function getGitGraph(workspaceRoot, { limit = 35, skip = 0, scope = "active" } = {}) {
    // Streaming --date-order + --max-count + --skip stays <20ms even on 50,000+ commit monorepos
    // (unlike --all --topo-order which buffers the entire repo DAG before emitting commit #1).
    const cap = Math.max(10, Math.min(100, Number(limit) || 35));
    const offset = Math.max(0, Number(skip) || 0);
    const refArgs = scope === "all" ? ["--all"] : ["--branches", "--remotes=origin", "HEAD"];

    const [brRes, aheadRes, statusRes, logRes] = await Promise.all([
        runQuick("git", ["rev-parse", "--abbrev-ref", "HEAD"], workspaceRoot, { timeout: 3000 }),
        runQuick("git", ["rev-list", "--left-right", "--count", "@{upstream}...HEAD"], workspaceRoot, { timeout: 3000 }),
        runQuick("git", ["status", "--short"], workspaceRoot, { timeout: 3000 }),
        runQuick(
            "git",
            ["log", ...refArgs, "--date-order", `--skip=${offset}`, `--max-count=${cap + 1}`, "--format=%H%x1f%h%x1f%P%x1f%D%x1f%an%x1f%ar%x1f%s"],
            workspaceRoot,
            { timeout: 5000 }
        ),
    ]);

    const branch = brRes.stdout || "main";
    let behind = 0;
    let ahead = 0;
    if (aheadRes.ok && aheadRes.stdout) {
        const parts = aheadRes.stdout.trim().split(/\s+/);
        behind = Number(parts[0]) || 0;
        ahead = Number(parts[1]) || 0;
    }

    // Bounded outgoing check (max 200 commits) so even huge unpushed branches stay O(1)
    const outgoingSet = new Set();
    if (ahead > 0) {
        const outRes = await runQuick("git", ["rev-list", "--max-count=200", "@{upstream}..HEAD"], workspaceRoot, { timeout: 3000 });
        if (outRes.ok) {
            for (const h of outRes.stdout.split(/\r?\n/).filter(Boolean)) outgoingSet.add(h.trim());
        }
    }

    const rawLines = (logRes.stdout || "").split(/\r?\n/).filter(Boolean);
    const hasMore = rawLines.length > cap;
    const commits = [];
    for (const line of rawLines.slice(0, cap)) {
        const [hash, shortHash, parentsRaw, refsRaw, author, relDate, subject] = line.split("\x1f");
        if (!hash) continue;
        const parents = (parentsRaw || "").trim() ? parentsRaw.trim().split(/\s+/) : [];
        const refs = (refsRaw || "")
            .split(",")
            .map((r) => r.trim())
            .filter((r) => Boolean(r) && !r.endsWith("/HEAD"))
            .map((r) => {
                if (r.startsWith("HEAD -> ")) return { label: r.slice(8), kind: "head" };
                if (r.startsWith("tag: ")) return { label: r.slice(5), kind: "tag" };
                if (r.includes("/")) return { label: r, kind: "remote" };
                return { label: r, kind: "branch" };
            });
        commits.push({
            hash,
            shortHash,
            parents,
            refs,
            author: author || "",
            relDate: relDate || "",
            subject: subject || "",
            isMerge: parents.length > 1,
            isOutgoing: outgoingSet.has(hash),
        });
    }

    const modifiedFiles = (statusRes.stdout || "").split(/\r?\n/).filter(Boolean);
    return { ok: true, branch, ahead, behind, skip: offset, limit: cap, hasMore, scope, modifiedFiles, commits };
}

export async function getGitHubOverview(workspaceRoot, { force = false } = {}) {
    const cached = githubCache.get(workspaceRoot);
    if (!force && cached && cached.expiresAt > Date.now()) {
        return cached.data;
    }
    const [brRes, issuesRes, prsRes] = await Promise.all([
        runQuick("git", ["rev-parse", "--abbrev-ref", "HEAD"], workspaceRoot, { timeout: 3000 }),
        runQuick("gh", ["issue", "list", "--state", "open", "--limit", "12", "--json", "number,title,labels"], workspaceRoot, { timeout: 7000 }),
        runQuick("gh", ["pr", "list", "--state", "open", "--limit", "12", "--json", "number,title,headRefName,isDraft"], workspaceRoot, { timeout: 7000 }),
    ]);

    const branch = brRes.stdout || "main";
    let openIssues = [];
    let openPrs = [];
    try { if (issuesRes.ok && issuesRes.stdout) openIssues = JSON.parse(issuesRes.stdout); } catch { /* ignore */ }
    try { if (prsRes.ok && prsRes.stdout) openPrs = JSON.parse(prsRes.stdout); } catch { /* ignore */ }

    const actions = [];
    if (branch === "main") {
        if (openIssues.some((i) => (i.labels || []).some((l) => l.name === "tdd-request"))) {
            actions.push({ label: "Start TDD (/start-tdd)", prompt: "/start-tdd", primary: true });
        }
        actions.push({ label: "Create Release (/create-release)", prompt: "/create-release", primary: actions.length === 0 });
    } else if (branch.startsWith("adr/")) {
        actions.push({ label: "Continue ADR / Glossary (/start-tdd)", prompt: "/start-tdd", primary: true });
    } else if (branch.startsWith("release/")) {
        actions.push({ label: "Implement Story (/start-implementation)", prompt: "/start-implementation", primary: true });
        actions.push({ label: "Run Code Review (/start-review)", prompt: "/start-review", primary: false });
        actions.push({ label: "Author Playwright Tests (/start-regression-tests)", prompt: "/start-regression-tests", primary: false });
    }
    if (openPrs.length) {
        actions.push({ label: `Review PR #${openPrs[0].number} (/start-review)`, prompt: `/start-review #${openPrs[0].number}`, primary: false });
    }

    const result = {
        ok: true,
        branch,
        openIssues: openIssues.map((i) => ({ number: i.number, title: i.title, labels: (i.labels || []).map((l) => l.name) })),
        openPrs: openPrs.map((p) => ({ number: p.number, title: p.title, branch: p.headRefName, draft: Boolean(p.isDraft) })),
        recommendedActions: actions,
    };
    githubCache.set(workspaceRoot, { data: result, expiresAt: Date.now() + CACHE_TTL_MS });
    return result;
}

export async function getWorkflowCockpit(workspaceRoot, { force = false } = {}) {
    const [graph, gh] = await Promise.all([
        getGitGraph(workspaceRoot, { limit: 35, skip: 0 }),
        getGitHubOverview(workspaceRoot, { force }),
    ]);
    return {
        ok: true,
        branch: graph.branch,
        ahead: graph.ahead,
        behind: graph.behind,
        gitGraph: graph,
        modifiedFiles: graph.modifiedFiles,
        recentCommits: graph.commits.slice(0, 8).map((c) => ({ sha: c.shortHash, message: c.subject })),
        openIssues: gh.openIssues,
        openPrs: gh.openPrs,
        recommendedActions: gh.recommendedActions,
    };
}

// =========================================================================
// 4. SMART `+ EXTEND` SCAFFOLDING FROM ANY STANDARD REFERENCE ELEMENT
// =========================================================================
function xmlEsc(v) {
    return String(v ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
}

export async function scaffoldFromReference(workspaceRoot, { refElement, refType = "AxTable", kind = "coc_class", methodName = "validateWrite", confirm = false } = {}) {
    if (confirm !== true) return { ok: false, error: "Explicit human confirmation required before creating metadata files." };
    const cleanElem = String(refElement || "").trim();
    if (!/^[A-Za-z][A-Za-z0-9_]{1,80}$/.test(cleanElem)) {
        return { ok: false, error: "Invalid standard reference element name." };
    }
    const env = await loadWorkspaceEnv(workspaceRoot);
    const roots = {
        refRoot: env.D365_REF_METADATA || "",
        customRoot: env.D365_CUSTOM_METADATA || path.join(workspaceRoot, "src", "xpp", "Metadata"),
    };
    if (!roots.customRoot) return { ok: false, error: "D365_CUSTOM_METADATA is not configured in .env.local." };

    const pkg = env.D365_PACKAGE || "MyFactory";
    const model = env.D365_MODEL || pkg;
    const prefix = (env.D365_PREFIX || "MYF").toUpperCase();
    const testPkg = `${pkg}Test`;
    const testModel = `${model}Test`;

    let targetDir;
    let fileName;
    let xml;

    if (kind === "table_extension") {
        const extName = `${cleanElem}.${prefix}Extension`;
        targetDir = path.join(roots.customRoot, pkg, model, "AxTableExtension");
        fileName = `${extName}.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\n<AxTableExtension xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\n\t<Name>${xmlEsc(extName)}</Name>\n\t<FieldGroupExtensions />\n\t<FieldGroups />\n\t<FieldModifications />\n\t<Fields />\n\t<FullTextIndexes />\n\t<Indexes />\n\t<Mappings />\n\t<PropertyModifications />\n\t<RelationExtensions />\n\t<RelationModifications />\n\t<Relations />\n</AxTableExtension>\n`;
    } else if (kind === "form_extension") {
        const extName = `${cleanElem}.${prefix}Extension`;
        targetDir = path.join(roots.customRoot, pkg, model, "AxFormExtension");
        fileName = `${extName}.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\n<AxFormExtension xmlns:i="http://www.w3.org/2001/XMLSchema-instance" xmlns="Microsoft.Dynamics.AX.Metadata.V6">\n\t<Name>${xmlEsc(extName)}</Name>\n\t<ControlModifications />\n\t<Controls />\n\t<DataSourceModifications />\n\t<DataSourceReferences />\n\t<DataSources />\n\t<Parts />\n\t<PropertyModifications />\n</AxFormExtension>\n`;
    } else if (kind === "coc_class") {
        const clsName = `${cleanElem}_${prefix}_Extension`;
        const strFn = refType === "AxForm" ? "formStr" : refType === "AxClass" ? "classStr" : refType === "AxDataEntityView" ? "tableStr" : "tableStr";
        const mName = /^[A-Za-z][A-Za-z0-9_]*$/.test(methodName) ? methodName : "validateWrite";
        targetDir = path.join(roots.customRoot, pkg, model, "AxClass");
        fileName = `${clsName}.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\n<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\n\t<Name>${xmlEsc(clsName)}</Name>\n\t<SourceCode>\n\t\t<Declaration><![CDATA[\n/// <summary>\n/// Chain of Command extension for ${xmlEsc(cleanElem)}.\n/// </summary>\n[ExtensionOf(${strFn}(${xmlEsc(cleanElem)}))]\nfinal class ${xmlEsc(clsName)}\n{\n}\n]]></Declaration>\n\t\t<Methods>\n\t\t\t<Method>\n\t\t\t\t<Name>${xmlEsc(mName)}</Name>\n\t\t\t\t<Source><![CDATA[\n    public boolean ${xmlEsc(mName)}()\n    {\n        boolean ret = next ${xmlEsc(mName)}();\n\n        // TODO: Add ${xmlEsc(prefix)} extension logic here.\n\n        return ret;\n    }\n]]></Source>\n\t\t\t</Method>\n\t\t</Methods>\n\t</SourceCode>\n</AxClass>\n`;
    } else if (kind === "systest_class") {
        const clsName = `${prefix}${cleanElem}Test`;
        const useTestPkg = existsSync(path.join(roots.customRoot, testPkg, testModel));
        targetDir = path.join(roots.customRoot, useTestPkg ? testPkg : pkg, useTestPkg ? testModel : model, "AxClass");
        fileName = `${clsName}.xml`;
        xml = `<?xml version="1.0" encoding="utf-8"?>\n<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">\n\t<Name>${xmlEsc(clsName)}</Name>\n\t<SourceCode>\n\t\t<Declaration><![CDATA[\n/// <summary>\n/// SysTest unit tests for ${xmlEsc(cleanElem)} extensions.\n/// </summary>\n[SysTestTarget(tableStr(${xmlEsc(cleanElem)}), UtilElementType::Table)]\nfinal class ${xmlEsc(clsName)} extends SysTestCase\n{\n}\n]]></Declaration>\n\t\t<Methods>\n\t\t\t<Method>\n\t\t\t\t<Name>testExtensionBehavior</Name>\n\t\t\t\t<Source><![CDATA[\n    [SysTestMethod]\n    public void testExtensionBehavior()\n    {\n        // Arrange / Act / Assert\n        this.assertTrue(true, 'Replace with real assertions.');\n    }\n]]></Source>\n\t\t\t</Method>\n\t\t</Methods>\n\t</SourceCode>\n</AxClass>\n`;
    } else {
        return { ok: false, error: `Unsupported scaffold kind: ${kind}` };
    }

    await mkdir(targetDir, { recursive: true });
    const fullPath = path.join(targetDir, fileName);
    if (existsSync(fullPath)) {
        return { ok: false, error: `Element already exists: ${path.relative(workspaceRoot, fullPath)}` };
    }
    await writeFile(fullPath, xml, "utf8");
    return {
        ok: true,
        fileName,
        relativePath: path.relative(workspaceRoot, fullPath).replace(/\\/g, "/"),
        message: `Scaffolded ${fileName} in ${pkg}/${model}.`,
    };
}
