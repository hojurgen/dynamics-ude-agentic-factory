import { createHash, randomUUID } from "node:crypto";
import { mkdir, readFile, rename, unlink, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { CanvasError } from "@microsoft/copilot-sdk/extension";

const FORMAT_MARKER = "dynamics-ude-studio-state";
const SCHEMA_VERSION = 1;
const CANVAS_ID = "dynamics-ude-studio";

export function resolveCopilotHome() {
    const configured = process.env.COPILOT_HOME;
    if (configured && configured.trim().length > 0) {
        return configured;
    }
    return path.join(os.homedir(), ".copilot");
}

function getStateFilePath(workspaceRoot) {
    const normalized = path.resolve(workspaceRoot || process.cwd()).toLowerCase();
    const key = createHash("sha256").update(normalized).digest("hex").slice(0, 16);
    const dir = path.join(resolveCopilotHome(), "extension-data", CANVAS_ID);
    return { dir, filePath: path.join(dir, `workspace-${key}.json`) };
}

export function createDefaultState(workspaceRoot) {
    return {
        format: FORMAT_MARKER,
        version: SCHEMA_VERSION,
        workspaceRoot: path.resolve(workspaceRoot || process.cwd()),
        tab: "aot",
        viewMode: "model",
        aotFilter: "",
        selectedElementId: null,
        selectedNodeKey: "root",
        activeRefElement: null,
        autoFollowChat: true,
        refQuery: {
            element: "CustTable",
            type: "",
            mode: "Outline",
            methodName: "",
            filter: "",
        },
        labelFilter: "",
        lastValidation: {
            xpp: null,
            powerPlatform: null,
        },
        updatedAt: new Date().toISOString(),
    };
}

function validateStateShape(data) {
    if (!data || typeof data !== "object") {
        throw new CanvasError("CORRUPT_STATE", "Stored F&O Studio state is not an object.");
    }
    if (data.format !== FORMAT_MARKER || data.version !== SCHEMA_VERSION) {
        throw new CanvasError(
            "UNSUPPORTED_STATE_VERSION",
            `Unrecognized F&O Studio state format/version (${String(data.format)} v${String(data.version)}).`
        );
    }
    const validTabs = new Set(["cockpit", "aot", "ref", "skills", "labels", "data", "debug", "power_platform", "build"]);
    if (!validTabs.has(data.tab)) {
        throw new CanvasError("CORRUPT_STATE", `Invalid stored tab value: ${String(data.tab)}`);
    }
    return data;
}

export async function loadWorkspaceState(workspaceRoot) {
    const { filePath } = getStateFilePath(workspaceRoot);
    let raw;
    try {
        raw = await readFile(filePath, "utf8");
    } catch (err) {
        if (err?.code === "ENOENT") {
            return createDefaultState(workspaceRoot);
        }
        throw new CanvasError("STORAGE_READ_FAILED", `Failed to read F&O Studio state: ${err.message}`);
    }
    let parsed;
    try {
        parsed = JSON.parse(raw);
    } catch (err) {
        throw new CanvasError("CORRUPT_STATE", `F&O Studio state JSON is corrupt: ${err.message}`);
    }
    return validateStateShape(parsed);
}

export async function saveWorkspaceState(workspaceRoot, state) {
    const { dir, filePath } = getStateFilePath(workspaceRoot);
    const payload = validateStateShape({
        ...state,
        format: FORMAT_MARKER,
        version: SCHEMA_VERSION,
        workspaceRoot: path.resolve(workspaceRoot || process.cwd()),
        updatedAt: new Date().toISOString(),
    });

    const tmpPath = path.join(dir, `.tmp-${randomUUID()}.json`);
    try {
        await mkdir(dir, { recursive: true });
        await writeFile(tmpPath, JSON.stringify(payload, null, 2), "utf8");
        await rename(tmpPath, filePath);
        return payload;
    } catch (err) {
        try {
            await unlink(tmpPath);
        } catch {
            // Ignore cleanup failure
        }
        throw new CanvasError("STORAGE_WRITE_FAILED", `Failed to persist F&O Studio state: ${err.message}`);
    }
}
