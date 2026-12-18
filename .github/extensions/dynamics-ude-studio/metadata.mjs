import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import { existsSync } from "node:fs";
import { mkdir, open as openFile, readdir, readFile, rename, stat, unlink, writeFile } from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

const TYPE_META = {
    AxClass: { category: "Code", label: "Classes", icon: "cls" },
    AxMacroDictionary: { category: "Code", label: "Macros", icon: "mac" },
    AxTable: { category: "Data Model", label: "Tables", icon: "tbl" },
    AxTableExtension: { category: "Data Model", label: "Table Extensions", icon: "tblx" },
    AxTableCollection: { category: "Data Model", label: "Table Collections", icon: "tbl" },
    AxDataEntityView: { category: "Data Model", label: "Data Entities", icon: "ent" },
    AxDataEntityViewExtension: { category: "Data Model", label: "Data Entity Extensions", icon: "entx" },
    AxCompositeDataEntityView: { category: "Data Model", label: "Composite Data Entities", icon: "ent" },
    AxView: { category: "Data Model", label: "Views", icon: "view" },
    AxViewExtension: { category: "Data Model", label: "View Extensions", icon: "view" },
    AxMap: { category: "Data Model", label: "Maps", icon: "map" },
    AxMapExtension: { category: "Data Model", label: "Map Extensions", icon: "map" },
    AxQuery: { category: "Data Model", label: "Queries", icon: "qry" },
    AxQuerySimpleExtension: { category: "Data Model", label: "Query Extensions", icon: "qry" },
    AxEnum: { category: "Data Types", label: "Base Enums", icon: "enm" },
    AxEnumExtension: { category: "Data Types", label: "Base Enum Extensions", icon: "enmx" },
    AxEdt: { category: "Data Types", label: "Extended Data Types", icon: "edt" },
    AxEdtExtension: { category: "Data Types", label: "EDT Extensions", icon: "edtx" },
    AxForm: { category: "User Interface", label: "Forms", icon: "frm" },
    AxFormExtension: { category: "User Interface", label: "Form Extensions", icon: "frmx" },
    AxFormPart: { category: "User Interface", label: "Form Parts", icon: "frm" },
    AxInfoPart: { category: "User Interface", label: "Info Parts", icon: "frm" },
    AxMenu: { category: "User Interface", label: "Menus", icon: "mnu" },
    AxMenuExtension: { category: "User Interface", label: "Menu Extensions", icon: "mnu" },
    AxMenuItemDisplay: { category: "User Interface", label: "Display Menu Items", icon: "mnu" },
    AxMenuItemDisplayExtension: { category: "User Interface", label: "Display Menu Item Extensions", icon: "mnu" },
    AxMenuItemAction: { category: "User Interface", label: "Action Menu Items", icon: "mnu" },
    AxMenuItemActionExtension: { category: "User Interface", label: "Action Menu Item Extensions", icon: "mnu" },
    AxMenuItemOutput: { category: "User Interface", label: "Output Menu Items", icon: "mnu" },
    AxMenuItemOutputExtension: { category: "User Interface", label: "Output Menu Item Extensions", icon: "mnu" },
    AxTile: { category: "User Interface", label: "Tiles", icon: "kpi" },
    AxKPI: { category: "Analytics", label: "KPIs", icon: "kpi" },
    AxAggregateMeasurement: { category: "Analytics", label: "Aggregate Measurements", icon: "kpi" },
    AxAggregateDimension: { category: "Analytics", label: "Aggregate Dimensions", icon: "kpi" },
    AxAggregateDataEntity: { category: "Analytics", label: "Aggregate Data Entities", icon: "ent" },
    AxReport: { category: "Reports", label: "Reports", icon: "rpt" },
    AxLabelFile: { category: "Labels", label: "Label Files", icon: "lbl" },
    AxResource: { category: "Resources", label: "Resources", icon: "res" },
    AxRuleSet: { category: "Configuration", label: "Rule Sets", icon: "rul" },
    AxConfigurationKey: { category: "Configuration", label: "Configuration Keys", icon: "key" },
    AxConfigurationKeyGroup: { category: "Configuration", label: "Configuration Key Groups", icon: "key" },
    AxLicenseCode: { category: "Configuration", label: "License Codes", icon: "key" },
    AxService: { category: "Services", label: "Services", icon: "svc" },
    AxServiceGroup: { category: "Services", label: "Service Groups", icon: "svc" },
    AxSecurityPrivilege: { category: "Security", label: "Security Privileges", icon: "sec" },
    AxSecurityDuty: { category: "Security", label: "Security Duties", icon: "sec" },
    AxSecurityDutyExtension: { category: "Security", label: "Security Duty Extensions", icon: "sec" },
    AxSecurityRole: { category: "Security", label: "Security Roles", icon: "sec" },
    AxSecurityRoleExtension: { category: "Security", label: "Security Role Extensions", icon: "sec" },
    AxSecurityPolicy: { category: "Security", label: "Security Policies", icon: "sec" },
    AxWorkflowTemplate: { category: "Workflow", label: "Workflow Types", icon: "wf" },
    AxWorkflowApproval: { category: "Workflow", label: "Workflow Approvals", icon: "wf" },
    AxWorkflowTask: { category: "Workflow", label: "Workflow Tasks", icon: "wf" },
    AxWorkflowCategory: { category: "Workflow", label: "Workflow Categories", icon: "wf" },
    AxSkills: { category: "AI & Copilot", label: "Business Skills", icon: "skill" },
};

function friendlyTypeLabel(axType) {
    if (TYPE_META[axType]) return TYPE_META[axType].label;
    return String(axType || "")
        .replace(/^Ax/i, "")
        .replace(/([a-z])([A-Z])/g, "$1 $2")
        .trim();
}

function decodeXml(str) {
    if (!str) return "";
    return str
        .replace(/&lt;/g, "<")
        .replace(/&gt;/g, ">")
        .replace(/&quot;/g, '"')
        .replace(/&apos;/g, "'")
        .replace(/&amp;/g, "&");
}

function firstTag(xml, tagName) {
    const m = xml.match(new RegExp(`<${tagName}(?:\\s[^>]*)?>([\\s\\S]*?)<\\/${tagName}>`));
    return m ? decodeXml(m[1].trim()) : "";
}

function allBlocks(xml, tagName) {
    const out = [];
    const re = new RegExp(`<${tagName}(\\s[^>]*)?>([\\s\\S]*?)<\\/${tagName}>`, "g");
    let m;
    while ((m = re.exec(xml)) !== null) {
        out.push({ attrs: m[1] || "", inner: m[2] || "", full: m[0] });
    }
    return out;
}

function attrValue(attrs, name) {
    const m = attrs.match(new RegExp(`${name}="([^"]*)"`));
    return m ? decodeXml(m[1]) : "";
}

function stripCdata(raw) {
    const m = raw.match(/<!\[CDATA\[([\s\S]*?)\]\]>/);
    return m ? m[1] : decodeXml(raw);
}

async function readFactoryConfigPaths(workspaceRoot) {
    const out = { customMetadataPath: "", solutionsRoot: "" };
    const cfgPath = path.join(workspaceRoot, "factory.config.yaml");
    if (!existsSync(cfgPath)) return out;
    try {
        const raw = await readFile(cfgPath, "utf8");
        const mXpp = raw.match(/^\s*custom_metadata_path:\s*['"]?([^'"#\r\n]+?)['"]?\s*(?:#.*)?$/m);
        if (mXpp?.[1]?.trim()) out.customMetadataPath = mXpp[1].trim();
        const mPp = raw.match(/^\s*solutions_root:\s*['"]?([^'"#\r\n]+?)['"]?\s*(?:#.*)?$/m);
        if (mPp?.[1]?.trim()) out.solutionsRoot = mPp[1].trim();
    } catch {
        // fallback to defaults
    }
    return out;
}

export async function loadWorkspaceEnv(workspaceRoot) {
    const result = {
        D365_CUSTOM_METADATA: process.env.D365_CUSTOM_METADATA || "",
        D365_REF_METADATA: process.env.D365_REF_METADATA || "",
        D365_PACKAGE: process.env.D365_PACKAGE || "",
        D365_MODEL: process.env.D365_MODEL || "",
        D365_PREFIX: process.env.D365_PREFIX || "",
        D365_LABEL_FILE: process.env.D365_LABEL_FILE || "",
    };
    const envFile = path.join(workspaceRoot, ".env.local");
    if (existsSync(envFile)) {
        try {
            const raw = await readFile(envFile, "utf8");
            for (const line of raw.split(/\r?\n/)) {
                const trimmed = line.trim();
                if (!trimmed || trimmed.startsWith("#")) continue;
                const eq = trimmed.indexOf("=");
                if (eq <= 0) continue;
                const key = trimmed.slice(0, eq).trim();
                if (!(key in result)) continue;
                let val = trimmed.slice(eq + 1).trim();
                if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
                    val = val.slice(1, -1);
                }
                if (!result[key]) {
                    result[key] = val;
                }
            }
        } catch {
            // Fall back to workspace defaults
        }
    }
    if (!result.D365_CUSTOM_METADATA) {
        const cfgPaths = await readFactoryConfigPaths(workspaceRoot);
        const cfgCand = cfgPaths.customMetadataPath
            ? path.resolve(workspaceRoot, cfgPaths.customMetadataPath)
            : "";
        const candidate = (cfgCand && existsSync(cfgCand))
            ? cfgCand
            : path.join(workspaceRoot, "src", "xpp", "Metadata");
        if (existsSync(candidate)) {
            result.D365_CUSTOM_METADATA = candidate;
        }
    } else if (!path.isAbsolute(result.D365_CUSTOM_METADATA)) {
        result.D365_CUSTOM_METADATA = path.resolve(workspaceRoot, result.D365_CUSTOM_METADATA);
    }
    return result;
}

async function parseLabelFiles(customMetaRoot) {
    const labels = [];
    const lookup = new Map();
    if (!customMetaRoot || !existsSync(customMetaRoot)) {
        return { labels, lookup };
    }
    const pkgDirs = await readdir(customMetaRoot, { withFileTypes: true });
    for (const pkg of pkgDirs) {
        if (!pkg.isDirectory()) continue;
        const pkgPath = path.join(customMetaRoot, pkg.name);
        const subDirs = await readdir(pkgPath, { withFileTypes: true });
        for (const sub of subDirs) {
            if (!sub.isDirectory() || sub.name === "Descriptor" || sub.name === "bin" || sub.name === "XppMetadata") {
                continue;
            }
            const resRoot = path.join(pkgPath, sub.name, "AxLabelFile", "LabelResources");
            if (!existsSync(resRoot)) continue;
            const locales = await readdir(resRoot, { withFileTypes: true });
            for (const loc of locales) {
                if (!loc.isDirectory()) continue;
                const locPath = path.join(resRoot, loc.name);
                const files = await readdir(locPath, { withFileTypes: true });
                for (const f of files) {
                    if (!f.isFile() || !f.name.endsWith(".label.txt")) continue;
                    const filePath = path.join(locPath, f.name);
                    const fileId = f.name.split(".")[0];
                    const raw = (await readFile(filePath, "utf8")).replace(/^\uFEFF/, "");
                    const lines = raw.split(/\r?\n/);
                    let current = null;
                    for (const line of lines) {
                        if (/^\s*;/.test(line)) {
                            if (current) {
                                current.comment = line.replace(/^\s*;\s*/, "").trim();
                            }
                            continue;
                        }
                        const eq = line.indexOf("=");
                        if (eq > 0) {
                            const key = line.slice(0, eq).trim();
                            const text = line.slice(eq + 1).trim();
                            current = {
                                fileId,
                                locale: loc.name,
                                key,
                                token: `@${fileId}:${key}`,
                                text,
                                comment: "",
                                model: sub.name,
                                filePath,
                                usages: [],
                            };
                            labels.push(current);
                            lookup.set(current.token, text);
                        }
                    }
                }
            }
        }
    }
    return { labels, lookup };
}

function resolveLabel(val, lookup) {
    if (!val) return "";
    return lookup.get(val) || "";
}

function parseTableOrExtension(xml, type, lookup) {
    const fields = allBlocks(xml, "AxTableField").map((b) => {
        const label = firstTag(b.inner, "Label");
        const help = firstTag(b.inner, "HelpText");
        return {
            name: firstTag(b.inner, "Name"),
            fieldType: attrValue(b.attrs, "i:type").replace(/^AxTableField/, "") || "Field",
            edt: firstTag(b.inner, "ExtendedDataType"),
            enumType: firstTag(b.inner, "EnumType"),
            label,
            labelText: resolveLabel(label, lookup),
            helpText: help,
            helpResolved: resolveLabel(help, lookup),
            assetClassification: firstTag(b.inner, "AssetClassification"),
        };
    });

    const fieldGroups = allBlocks(xml, "AxTableFieldGroup").map((b) => {
        const label = firstTag(b.inner, "Label");
        return {
            name: firstTag(b.inner, "Name"),
            label,
            labelText: resolveLabel(label, lookup),
            fields: allBlocks(b.inner, "AxTableFieldGroupField").map((f) => firstTag(f.inner, "DataField")),
        };
    });

    const fieldGroupExtensions = allBlocks(xml, "AxTableFieldGroupExtension").map((b) => ({
        name: firstTag(b.inner, "Name"),
        fields: allBlocks(b.inner, "AxTableFieldGroupField").map((f) => ({
            dataField: firstTag(f.inner, "DataField"),
            positionType: firstTag(f.inner, "PositionType"),
            previousSibling: firstTag(f.inner, "PreviousSibling"),
        })),
    }));

    return {
        kind: type === "AxTableExtension" ? "table_extension" : "table",
        targetElement: type === "AxTableExtension" ? firstTag(xml, "Name").split(".")[0] : firstTag(xml, "Name"),
        fields,
        fieldGroups,
        fieldGroupExtensions,
    };
}

function parseFormExtension(xml) {
    const extControls = allBlocks(xml, "AxFormExtensionControl").map((b) => {
        const parent = firstTag(b.inner, "Parent");
        const positionType = firstTag(b.inner, "PositionType");
        const previousSibling = firstTag(b.inner, "PreviousSibling");
        const fcMatch = b.inner.match(/<FormControl(\s[^>]*)?>([\s\S]*?)<\/FormControl>/);
        const fcAttrs = fcMatch ? fcMatch[1] || "" : "";
        const fcInner = fcMatch ? fcMatch[2] || "" : "";
        const children = allBlocks(fcInner, "AxFormControl").map((c) => ({
            name: firstTag(c.inner, "Name"),
            type: firstTag(c.inner, "Type") || attrValue(c.attrs, "i:type").replace(/^AxForm|Control$/g, ""),
            dataSource: firstTag(c.inner, "DataSource"),
            dataField: firstTag(c.inner, "DataField"),
        }));
        const fcWithoutChildren = fcInner.replace(/<Controls>[\s\S]*?<\/Controls>/g, "");
        return {
            extensionControlName: firstTag(b.inner, "Name"),
            parent,
            positionType,
            previousSibling,
            control: {
                name: firstTag(fcWithoutChildren, "Name"),
                type: firstTag(fcWithoutChildren, "Type") || attrValue(fcAttrs, "i:type").replace(/^AxForm|Control$/g, ""),
                dataSource: firstTag(fcWithoutChildren, "DataSource"),
                dataField: firstTag(fcWithoutChildren, "DataField"),
                dataGroup: firstTag(fcWithoutChildren, "DataGroup"),
                children,
            },
        };
    });

    return {
        kind: "form_extension",
        targetElement: firstTag(xml, "Name").split(".")[0],
        controls: extControls,
    };
}

function parseDataEntityExtension(xml) {
    const entityName = firstTag(xml, "Name").split(".")[0];
    const fields = allBlocks(xml, "AxDataEntityViewField").map((b) => ({
        name: firstTag(b.inner, "Name"),
        mappingType: attrValue(b.attrs, "i:type").replace(/^AxDataEntityView/, "") || "MappedField",
        dataSource: firstTag(b.inner, "DataSource"),
        dataField: firstTag(b.inner, "DataField"),
    }));
    return {
        kind: "data_entity_extension",
        targetElement: entityName,
        virtualTableLogicalName: `mserp_${entityName.toLowerCase()}`,
        fields,
    };
}

function parseEnum(xml, lookup) {
    const label = firstTag(xml, "Label");
    const help = firstTag(xml, "Help");
    let nextVal = 0;
    const values = allBlocks(xml, "AxEnumValue").map((b) => {
        const explicit = firstTag(b.inner, "Value");
        const val = explicit !== "" ? Number(explicit) : nextVal;
        nextVal = val + 1;
        const vLabel = firstTag(b.inner, "Label");
        return {
            name: firstTag(b.inner, "Name"),
            value: val,
            label: vLabel,
            labelText: resolveLabel(vLabel, lookup),
        };
    });
    return {
        kind: "enum",
        label,
        labelText: resolveLabel(label, lookup),
        help,
        helpResolved: resolveLabel(help, lookup),
        isExtensible: firstTag(xml, "IsExtensible") === "true",
        values,
    };
}

function parseEdt(xml, lookup) {
    const label = firstTag(xml, "Label");
    const help = firstTag(xml, "HelpText");
    return {
        kind: "edt",
        edtType: attrValue(xml.match(/<AxEdt(\s[^>]*)?>/)?.[1] || "", "i:type").replace(/^AxEdt/, "") || "Edt",
        extends: firstTag(xml, "Extends"),
        enumType: firstTag(xml, "EnumType"),
        stringSize: firstTag(xml, "StringSize"),
        label,
        labelText: resolveLabel(label, lookup),
        helpText: help,
        helpResolved: resolveLabel(help, lookup),
    };
}

function parseClass(xml) {
    const declMatch = xml.match(/<Declaration>([\s\S]*?)<\/Declaration>/);
    const declaration = declMatch ? stripCdata(declMatch[1]).trim() : "";
    const extMatch = declaration.match(/\[ExtensionOf\(([^)]+)\)\]/i);
    const isSysTest = /extends\s+SysTestCase\b/i.test(declaration);
    const methods = allBlocks(xml, "Method").map((b) => {
        const name = firstTag(b.inner, "Name");
        const srcMatch = b.inner.match(/<Source>([\s\S]*?)<\/Source>/);
        const source = srcMatch ? stripCdata(srcMatch[1]).trim() : "";
        const sigLine = source
            .split(/\r?\n/)
            .map((l) => l.trim())
            .find((l) => l && !l.startsWith("///") && !l.startsWith("//") && !l.startsWith("[")) || name;
        return {
            name,
            signature: sigLine,
            isTestMethod: /\[SysTestMethod/i.test(source),
            callsNext: /\bnext\s+[A-Za-z0-9_]+\s*\(/i.test(source),
            source,
        };
    });

    return {
        kind: "class",
        extensionOf: extMatch ? extMatch[1].trim() : "",
        isSysTest,
        declaration,
        methods,
    };
}

export async function scanCustomAot(workspaceRoot) {
    const env = await loadWorkspaceEnv(workspaceRoot);
    const root = env.D365_CUSTOM_METADATA;
    const { labels, lookup } = await parseLabelFiles(root);
    const models = [];
    const elements = [];

    if (!root || !existsSync(root)) {
        return { env, models, elements, labels };
    }

    const pkgEntries = await readdir(root, { withFileTypes: true });
    for (const pkg of pkgEntries) {
        if (!pkg.isDirectory()) continue;
        const pkgPath = path.join(root, pkg.name);
        const descDir = path.join(pkgPath, "Descriptor");
        const descriptors = new Map();
        if (existsSync(descDir)) {
            const descFiles = await readdir(descDir, { withFileTypes: true });
            for (const df of descFiles) {
                if (!df.isFile() || !df.name.endsWith(".xml")) continue;
                const dXml = await readFile(path.join(descDir, df.name), "utf8");
                const modelName = firstTag(dXml, "Name") || df.name.replace(/\.xml$/i, "");
                const refs = [];
                const refBlock = dXml.match(/<ModuleReferences[^>]*>([\s\S]*?)<\/ModuleReferences>/);
                if (refBlock) {
                    for (const m of refBlock[1].matchAll(/<[^:>]+:string>([^<]+)<\/[^:>]+:string>/g)) {
                        refs.push(m[1].trim());
                    }
                }
                descriptors.set(modelName, {
                    packageName: pkg.name,
                    modelName,
                    displayName: firstTag(dXml, "DisplayName") || modelName,
                    publisher: firstTag(dXml, "Publisher"),
                    layer: firstTag(dXml, "Layer"),
                    customization: firstTag(dXml, "Customization"),
                    version: [
                        firstTag(dXml, "VersionMajor") || "1",
                        firstTag(dXml, "VersionMinor") || "0",
                        firstTag(dXml, "VersionBuild") || "0",
                        firstTag(dXml, "VersionRevision") || "0",
                    ].join("."),
                    moduleReferences: refs,
                    descriptorPath: path.join(descDir, df.name),
                });
            }
        }

        const subDirs = await readdir(pkgPath, { withFileTypes: true });
        for (const sub of subDirs) {
            if (!sub.isDirectory() || ["Descriptor", "bin", "XppMetadata", "Resources"].includes(sub.name)) {
                continue;
            }
            const modelInfo = descriptors.get(sub.name) || {
                packageName: pkg.name,
                modelName: sub.name,
                displayName: sub.name,
                publisher: "",
                layer: "",
                customization: "",
                version: "",
                moduleReferences: [],
                descriptorPath: "",
            };
            const modelPath = path.join(pkgPath, sub.name);
            const typeDirs = await readdir(modelPath, { withFileTypes: true });
            let elementCount = 0;

            for (const td of typeDirs) {
                if (!td.isDirectory() || !td.name.startsWith("Ax")) continue;
                const axType = td.name;
                const typePath = path.join(modelPath, axType);
                const files = await readdir(typePath, { withFileTypes: true });

                // Special folder-container handling for AxSkills (<Model>/AxSkills/<SkillElement>/SKILL.md)
                if (axType === "AxSkills") {
                    for (const sd of files) {
                        if (!sd.isDirectory()) continue;
                        const skillDir = path.join(typePath, sd.name);
                        const mdPath = path.join(skillDir, "SKILL.md");
                        if (!existsSync(mdPath)) continue;
                        const md = await readFile(mdPath, "utf8");
                        const st = await stat(mdPath);
                        let skillName = sd.name.replace(/Skill$/i, "").replace(/([a-z])([A-Z])/g, "$1-$2").toLowerCase();
                        let description = "";
                        const metaPath = path.join(skillDir, "skill.meta.json");
                        if (existsSync(metaPath)) {
                            try {
                                const mJson = JSON.parse(await readFile(metaPath, "utf8"));
                                if (mJson.name) skillName = String(mJson.name);
                                if (mJson.description) description = String(mJson.description);
                            } catch { /* ignore */ }
                        }
                        const resources = [];
                        for (const rf of await readdir(skillDir, { withFileTypes: true })) {
                            if (rf.name === "SKILL.md" || rf.name === "skill.meta.json") continue;
                            resources.push(rf.isDirectory() ? `${rf.name}/` : rf.name);
                        }
                        const id = `${sub.name}/AxSkills/${sd.name}`;
                        elements.push({
                            id,
                            name: sd.name,
                            axType: "AxSkills",
                            typeLabel: TYPE_META.AxSkills.label,
                            category: TYPE_META.AxSkills.category,
                            icon: TYPE_META.AxSkills.icon,
                            packageName: pkg.name,
                            modelName: sub.name,
                            relativePath: path.relative(workspaceRoot, mdPath).replace(/\\/g, "/"),
                            filePath: mdPath,
                            sizeBytes: st.size,
                            lineCount: md.split(/\r?\n/).length,
                            parsed: {
                                kind: "skill",
                                skillName,
                                description,
                                markdown: md,
                                resources,
                            },
                            rawXml: md,
                        });
                        elementCount++;
                    }
                    continue;
                }

                for (const f of files) {
                    if (!f.isFile() || !f.name.endsWith(".xml")) continue;
                    const filePath = path.join(typePath, f.name);
                    const xml = await readFile(filePath, "utf8");
                    const st = await stat(filePath);
                    const name = firstTag(xml, "Name") || f.name.replace(/\.xml$/i, "");
                    const id = `${sub.name}/${axType}/${name}`;

                    // Track label usages across custom XML
                    for (const lbl of labels) {
                        if (xml.includes(lbl.token)) {
                            lbl.usages.push({ id, name, axType, model: sub.name });
                        }
                    }

                    let parsed;
                    if (axType === "AxTable" || axType === "AxTableExtension") {
                        parsed = parseTableOrExtension(xml, axType, lookup);
                    } else if (axType === "AxFormExtension") {
                        parsed = parseFormExtension(xml);
                    } else if (axType === "AxDataEntityViewExtension") {
                        parsed = parseDataEntityExtension(xml);
                    } else if (axType === "AxEnum") {
                        parsed = parseEnum(xml, lookup);
                    } else if (axType === "AxEdt") {
                        parsed = parseEdt(xml, lookup);
                    } else if (axType === "AxClass") {
                        parsed = parseClass(xml);
                    } else {
                        parsed = { kind: "generic", labelFileId: firstTag(xml, "LabelFileId") };
                    }

                    const tmeta = TYPE_META[axType] || { category: "Other", label: axType, icon: "xml" };
                    elements.push({
                        id,
                        name,
                        axType,
                        typeLabel: tmeta.label,
                        category: tmeta.category,
                        icon: tmeta.icon,
                        packageName: pkg.name,
                        modelName: sub.name,
                        relativePath: path.relative(workspaceRoot, filePath).replace(/\\/g, "/"),
                        filePath,
                        sizeBytes: st.size,
                        lineCount: xml.split(/\r?\n/).length,
                        parsed,
                        rawXml: xml,
                    });
                    elementCount++;
                }
            }
            models.push({ ...modelInfo, elementCount });
        }
    }

    elements.sort((a, b) => a.modelName.localeCompare(b.modelName) || a.axType.localeCompare(b.axType) || a.name.localeCompare(b.name));
    models.sort((a, b) => a.modelName.localeCompare(b.modelName));

    // Git-aware Project / Story grouping (replaces brittle .rnrproj XML grouping!)
    let gitBranch = "main";
    const activeFiles = new Set();
    const storyByPath = new Map();
    try {
        const [brOut, stOut, logOut] = await Promise.all([
            execFileAsync("git", ["rev-parse", "--abbrev-ref", "HEAD"], { cwd: workspaceRoot, timeout: 4000, windowsHide: true }).catch(() => ({ stdout: "main" })),
            execFileAsync("git", ["status", "--porcelain"], { cwd: workspaceRoot, timeout: 4000, windowsHide: true }).catch(() => ({ stdout: "" })),
            execFileAsync("git", ["log", "--format=COMMIT:%s", "--name-only", "-n", "60", "--", "src/xpp/Metadata"], { cwd: workspaceRoot, timeout: 5000, windowsHide: true }).catch(() => ({ stdout: "" })),
        ]);
        gitBranch = (brOut.stdout || "main").trim();
        for (const line of (stOut.stdout || "").split(/\r?\n/)) {
            if (line.length > 3) activeFiles.add(line.slice(3).trim().replace(/\\/g, "/").toLowerCase());
        }
        let curStories = [];
        for (const line of (logOut.stdout || "").split(/\r?\n/)) {
            if (line.startsWith("COMMIT:")) {
                curStories = [...new Set([...line.matchAll(/\bUS-\d{4,}\b/gi)].map((m) => m[0].toUpperCase()))];
            } else if (line.trim() && curStories.length) {
                const norm = line.trim().replace(/\\/g, "/").toLowerCase();
                if (!storyByPath.has(norm)) storyByPath.set(norm, new Set());
                for (const s of curStories) storyByPath.get(norm).add(s);
            }
        }
    } catch {
        // non-git workspace fallback
    }
    for (const el of elements) {
        const norm = el.relativePath.toLowerCase();
        el.inActiveBranch = activeFiles.has(norm);
        el.storyIds = storyByPath.has(norm) ? Array.from(storyByPath.get(norm)).sort() : [];
    }

    return { env, models, elements, labels, gitBranch };
}

function shortConnectorName(raw) {
    const s = String(raw || "").trim();
    if (!s) return "";
    const tail = s.split("/").pop() || s;
    return tail.replace(/^shared_/i, "");
}

function orderActionsByRunAfter(actionsObj) {
    const entries = Object.entries(actionsObj || {});
    const byName = new Map(entries);
    const visited = new Set();
    const visiting = new Set();
    const ordered = [];

    function visit(name) {
        if (visited.has(name) || visiting.has(name)) return;
        const def = byName.get(name);
        if (!def) return;
        visiting.add(name);
        const deps = Object.keys(def.runAfter || {});
        for (const d of deps) {
            if (byName.has(d)) visit(d);
        }
        visiting.delete(name);
        visited.add(name);
        ordered.push([name, def]);
    }
    for (const [name] of entries) visit(name);
    return ordered;
}

export function parseFlowDefinitionJson(rawJsonOrObj) {
    let parsed = rawJsonOrObj;
    if (typeof rawJsonOrObj === "string") {
        try {
            parsed = JSON.parse(rawJsonOrObj);
        } catch (err) {
            return {
                parseError: err.message,
                flowKind: "Cloud",
                triggers: [],
                actions: [],
                connectionReferences: [],
                envVarRefs: [],
                hygieneIssues: ["Invalid flow JSON: " + err.message],
            };
        }
    }
    const props = parsed?.properties || parsed || {};
    const def = props.definition || parsed?.definition || {};
    const rawConnRefs = props.connectionReferences || {};

    const connectionReferences = Object.entries(rawConnRefs).map(([key, ref]) => {
        const apiName = ref?.api?.name || "";
        const logicalName = ref?.connection?.connectionReferenceLogicalName || "";
        return {
            key,
            logicalName,
            apiName,
            connector: shortConnectorName(apiName || key),
            runtimeSource: ref?.runtimeSource || "",
            hasLogicalName: Boolean(logicalName),
        };
    });

    const triggersObj = def.triggers || {};
    const triggers = Object.entries(triggersObj).map(([name, t]) => {
        const host = t?.inputs?.host || {};
        const connName = host.connectionName || host.connectionReferenceName || "";
        const opId = host.operationId || "";
        const entityName = t?.inputs?.parameters?.["subscriptionRequest/entityname"] || t?.inputs?.parameters?.entityName || "";
        return {
            name,
            type: t?.type || "Unknown",
            kind: t?.kind || "",
            connector: shortConnectorName(connName || t?.type || ""),
            operationId: opId,
            entityName,
        };
    });

    const actions = orderActionsByRunAfter(def.actions || {}).map(([name, a]) => {
        const host = a?.inputs?.host || {};
        const connName = host.connectionName || host.connectionReferenceName || "";
        const opId = host.operationId || "";
        const runAfter = Object.keys(a?.runAfter || {});
        const type = a?.type || "Unknown";
        const isBranch = ["If", "Switch", "Scope", "Foreach", "Until"].includes(type);
        const childCount =
            Object.keys(a?.actions || {}).length +
            Object.keys(a?.else?.actions || {}).length +
            Object.values(a?.cases || {}).reduce((acc, c) => acc + Object.keys(c?.actions || {}).length, 0);
        return {
            name,
            type,
            kind: a?.kind || "",
            connector: shortConnectorName(connName || type),
            operationId: opId,
            runAfter,
            isBranch,
            childCount,
        };
    });

    // Detect Copilot Studio Agent Flow vs standard Cloud Flow
    const isAgentFlow =
        triggers.some(
            (t) =>
                String(t.kind).toLowerCase() === "skills" ||
                String(t.kind).toLowerCase() === "agent" ||
                String(t.connector).toLowerCase().includes("powervirtualagents") ||
                String(t.connector).toLowerCase().includes("copilotstudio") ||
                String(t.name).toLowerCase().includes("when_an_agent_calls")
        ) ||
        actions.some(
            (a) =>
                String(a.kind).toLowerCase() === "skills" ||
                String(a.connector).toLowerCase().includes("powervirtualagents") ||
                String(a.connector).toLowerCase().includes("copilotstudio")
        );

    const rawText = typeof rawJsonOrObj === "string" ? rawJsonOrObj : JSON.stringify(parsed || {});
    const envVarRefs = [...new Set([...rawText.matchAll(/@?parameters\(\s*['"][^'"]*\(([a-z0-9_]+)\)['"]\s*\)/gi)].map((m) => m[1]))];

    const hygieneIssues = [];
    for (const cr of connectionReferences) {
        if (!cr.hasLogicalName) {
            hygieneIssues.push(`Connection '${cr.key}' is missing connectionReferenceLogicalName (not portable across environments).`);
        }
    }
    if (/https:\/\/[a-z0-9-]+\.crm\d*\.dynamics\.com/i.test(rawText)) {
        hygieneIssues.push("Hardcoded Dataverse environment URL detected in flow JSON; use an Environment Variable or Connection Reference.");
    }
    if (!triggers.length && !actions.length) {
        hygieneIssues.push("Flow definition contains no triggers or actions.");
    }

    return {
        parseError: "",
        flowKind: isAgentFlow ? "Agent" : "Cloud",
        triggers,
        actions,
        connectionReferences,
        envVarRefs,
        hygieneIssues,
    };
}

export async function scanPowerPlatformSolutions(workspaceRoot) {
    const cfgPaths = await readFactoryConfigPaths(workspaceRoot);
    const solRoot = cfgPaths.solutionsRoot
        ? path.resolve(workspaceRoot, cfgPaths.solutionsRoot)
        : path.join(workspaceRoot, "src", "power-platform", "solutions");
    const solutions = [];
    if (!existsSync(solRoot)) {
        return { solutions };
    }
    const entries = await readdir(solRoot, { withFileTypes: true });
    for (const entry of entries) {
        if (!entry.isDirectory()) continue;
        // Support both canonical <Sol>/src/Other/Solution.xml and brownfield <Sol>/Other/Solution.xml
        const srcSub = path.join(solRoot, entry.name, "src");
        const directSub = path.join(solRoot, entry.name);
        const srcDir = existsSync(path.join(srcSub, "Other", "Solution.xml")) ? srcSub : directSub;
        const solXmlPath = path.join(srcDir, "Other", "Solution.xml");
        if (!existsSync(solXmlPath)) continue;

        const solXml = await readFile(solXmlPath, "utf8");
        const uniqueName = firstTag(solXml, "UniqueName") || entry.name;
        const version = firstTag(solXml, "Version") || "1.0.0.0";
        const pubBlock = solXml.match(/<Publisher>([\s\S]*?)<\/Publisher>/)?.[1] || "";
        const publisher = firstTag(pubBlock, "UniqueName");
        const prefix = firstTag(pubBlock, "CustomizationPrefix");
        const optPrefix = firstTag(pubBlock, "CustomizationOptionValuePrefix");

        // <RootComponent type="29" id="{...}" /> workflow IDs declared in Solution.xml
        const rootFlowIds = new Set();
        for (const m of solXml.matchAll(/<RootComponent\s+([^>]+?)\/?>/gi)) {
            if (attrValue(m[1], "type") === "29") {
                const rid = attrValue(m[1], "id").replace(/[{}]/g, "").toLowerCase();
                if (rid) rootFlowIds.add(rid);
            }
        }

        // Entities
        const entities = [];
        const entRoot = path.join(srcDir, "Entities");
        if (existsSync(entRoot)) {
            const entDirs = await readdir(entRoot, { withFileTypes: true });
            for (const ed of entDirs) {
                if (!ed.isDirectory()) continue;
                const ePath = path.join(entRoot, ed.name, "Entity.xml");
                if (!existsSync(ePath)) continue;
                const eXml = await readFile(ePath, "utf8");
                const nameMatch = eXml.match(/<Name[^>]*LocalizedName="([^"]*)"[^>]*>([^<]+)<\/Name>/);
                const displayName = nameMatch ? decodeXml(nameMatch[1]) : ed.name;
                const logicalName = (nameMatch ? nameMatch[2] : ed.name).toLowerCase();
                const isVirtual = logicalName.startsWith("mserp_");
                const attributes = allBlocks(eXml, "attribute")
                    .map((b) => {
                        const phys = attrValue(b.attrs, "PhysicalName");
                        const type = firstTag(b.inner, "Type");
                        const req = firstTag(b.inner, "RequiredLevel");
                        const dnMatch = b.inner.match(/<displayname[^>]*description="([^"]*)"/);
                        return {
                            physicalName: phys,
                            logicalName: phys.toLowerCase(),
                            displayName: dnMatch ? decodeXml(dnMatch[1]) : phys,
                            type,
                            required: req === "required",
                            isCustom: phys.toLowerCase().startsWith(`${prefix.toLowerCase()}_`) || phys.toLowerCase().includes("tkx"),
                        };
                    })
                    .filter((a) => a.isCustom);

                // Parse SavedQueries (views with FetchXML & columns) and Main Forms (tabs/sections/fields)
                const viewsDir = path.join(entRoot, ed.name, "SavedQueries");
                const formsDir = path.join(entRoot, ed.name, "FormXml", "main");
                const views = [];
                const virtualColumns = [];
                if (existsSync(viewsDir)) {
                    for (const vf of (await readdir(viewsDir)).filter((x) => x.endsWith(".xml"))) {
                        const vXml = await readFile(path.join(viewsDir, vf), "utf8");
                        const vName = vXml.match(/<LocalizedName[^>]*description="([^"]*)"/)?.[1] || vf.replace(/\.xml$/i, "");
                        const isDef = firstTag(vXml, "isdefault") === "1";
                        const qType = firstTag(vXml, "querytype");
                        const fetchMatch = vXml.match(/<fetchxml>([\s\S]*?)<\/fetchxml>/i);
                        const fetchXml = fetchMatch ? fetchMatch[1].trim() : "";
                        const cols = [];
                        for (const m of vXml.matchAll(/<cell\s+[^>]*name="([^"]+)"/g)) {
                            if (!cols.includes(m[1])) cols.push(m[1]);
                        }
                        if (isVirtual) {
                            for (const m of vXml.matchAll(/<attribute\s+name="([^"]+)"/g)) {
                                if (!virtualColumns.includes(m[1])) virtualColumns.push(m[1]);
                            }
                        }
                        if (qType === "0" || isDef) {
                            views.push({ name: decodeXml(vName), isDefault: isDef, columns: cols, fetchXml });
                        }
                    }
                }
                const forms = [];
                if (existsSync(formsDir)) {
                    for (const ff of (await readdir(formsDir)).filter((x) => x.endsWith(".xml"))) {
                        const fXml = await readFile(path.join(formsDir, ff), "utf8");
                        const fName = fXml.match(/<LocalizedName[^>]*description="([^"]*)"/)?.[1] || "Information";
                        const fields = [];
                        for (const cell of allBlocks(fXml, "cell")) {
                            const lbl = cell.inner.match(/<label[^>]*description="([^"]*)"/)?.[1] || "";
                            const ctrl = cell.inner.match(/<control\s+([^>]+)>/);
                            if (ctrl) {
                                const df = attrValue(ctrl[1], "datafieldname");
                                if (df) fields.push({ label: decodeXml(lbl || df), dataField: df });
                            }
                        }
                        forms.push({ name: decodeXml(fName), fields });
                    }
                }

                entities.push({
                    folderName: ed.name,
                    logicalName,
                    displayName,
                    isVirtual,
                    attributes,
                    virtualColumns,
                    views,
                    forms,
                    viewCount: views.length,
                    formCount: forms.length,
                    relativePath: path.relative(workspaceRoot, ePath).replace(/\\/g, "/"),
                });
            }
        }

        // Model-Driven Apps + SiteMaps
        const apps = [];
        const appRoot = path.join(srcDir, "AppModules");
        if (existsSync(appRoot)) {
            for (const ad of await readdir(appRoot, { withFileTypes: true })) {
                if (!ad.isDirectory()) continue;
                const aPath = path.join(appRoot, ad.name, "AppModule.xml");
                if (!existsSync(aPath)) continue;
                const aXml = await readFile(aPath, "utf8");
                const locName = aXml.match(/<LocalizedName[^>]*description="([^"]*)"/)?.[1] || ad.name;
                const desc = aXml.match(/<Description[^>]*description="([^"]*)"/)?.[1] || "";
                const compEntities = [];
                for (const m of aXml.matchAll(/<AppModuleComponent[^>]*type="1"[^>]*schemaName="([^"]+)"/g)) {
                    compEntities.push(m[1]);
                }
                apps.push({
                    uniqueName: firstTag(aXml, "UniqueName") || ad.name,
                    displayName: decodeXml(locName),
                    description: decodeXml(desc),
                    entities: compEntities,
                    relativePath: path.relative(workspaceRoot, aPath).replace(/\\/g, "/"),
                });
            }
        }

        // SiteMap navigation groups
        const siteMapGroups = [];
        const smRoot = path.join(srcDir, "AppModuleSiteMaps");
        if (existsSync(smRoot)) {
            for (const sd of await readdir(smRoot, { withFileTypes: true })) {
                if (!sd.isDirectory()) continue;
                const sPath = path.join(smRoot, sd.name, "AppModuleSiteMap.xml");
                if (!existsSync(sPath)) continue;
                const sXml = await readFile(sPath, "utf8");
                for (const g of allBlocks(sXml, "Group")) {
                    const title = attrValue(g.attrs, "Title") || g.inner.match(/<Title[^>]*Title="([^"]*)"/)?.[1] || attrValue(g.attrs, "Id");
                    const subAreas = [];
                    for (const sa of g.inner.matchAll(/<SubArea\s([^>]+)>/g)) {
                        subAreas.push({
                            entity: attrValue(sa[1], "Entity"),
                            title: attrValue(sa[1], "Title") || attrValue(sa[1], "Entity"),
                        });
                    }
                    siteMapGroups.push({ title, subAreas });
                }
            }
        }

        // Security Roles
        const roles = [];
        const roleRoot = path.join(srcDir, "Roles");
        if (existsSync(roleRoot)) {
            for (const rf of await readdir(roleRoot, { withFileTypes: true })) {
                if (!rf.isFile() || !rf.name.endsWith(".xml")) continue;
                const rPath = path.join(roleRoot, rf.name);
                const rXml = await readFile(rPath, "utf8");
                const roleName = rXml.match(/<Role[^>]*name="([^"]*)"/)?.[1] || rf.name.replace(/\.xml$/i, "");
                const privileges = [];
                for (const pm of rXml.matchAll(/<RolePrivilege\s+name="([^"]+)"\s+level="([^"]+)"/g)) {
                    privileges.push({ name: pm[1], level: pm[2] });
                }
                roles.push({
                    name: decodeXml(roleName),
                    privileges,
                    relativePath: path.relative(workspaceRoot, rPath).replace(/\\/g, "/"),
                });
            }
        }

        // Environment Variables
        const envVars = [];
        const evRoot = path.join(srcDir, "environmentvariabledefinitions");
        if (existsSync(evRoot)) {
            for (const evd of await readdir(evRoot, { withFileTypes: true })) {
                if (!evd.isDirectory()) continue;
                const evPath = path.join(evRoot, evd.name, "environmentvariabledefinition.xml");
                if (!existsSync(evPath)) continue;
                const evXml = await readFile(evPath, "utf8");
                const dn = evXml.match(/<displayname[^>]*default="([^"]*)"/)?.[1] || evd.name;
                envVars.push({
                    schemaName: evd.name,
                    displayName: decodeXml(dn),
                    defaultValue: firstTag(evXml, "defaultvalue"),
                    relativePath: path.relative(workspaceRoot, evPath).replace(/\\/g, "/"),
                });
            }
        }

        // Connection References (src/connectionreferences/)
        const connectionReferences = [];
        const crRoot = path.join(srcDir, "connectionreferences");
        if (existsSync(crRoot)) {
            for (const crd of await readdir(crRoot, { withFileTypes: true })) {
                if (!crd.isDirectory()) continue;
                const crPath = path.join(crRoot, crd.name, "connectionreference.xml");
                if (!existsSync(crPath)) continue;
                const crXml = await readFile(crPath, "utf8");
                const logicalName = attrValue(crXml.match(/<connectionreference\s+([^>]+)>/i)?.[1] || "", "connectionreferencelogicalname") || crd.name;
                const displayName = firstTag(crXml, "connectionreferencedisplayname") || logicalName;
                const connectorId = firstTag(crXml, "connectorid");
                const stateCode = firstTag(crXml, "statecode");
                connectionReferences.push({
                    logicalName,
                    displayName: decodeXml(displayName),
                    connectorId,
                    connector: shortConnectorName(connectorId),
                    state: stateCode === "0" ? "Active" : stateCode || "Active",
                    relativePath: path.relative(workspaceRoot, crPath).replace(/\\/g, "/"),
                });
            }
        }
        const knownConnRefSet = new Set(connectionReferences.map((c) => c.logicalName.toLowerCase()));

        // Workflows / Flows (src/Workflows/*.json for Cloud/Agent/Desktop flows; *.xaml for Classic/BPF, excluding Business Rules category=2)
        const flows = [];
        const wfRoot = path.join(srcDir, "Workflows");
        if (existsSync(wfRoot)) {
            const wfFiles = (await readdir(wfRoot, { withFileTypes: true })).filter((d) => d.isFile());
            const CATEGORY_MAP = { 0: "Classic", 4: "BPF", 5: "Cloud", 6: "Desktop" };

            for (const wf of wfFiles) {
                const lower = wf.name.toLowerCase();
                if (!lower.endsWith(".json") && !lower.endsWith(".xaml")) continue;
                const fullPath = path.join(wfRoot, wf.name);
                const metaPath = `${fullPath}.data.xml`;
                let metaXml = "";
                if (existsSync(metaPath)) {
                    metaXml = await readFile(metaPath, "utf8");
                }
                const wfTagAttrs = metaXml.match(/<Workflow\s+([^>]+)>/i)?.[1] || "";
                const categoryNum = Number(firstTag(metaXml, "Category") || (lower.endsWith(".json") ? "5" : "0"));
                // Exclude Business Rules (category = 2) and Classic Dialogs (category = 1) per Q1
                if (categoryNum === 2 || categoryNum === 1) continue;

                const guidFromFile = wf.name.match(/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.(json|xaml)$/i)?.[1]?.toLowerCase() || "";
                const workflowId = (attrValue(wfTagAttrs, "WorkflowId").replace(/[{}]/g, "").toLowerCase() || guidFromFile);
                const baseName = wf.name
                    .replace(/-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(json|xaml)$/i, "")
                    .replace(/\.(json|xaml)$/i, "");
                const displayName = decodeXml(attrValue(wfTagAttrs, "Name") || firstTag(metaXml, "Name") || baseName);
                const stateRaw = firstTag(metaXml, "StateCode");
                const state = stateRaw === "1" ? "Activated" : stateRaw === "0" ? "Draft" : "Unknown";
                const description = decodeXml(firstTag(metaXml, "Description"));
                const inSolutionXml = workflowId ? rootFlowIds.has(workflowId) : false;

                if (lower.endsWith(".json")) {
                    const rawJson = await readFile(fullPath, "utf8");
                    const parsed = parseFlowDefinitionJson(rawJson);
                    const flowKind = categoryNum === 6 ? "Desktop" : parsed.flowKind;
                    const unmappedConnectionRefs = parsed.connectionReferences
                        .filter((c) => c.hasLogicalName && !knownConnRefSet.has(c.logicalName.toLowerCase()))
                        .map((c) => c.logicalName);
                    const hygieneIssues = [...parsed.hygieneIssues];
                    for (const u of unmappedConnectionRefs) {
                        hygieneIssues.push(`Connection Reference '${u}' is not declared under src/connectionreferences/.`);
                    }
                    if (workflowId && rootFlowIds.size > 0 && !inSolutionXml) {
                        hygieneIssues.push("Flow GUID is not registered as <RootComponent type=\"29\"> in Solution.xml.");
                    }
                    flows.push({
                        workflowId,
                        name: displayName,
                        fileName: wf.name,
                        category: categoryNum,
                        flowKind,
                        isSecondary: categoryNum !== 5,
                        state,
                        description,
                        inSolutionXml,
                        triggers: parsed.triggers,
                        actions: parsed.actions,
                        connectionReferences: parsed.connectionReferences,
                        unmappedConnectionRefs,
                        envVarRefs: parsed.envVarRefs,
                        hygieneIssues,
                        relativePath: path.relative(workspaceRoot, fullPath).replace(/\\/g, "/"),
                    });
                } else {
                    const flowKind = CATEGORY_MAP[categoryNum] || "Classic";
                    flows.push({
                        workflowId,
                        name: displayName,
                        fileName: wf.name,
                        category: categoryNum,
                        flowKind,
                        isSecondary: true,
                        state,
                        description,
                        inSolutionXml,
                        triggers: [],
                        actions: [],
                        connectionReferences: [],
                        unmappedConnectionRefs: [],
                        envVarRefs: [],
                        hygieneIssues: [],
                        relativePath: path.relative(workspaceRoot, fullPath).replace(/\\/g, "/"),
                    });
                }
            }
            flows.sort((a, b) => Number(a.isSecondary) - Number(b.isSecondary) || a.name.localeCompare(b.name));
        }

        // Detect optional .cdsproj + pro-code <ProjectReference> (C# plug-ins .csproj / PCF .pcfproj)
        const solFolderPath = path.join(solRoot, entry.name);
        const solFiles = await readdir(solFolderPath, { withFileTypes: true });
        const cdsProjEntry = solFiles.find((f) => f.isFile() && f.name.toLowerCase().endsWith(".cdsproj"));
        const projectReferences = [];
        if (cdsProjEntry) {
            const cdsXml = await readFile(path.join(solFolderPath, cdsProjEntry.name), "utf8");
            for (const m of cdsXml.matchAll(/<ProjectReference\s+Include="([^"]+)"/gi)) {
                projectReferences.push(m[1]);
            }
        }

        solutions.push({
            uniqueName,
            version,
            publisher,
            prefix,
            optionValuePrefix: optPrefix,
            hasCdsProj: Boolean(cdsProjEntry),
            cdsProjFile: cdsProjEntry ? cdsProjEntry.name : "",
            projectReferences,
            entities,
            apps,
            siteMapGroups,
            roles,
            envVars,
            connectionReferences,
            flows,
        });
    }

    return { solutions };
}

function parseStandardTable(xml, lookup) {
    const base = parseTableOrExtension(xml, "AxTable", lookup);
    const indexes = allBlocks(xml, "AxTableIndex").map((b) => ({
        name: firstTag(b.inner, "Name"),
        allowDuplicates: firstTag(b.inner, "AllowDuplicates") || "Yes",
        alternateKey: firstTag(b.inner, "AlternateKey") || "No",
        fields: allBlocks(b.inner, "AxTableIndexField").map((f) => firstTag(f.inner, "DataField")),
    }));
    const relations = allBlocks(xml, "AxTableRelation").map((b) => ({
        name: firstTag(b.inner, "Name"),
        relatedTable: firstTag(b.inner, "RelatedTable"),
        cardinality: firstTag(b.inner, "Cardinality"),
        relatedTableCardinality: firstTag(b.inner, "RelatedTableCardinality"),
    }));
    const methods = allBlocks(xml, "Method").map((b) => {
        const name = firstTag(b.inner, "Name");
        const srcMatch = b.inner.match(/<Source>([\s\S]*?)<\/Source>/);
        const source = srcMatch ? stripCdata(srcMatch[1]).trim() : "";
        const sigLine =
            source
                .split(/\r?\n/)
                .map((l) => l.trim())
                .find((l) => l && !l.startsWith("///") && !l.startsWith("//") && !l.startsWith("[")) || name;
        return { name, signature: sigLine, source, isTestMethod: false, callsNext: false };
    });
    const tableProps = {
        label: firstTag(xml, "Label"),
        labelText: resolveLabel(firstTag(xml, "Label"), lookup),
        tableGroup: firstTag(xml, "TableGroup") || "Miscellaneous",
        cacheLookup: firstTag(xml, "CacheLookup") || "None",
        primaryIndex: firstTag(xml, "PrimaryIndex"),
        clusteredIndex: firstTag(xml, "ClusteredIndex"),
        replacementKey: firstTag(xml, "ReplacementKey"),
        titleField1: firstTag(xml, "TitleField1"),
        titleField2: firstTag(xml, "TitleField2"),
        tableType: firstTag(xml, "TableType") || "Regular",
        saveDataPerCompany: firstTag(xml, "SaveDataPerCompany") || "Yes",
        configurationKey: firstTag(xml, "ConfigurationKey"),
    };
    return {
        ...base,
        kind: "table",
        tableProps,
        indexes,
        relations,
        methods,
    };
}

function parseStandardForm(xml) {
    const dataSources = allBlocks(xml, "AxFormDataSource").map((b) => ({
        name: firstTag(b.inner, "Name"),
        table: firstTag(b.inner, "Table"),
        joinSource: firstTag(b.inner, "JoinSource"),
        linkType: firstTag(b.inner, "LinkType"),
    }));
    const designMatch = xml.match(/<Design>([\s\S]*?)<\/Design>/);
    const designXml = designMatch ? designMatch[1] : "";
    const caption = firstTag(designXml, "Caption");
    const pattern = firstTag(designXml, "Pattern");
    const titleDataSource = firstTag(designXml, "TitleDataSource");

    // Extract top-level / notable form controls cleanly without deep recursion blowup
    const controls = [];
    const ctrlRe = /<AxFormControl\b([^>]*)>([\s\S]*?)<Name>([^<]+)<\/Name>/g;
    let m;
    while ((m = ctrlRe.exec(designXml)) !== null && controls.length < 180) {
        const ctrlType = attrValue(m[1], "i:type").replace(/^AxForm|Control$/g, "") || "Control";
        const name = decodeXml(m[3].trim());
        const slice = designXml.slice(m.index, m.index + 900);
        const ds = firstTag(slice, "DataSource");
        const df = firstTag(slice, "DataField");
        const cap = firstTag(slice, "Caption");
        const dg = firstTag(slice, "DataGroup");
        controls.push({ name, type: ctrlType, dataSource: ds, dataField: df, caption: cap, dataGroup: dg });
    }
    const methods = allBlocks(xml, "Method")
        .slice(0, 80)
        .map((b) => {
            const name = firstTag(b.inner, "Name");
            const srcMatch = b.inner.match(/<Source>([\s\S]*?)<\/Source>/);
            const source = srcMatch ? stripCdata(srcMatch[1]).trim() : "";
            return { name, signature: name, source, isTestMethod: false, callsNext: false };
        });

    return {
        kind: "form",
        caption,
        pattern,
        titleDataSource,
        dataSources,
        controls,
        methods,
    };
}

function parseStandardDataEntity(xml) {
    const name = firstTag(xml, "Name");
    const fields = allBlocks(xml, "AxDataEntityViewField")
        .slice(0, 200)
        .map((b) => ({
            name: firstTag(b.inner, "Name"),
            mappingType: attrValue(b.attrs, "i:type").replace(/^AxDataEntityView/, "") || "MappedField",
            dataSource: firstTag(b.inner, "DataSource"),
            dataField: firstTag(b.inner, "DataField"),
        }));
    return {
        kind: "data_entity",
        targetElement: name,
        virtualTableLogicalName: `mserp_${name.toLowerCase()}`,
        isPublic: firstTag(xml, "IsPublic") || "No",
        publicEntityName: firstTag(xml, "PublicEntityName"),
        publicCollectionName: firstTag(xml, "PublicCollectionName"),
        dataManagementEnabled: firstTag(xml, "DataManagementEnabled") || "No",
        stagingTable: firstTag(xml, "DataManagementStagingTable"),
        primaryKey: firstTag(xml, "PrimaryKey"),
        fields,
    };
}

export async function listReferenceModels(workspaceRoot) {
    const envVars = await loadWorkspaceEnv(workspaceRoot);
    const refRoot = envVars.D365_REF_METADATA;
    if (!refRoot || !existsSync(refRoot)) {
        return { ok: false, models: [], error: "D365_REF_METADATA not configured." };
    }
    const models = [];
    const pkgs = await readdir(refRoot, { withFileTypes: true });
    for (const pkg of pkgs) {
        if (!pkg.isDirectory() || pkg.name === "bin") continue;
        const pkgPath = path.join(refRoot, pkg.name);
        let subs;
        try {
            subs = await readdir(pkgPath, { withFileTypes: true });
        } catch {
            continue;
        }
        for (const sub of subs) {
            if (!sub.isDirectory() || ["Descriptor", "bin", "XppMetadata", "Resources", "Reports"].includes(sub.name)) {
                continue;
            }
            const modelPath = path.join(pkgPath, sub.name);
            let typeDirs;
            try {
                typeDirs = await readdir(modelPath, { withFileTypes: true });
            } catch {
                continue;
            }
            const types = typeDirs
                .filter((d) => d.isDirectory() && d.name.startsWith("Ax") && d.name !== "AxIgnoreDiagnosticList")
                .map((d) => ({
                    axType: d.name,
                    label: friendlyTypeLabel(d.name),
                    category: TYPE_META[d.name]?.category || "Other",
                }))
                .sort((a, b) => a.label.localeCompare(b.label));
            if (types.length > 0) {
                models.push({ packageName: pkg.name, modelName: sub.name, types });
            }
        }
    }
    models.sort((a, b) => a.modelName.localeCompare(b.modelName) || a.packageName.localeCompare(b.packageName));
    return { ok: true, models };
}

async function peekEdtType(filePath) {
    let fh;
    try {
        fh = await openFile(filePath, "r");
        const buf = Buffer.alloc(320);
        const { bytesRead } = await fh.read(buf, 0, 320, 0);
        const head = buf.toString("utf8", 0, bytesRead);
        const m = head.match(/i:type="AxEdt([A-Za-z0-9]+)"/);
        return m ? m[1] : "";
    } catch {
        return "";
    } finally {
        if (fh) await fh.close().catch(() => {});
    }
}

export async function listReferenceElements(workspaceRoot, { packageName, modelName, axType, query = "", offset = 0, limit = 120 }) {
    const envVars = await loadWorkspaceEnv(workspaceRoot);
    const refRoot = envVars.D365_REF_METADATA;
    if (!refRoot || !existsSync(refRoot)) {
        return { ok: false, elements: [], total: 0, error: "D365_REF_METADATA not configured." };
    }
    const safeSeg = (s) => /^[A-Za-z0-9_.-]+$/.test(String(s || ""));
    if (!safeSeg(packageName) || !safeSeg(modelName) || !/^Ax[A-Za-z0-9]+$/.test(String(axType || ""))) {
        return { ok: false, elements: [], total: 0, error: "Invalid package/model/type parameters." };
    }
    const dirPath = path.resolve(refRoot, packageName, modelName, axType);
    if (!dirPath.toLowerCase().startsWith(path.resolve(refRoot).toLowerCase())) {
        return { ok: false, elements: [], total: 0, error: "Path outside reference metadata root." };
    }
    if (!existsSync(dirPath)) {
        return { ok: true, elements: [], total: 0 };
    }
    const entries = await readdir(dirPath, { withFileTypes: true });
    const q = String(query || "").trim().toLowerCase();
    const names = entries
        .filter((e) => e.isFile() && e.name.endsWith(".xml"))
        .map((e) => e.name.slice(0, -4))
        .filter((n) => !q || n.toLowerCase().includes(q))
        .sort((a, b) => a.localeCompare(b));

    const start = Math.max(0, Number(offset) || 0);
    const cap = Math.min(250, Math.max(10, Number(limit) || 120));
    const pageNames = names.slice(start, start + cap);
    const isEdtFolder = axType === "AxEdt";
    const slice = await Promise.all(
        pageNames.map(async (name) => ({
            id: `ref:${packageName}/${modelName}/${axType}/${name}`,
            name,
            axType,
            edtType: isEdtFolder ? await peekEdtType(path.join(dirPath, `${name}.xml`)) : "",
            packageName,
            modelName,
            isReference: true,
        }))
    );
    return { ok: true, elements: slice, total: names.length, hasMore: start + slice.length < names.length };
}

export async function loadReferenceElementDetail(workspaceRoot, { packageName, modelName, axType, name }) {
    const envVars = await loadWorkspaceEnv(workspaceRoot);
    const refRoot = envVars.D365_REF_METADATA;
    if (!refRoot || !existsSync(refRoot)) {
        return { ok: false, error: "D365_REF_METADATA not configured." };
    }
    const safeSeg = (s) => /^[A-Za-z0-9_.-]+$/.test(String(s || ""));
    if (!safeSeg(packageName) || !safeSeg(modelName) || !/^Ax[A-Za-z0-9]+$/.test(String(axType || "")) || !safeSeg(name)) {
        return { ok: false, error: "Invalid reference element identifier." };
    }
    const filePath = path.resolve(refRoot, packageName, modelName, axType, `${name}.xml`);
    if (!filePath.toLowerCase().startsWith(path.resolve(refRoot).toLowerCase()) || !existsSync(filePath)) {
        return { ok: false, error: `Reference element ${packageName}/${modelName}/${axType}/${name} not found.` };
    }

    const st = await stat(filePath);
    const xml = await readFile(filePath, "utf8");
    const emptyLookup = new Map();
    const tmeta = TYPE_META[axType] || { category: "Other", label: axType.replace(/^Ax/, ""), icon: "xml" };

    let parsed;
    if (axType === "AxTable") parsed = parseStandardTable(xml, emptyLookup);
    else if (axType === "AxTableExtension") parsed = parseTableOrExtension(xml, axType, emptyLookup);
    else if (axType === "AxForm") parsed = parseStandardForm(xml);
    else if (axType === "AxFormExtension") parsed = parseFormExtension(xml);
    else if (axType === "AxDataEntityView") parsed = parseStandardDataEntity(xml);
    else if (axType === "AxDataEntityViewExtension") parsed = parseDataEntityExtension(xml);
    else if (axType === "AxEnum") parsed = parseEnum(xml, emptyLookup);
    else if (axType === "AxEdt") parsed = parseEdt(xml, emptyLookup);
    else if (axType === "AxClass") parsed = parseClass(xml);
    else parsed = { kind: "generic" };

    // Keep rawXml bounded so 1.5MB standard XMLs never bloat JSON responses
    const xmlLines = xml.split(/\r?\n/);
    const boundedRawXml =
        xmlLines.length > 150
            ? xmlLines.slice(0, 150).join("\n") + `\n\n<!-- Truncated to 150 of ${xmlLines.length} lines (use Ref Metadata tab or Open in VS Code for more) -->`
            : xml;

    return {
        ok: true,
        element: {
            id: `ref:${packageName}/${modelName}/${axType}/${name}`,
            name: firstTag(xml, "Name") || name,
            axType,
            typeLabel: tmeta.label,
            category: tmeta.category,
            icon: tmeta.icon,
            packageName,
            modelName,
            isReference: true,
            relativePath: `${packageName}/${modelName}/${axType}/${name}.xml [Ref]`,
            filePath,
            sizeBytes: st.size,
            lineCount: xmlLines.length,
            parsed,
            rawXml: boundedRawXml,
        },
    };
}

export async function queryReferenceMetadata(workspaceRoot, params) {
    const scriptPath = path.join(workspaceRoot, "scripts", "Get-XppMetadataView.ps1");
    if (!existsSync(scriptPath)) {
        return { ok: false, error: "scripts/Get-XppMetadataView.ps1 not found in workspace." };
    }
    const element = String(params.element || "").trim();
    if (!element || !/^[A-Za-z0-9_.]+$/.test(element)) {
        return { ok: false, error: "Element name must contain only letters, digits, underscores, or dots." };
    }
    const validModes = new Set(["Outline", "Schema", "Methods", "Controls", "Extensions", "Method"]);
    const mode = validModes.has(params.mode) ? params.mode : "Outline";

    const args = ["-NoProfile", "-File", scriptPath, "-Element", element, "-Mode", mode, "-MaxLines", "140"];
    if (params.type && /^Ax[A-Za-z0-9]+$/.test(params.type)) {
        args.push("-Type", params.type);
    }
    if (params.filter && String(params.filter).trim()) {
        args.push("-Filter", String(params.filter).trim().slice(0, 80));
    }
    if (mode === "Method" && params.methodName && /^[A-Za-z0-9_]+$/.test(params.methodName)) {
        args.push("-MethodName", params.methodName);
    }

    const envVars = await loadWorkspaceEnv(workspaceRoot);
    const childEnv = { ...process.env };
    for (const [k, v] of Object.entries(envVars)) {
        if (v) childEnv[k] = v;
    }

    try {
        const { stdout, stderr } = await execFileAsync("pwsh", args, {
            cwd: workspaceRoot,
            env: childEnv,
            timeout: 25_000,
            maxBuffer: 256 * 1024,
        });
        return {
            ok: true,
            element,
            mode,
            type: params.type || "",
            filter: params.filter || "",
            output: (stdout || stderr || "").trim(),
        };
    } catch (err) {
        return {
            ok: false,
            element,
            mode,
            error: (err.stderr || err.stdout || err.message || "Metadata lookup failed").trim().slice(0, 1500),
        };
    }
}

export async function searchReferenceFiles(workspaceRoot, query) {
    const clean = String(query || "").trim();
    if (!clean || clean.length < 2 || !/^[A-Za-z0-9_.*-]+$/.test(clean)) {
        return { ok: false, results: [], error: "Enter at least 2 alphanumeric characters to search reference metadata." };
    }
    const envVars = await loadWorkspaceEnv(workspaceRoot);
    const refRoot = envVars.D365_REF_METADATA;
    if (!refRoot || !existsSync(refRoot)) {
        return { ok: false, results: [], error: "D365_REF_METADATA is not configured in .env.local or environment." };
    }
    const glob = `*${clean.replace(/\*/g, "")}*.xml`;
    const args = [
        "--files",
        "--iglob", glob,
        "--iglob", "!**/XppMetadata/**",
        "--iglob", "!**/bin/**",
        "--iglob", "!**/AxIgnoreDiagnosticList/**",
        "--iglob", "!**/AxReport/**",
        refRoot,
    ];
    try {
        const { stdout } = await execFileAsync("rg", args, {
            cwd: workspaceRoot,
            timeout: 20_000,
            maxBuffer: 2 * 1024 * 1024,
        });
        const allLines = stdout.split(/\r?\n/).filter(Boolean);
        const qLower = clean.replace(/\*/g, "").toLowerCase();
        const mapped = allLines.map((full) => {
            const rel = path.relative(refRoot, full).replace(/\\/g, "/");
            const parts = rel.split("/");
            const axType = parts.find((p) => /^ax[a-z]/i.test(p)) || "";
            const name = path.basename(full, ".xml");
            const nl = name.toLowerCase();
            const rank = nl === qLower ? 0 : nl.startsWith(qLower) ? 1 : 2;
            return { name, axType, packageName: parts[0] || "", modelName: parts[1] || "", relativePath: rel, rank };
        });
        mapped.sort((a, b) => a.rank - b.rank || a.name.length - b.name.length || a.name.localeCompare(b.name));
        const results = mapped.slice(0, 60).map(({ rank, ...rest }) => rest);
        return { ok: true, results, truncated: allLines.length > 60 };
    } catch (err) {
        if (err.code === 1) {
            return { ok: true, results: [], truncated: false };
        }
        return { ok: false, results: [], error: (err.stderr || err.message || "Search failed").slice(0, 500) };
    }
}

function parseTableRows(text) {
    const rows = [];
    const lines = text.split(/\r?\n/);
    for (const line of lines) {
        // Matches: LabelC MyFactory 0 0 0 Pass  OR  HygieneScan MyFactoryCore 0 Pass ...
        const xppMatch = line.match(/^(LabelC|xppc|xppbp)\s+(\S+)\s+(-?\d+)\s+(\d+)\s+(\d+)\s+(Pass|Fail)\s*$/);
        if (xppMatch) {
            rows.push({
                tool: xppMatch[1],
                target: xppMatch[2],
                exitCode: Number(xppMatch[3]),
                errors: Number(xppMatch[4]),
                warnings: Number(xppMatch[5]),
                status: xppMatch[6],
                details: `${xppMatch[4]} errors, ${xppMatch[5]} warnings`,
            });
            continue;
        }
        const ppMatch = line.match(/^(HygieneScan|Pack|SolutionCheck|Import)\s+(\S+)\s+(-?\d+)\s+(Pass|Fail)\s+(.*)$/);
        if (ppMatch) {
            rows.push({
                tool: ppMatch[1],
                target: ppMatch[2],
                exitCode: Number(ppMatch[3]),
                errors: ppMatch[4] === "Fail" ? 1 : 0,
                warnings: 0,
                status: ppMatch[4],
                details: ppMatch[5].trim(),
            });
        }
    }
    return rows;
}

export async function runValidationSuite(workspaceRoot, target) {
    const startedAt = new Date().toISOString();
    const envVars = await loadWorkspaceEnv(workspaceRoot);
    const childEnv = { ...process.env };
    for (const [k, v] of Object.entries(envVars)) {
        if (v) childEnv[k] = v;
    }

    const scriptRel = target === "power_platform"
        ? path.join("scripts", "Invoke-PowerPlatformValidateDeploy.ps1")
        : path.join("scripts", "Invoke-XppBuildValidate.ps1");
    const scriptPath = path.join(workspaceRoot, scriptRel);
    if (!existsSync(scriptPath)) {
        return {
            target,
            ok: false,
            startedAt,
            finishedAt: new Date().toISOString(),
            durationMs: 0,
            rows: [],
            output: `${scriptRel} not found in workspace.`,
        };
    }

    const t0 = Date.now();
    try {
        const { stdout, stderr } = await execFileAsync("pwsh", ["-NoProfile", "-File", scriptPath], {
            cwd: workspaceRoot,
            env: childEnv,
            timeout: 240_000,
            maxBuffer: 1024 * 1024,
        });
        const output = [stdout, stderr].filter(Boolean).join("\n").trim();
        const rows = parseTableRows(output);
        return {
            target,
            ok: true,
            startedAt,
            finishedAt: new Date().toISOString(),
            durationMs: Date.now() - t0,
            rows,
            output: output.slice(-12000),
        };
    } catch (err) {
        const output = [err.stdout, err.stderr, err.message].filter(Boolean).join("\n").trim();
        const rows = parseTableRows(output);
        return {
            target,
            ok: false,
            startedAt,
            finishedAt: new Date().toISOString(),
            durationMs: Date.now() - t0,
            rows,
            output: output.slice(-12000),
        };
    }
}

/* =========================================================================
 * Centralized Active Environment Resolution, Switcher & Read-Only Safety Lock
 * ========================================================================= */
const envDirectoryCache = new Map(); // workspaceRoot -> { at, byUrl: Map, byId: Map, baseUrl: string }
const GUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function azExe() {
    return process.platform === "win32" ? "az.cmd" : "az";
}

function pacExe() {
    return process.platform === "win32" ? "pac.exe" : "pac";
}

function sanitizeEnvValue(val) {
    return String(val ?? "")
        .replace(/[\r\n\x00-\x1f\x7f]/g, " ")
        .trim();
}

function validateStrictHttpsUrl(rawUrl) {
    const raw = String(rawUrl ?? "").trim();
    if (!raw || /[\s\x00-\x1f\x7f]/.test(raw)) return "";
    const stripped = raw.replace(/\/+$/, "");
    let parsed;
    try {
        parsed = new URL(stripped);
    } catch {
        return "";
    }
    if (parsed.protocol !== "https:") return "";
    if (parsed.username || parsed.password || parsed.port || parsed.search || parsed.hash) return "";
    if (parsed.pathname && parsed.pathname !== "/") return "";
    if (!/^[a-z0-9-]+(?:\.[a-z0-9-]+)+$/i.test(parsed.hostname)) return "";
    return `https://${parsed.hostname.toLowerCase()}`;
}

function extractHost(url) {
    if (!url) return "";
    try {
        return new URL(url).hostname.toLowerCase();
    } catch {
        return "";
    }
}

function normalizeEnvType(rawType, isDefault = false, displayName = "") {
    if (isDefault === true) return "Default";
    if (typeof rawType === "number") {
        if (rawType === 0) return "Production";
        if (rawType === 1) return "Sandbox";
        if (rawType === 2) return "Default";
        if (rawType === 3) return "Trial";
        if (rawType === 4) return "Developer";
        if (rawType === 5) return "Teams";
        return "Other";
    }
    const str = String(rawType ?? "").trim();
    if (str) {
        const lower = str.toLowerCase();
        if (lower === "production" || lower === "prod") return "Production";
        if (lower === "default") return "Default";
        if (lower === "sandbox") return "Sandbox";
        if (lower === "developer" || lower === "dev") return "Developer";
        if (lower === "trial" || lower === "subscriptionbasedtrial") return "Trial";
        if (lower === "teams") return "Teams";
        return str;
    }
    if (/\(default\)/i.test(String(displayName || ""))) return "Default";
    return "";
}

function classifyProtection({ envType, envId, baseEnvironmentId, dataverseUrl, knownBaseUrl }) {
    const type = normalizeEnvType(envType);
    if (type === "Production") {
        return { isProtected: true, protectionReason: "Production environment" };
    }
    if (type === "Default") {
        return { isProtected: true, protectionReason: "Default environment" };
    }
    const cleanBaseId = String(baseEnvironmentId || "").trim().toLowerCase();
    const cleanEnvId = String(envId || "").trim().toLowerCase();
    if (cleanBaseId && cleanEnvId && cleanEnvId === cleanBaseId) {
        return { isProtected: true, protectionReason: "Protected Base environment (BASE_ENVIRONMENT_ID)" };
    }
    const cleanDv = String(dataverseUrl || "").trim().toLowerCase();
    const cleanKnownBase = String(knownBaseUrl || "").trim().toLowerCase();
    if (cleanKnownBase && cleanDv && cleanDv === cleanKnownBase) {
        return { isProtected: true, protectionReason: "Protected Base environment (BASE_ENVIRONMENT_ID)" };
    }
    return { isProtected: false, protectionReason: "" };
}

function computeEnvBadge(envType, isProtected, protectionReason) {
    if (isProtected && /BASE_ENVIRONMENT_ID/i.test(protectionReason || "")) {
        return "Protected Base";
    }
    if (envType) return envType;
    return "Environment";
}

async function readDotEnvLocal(workspaceRoot) {
    const envFile = path.join(workspaceRoot, ".env.local");
    const map = new Map();
    if (!existsSync(envFile)) {
        return { exists: false, raw: "", map, envFile };
    }
    try {
        const raw = await readFile(envFile, "utf8");
        for (const line of raw.split(/\r?\n/)) {
            const trimmed = line.trim();
            if (!trimmed || trimmed.startsWith("#")) continue;
            const eq = trimmed.indexOf("=");
            if (eq <= 0) continue;
            const key = trimmed.slice(0, eq).trim();
            let val = trimmed.slice(eq + 1).trim();
            if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
                val = val.slice(1, -1);
            }
            map.set(key, val);
        }
        return { exists: true, raw, map, envFile };
    } catch {
        return { exists: false, raw: "", map, envFile };
    }
}

async function atomicWriteFile(filePath, content) {
    const dir = path.dirname(filePath);
    await mkdir(dir, { recursive: true });
    const tmp = path.join(dir, `.tmp-env-${randomUUID()}`);
    try {
        await writeFile(tmp, content, "utf8");
        await rename(tmp, filePath);
    } catch (err) {
        await unlink(tmp).catch(() => {});
        throw err;
    }
}

export async function resolveActiveEnvironment(workspaceRoot) {
    const { map } = await readDotEnvLocal(workspaceRoot);
    const pick = (key, allowEmptyOverride = false) => {
        if (map.has(key)) {
            const v = map.get(key) ?? "";
            if (v || allowEmptyOverride) return v;
        }
        return process.env[key] || "";
    };

    const rawDv = pick("DATAVERSE_URL", false);
    const rawFno = pick("FNO_BASE_URL", true);
    const dataverseUrl = validateStrictHttpsUrl(rawDv) || String(rawDv || "").trim().replace(/\/+$/, "");
    const fnoBaseUrl = validateStrictHttpsUrl(rawFno) || String(rawFno || "").trim().replace(/\/+$/, "");
    const baseEnvironmentId = sanitizeEnvValue(pick("BASE_ENVIRONMENT_ID", false));

    const dirCache = envDirectoryCache.get(workspaceRoot);
    const cachedByUrl = dataverseUrl && dirCache?.byUrl ? dirCache.byUrl.get(dataverseUrl.toLowerCase()) : null;

    const envId = sanitizeEnvValue(pick("ACTIVE_ENV_ID", false)) || cachedByUrl?.id || "";
    const rawType = sanitizeEnvValue(pick("ACTIVE_ENV_TYPE", true)) || cachedByUrl?.type || "";
    const envDisplayName = sanitizeEnvValue(pick("ACTIVE_ENV_NAME", true)) || cachedByUrl?.displayName || extractHost(dataverseUrl);
    const envType = normalizeEnvType(rawType, false, envDisplayName);

    const { isProtected, protectionReason } = classifyProtection({
        envType,
        envId,
        baseEnvironmentId,
        dataverseUrl,
        knownBaseUrl: dirCache?.baseUrl || "",
    });

    return {
        dataverseUrl,
        fnoBaseUrl,
        baseEnvironmentId,
        dataverseHost: extractHost(dataverseUrl),
        fnoHost: extractHost(fnoBaseUrl),
        hasFno: Boolean(fnoBaseUrl),
        envId,
        envType,
        envDisplayName,
        isProtected,
        protectionReason,
        badge: computeEnvBadge(envType, isProtected, protectionReason),
    };
}

function parsePacEnvTextTable(stdout) {
    const items = [];
    for (const line of String(stdout || "").split(/\r?\n/)) {
        const urlMatch = line.match(/(https:\/\/[^\s]+dynamics\.com\/?)/i);
        if (!urlMatch) continue;
        const cleanUrl = validateStrictHttpsUrl(urlMatch[1]);
        if (!cleanUrl) continue;
        const guidMatch = line.match(/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})/i);
        const stripped = line.replace(/^\s*\*?\s*/, "");
        const cols = stripped.split(/\s{2,}/).map((c) => c.trim()).filter(Boolean);
        const displayName = cols[0] || extractHost(cleanUrl);
        items.push({
            id: guidMatch ? guidMatch[1] : "",
            displayName,
            url: cleanUrl,
            type: normalizeEnvType("", /\(default\)/i.test(displayName), displayName) || "Sandbox",
            region: "",
        });
    }
    return items;
}

export async function listAvailableEnvironments(workspaceRoot) {
    const active = await resolveActiveEnvironment(workspaceRoot);
    const activeUrlLower = (active.dataverseUrl || "").toLowerCase();
    const baseEnvId = active.baseEnvironmentId || "";

    // Run `pac env list --json` (primary) and best-effort `pac admin list --json` (authoritative string Type) in parallel
    const [envJsonRes, adminJsonRes] = await Promise.all([
        execFileAsync(pacExe(), ["env", "list", "--json"], {
            cwd: workspaceRoot,
            timeout: 25_000,
            maxBuffer: 2 * 1024 * 1024,
            windowsHide: true,
        }).then(
            ({ stdout }) => ({ ok: true, stdout }),
            (err) => ({ ok: false, stdout: err.stdout || "", error: err.stderr || err.message || "pac env list --json failed" })
        ),
        execFileAsync(pacExe(), ["admin", "list", "--json"], {
            cwd: workspaceRoot,
            timeout: 25_000,
            maxBuffer: 2 * 1024 * 1024,
            windowsHide: true,
        }).then(
            ({ stdout }) => ({ ok: true, stdout }),
            () => ({ ok: false, stdout: "" })
        ),
    ]);

    // Build authoritative Type lookup from `pac admin list --json` when available
    const adminTypeById = new Map();
    const adminTypeByUrl = new Map();
    if (adminJsonRes.ok && adminJsonRes.stdout) {
        try {
            const parsedAdmin = JSON.parse(adminJsonRes.stdout.trim());
            if (Array.isArray(parsedAdmin)) {
                for (const item of parsedAdmin) {
                    const t = normalizeEnvType(item.Type, false, item.DisplayName);
                    if (item.EnvironmentId && t) adminTypeById.set(String(item.EnvironmentId).toLowerCase(), t);
                    const u = validateStrictHttpsUrl(item.EnvironmentUrl);
                    if (u && t) adminTypeByUrl.set(u.toLowerCase(), t);
                }
            }
        } catch {
            // Ignore non-JSON admin list output
        }
    }

    let rawItems = [];
    let parsedJsonOk = false;
    if (envJsonRes.ok && envJsonRes.stdout) {
        try {
            const parsed = JSON.parse(envJsonRes.stdout.trim());
            if (Array.isArray(parsed)) {
                parsedJsonOk = true;
                for (const item of parsed) {
                    const cleanUrl = validateStrictHttpsUrl(item.EnvironmentUrl || item.Url || "");
                    if (!cleanUrl) continue;
                    const id = String(item.EnvironmentIdentifier?.Id || item.EnvironmentId || "").trim();
                    const displayName = String(item.FriendlyName || item.DisplayName || extractHost(cleanUrl)).trim();
                    const isDefault = Boolean(item.EnvironmentIdentifier?.IsDefault);
                    const adminType = (id && adminTypeById.get(id.toLowerCase())) || adminTypeByUrl.get(cleanUrl.toLowerCase()) || "";
                    const type = adminType || normalizeEnvType(item.EnvironmentIdentifier?.Type ?? item.Type, isDefault, displayName) || "Sandbox";
                    rawItems.push({
                        id,
                        displayName,
                        url: cleanUrl,
                        type,
                        region: String(item.Geo || item.Region || "").trim(),
                    });
                }
            }
        } catch {
            // Fall through to text parser
        }
    }

    if (!parsedJsonOk) {
        try {
            const { stdout } = await execFileAsync(pacExe(), ["env", "list"], {
                cwd: workspaceRoot,
                timeout: 25_000,
                maxBuffer: 2 * 1024 * 1024,
                windowsHide: true,
            });
            rawItems = parsePacEnvTextTable(stdout).map((item) => {
                const adminType = (item.id && adminTypeById.get(item.id.toLowerCase())) || adminTypeByUrl.get(item.url.toLowerCase()) || "";
                return { ...item, type: adminType || item.type };
            });
        } catch (err) {
            throw new Error(
                (err.stderr || err.stdout || envJsonRes.error || err.message || "Unable to list Power Platform environments via pac.").trim()
            );
        }
    }

    const byUrl = new Map();
    const byId = new Map();
    let knownBaseUrl = "";

    const environments = rawItems.map((item) => {
        const isBaseMatch = Boolean(baseEnvId && item.id && item.id.toLowerCase() === baseEnvId.toLowerCase());
        if (isBaseMatch) knownBaseUrl = item.url;
        const { isProtected, protectionReason } = classifyProtection({
            envType: item.type,
            envId: item.id,
            baseEnvironmentId: baseEnvId,
            dataverseUrl: item.url,
            knownBaseUrl: isBaseMatch ? item.url : "",
        });
        const envObj = {
            id: item.id,
            displayName: item.displayName,
            url: item.url,
            type: item.type,
            region: item.region,
            isActive: Boolean(activeUrlLower && item.url.toLowerCase() === activeUrlLower),
            isProtected,
            protectionReason,
            badge: computeEnvBadge(item.type, isProtected, protectionReason),
        };
        byUrl.set(item.url.toLowerCase(), envObj);
        if (item.id) byId.set(item.id.toLowerCase(), envObj);
        return envObj;
    });

    envDirectoryCache.set(workspaceRoot, {
        at: Date.now(),
        byUrl,
        byId,
        baseUrl: knownBaseUrl,
    });

    environments.sort((a, b) => {
        if (a.isActive !== b.isActive) return a.isActive ? -1 : 1;
        if (a.isProtected !== b.isProtected) return a.isProtected ? 1 : -1;
        return a.displayName.localeCompare(b.displayName);
    });

    return environments;
}

async function discoverLinkedFnoUrl(dataverseUrl) {
    try {
        const { stdout } = await execFileAsync(
            azExe(),
            ["account", "get-access-token", "--resource", dataverseUrl, "--query", "accessToken", "-o", "tsv"],
            { timeout: 20_000, maxBuffer: 64 * 1024, windowsHide: true, shell: process.platform === "win32" }
        );
        const token = stdout.trim();
        if (!token) return "";

        const headers = {
            Authorization: `Bearer ${token}`,
            Accept: "application/json",
            "OData-Version": "4.0",
            "OData-MaxVersion": "4.0",
        };
        const api = `${dataverseUrl}/api/data/v9.2`;
        let details = null;

        try {
            const postRes = await fetch(`${api}/msprov_getfinopsapplicationdetails`, {
                method: "POST",
                headers: { ...headers, "Content-Type": "application/json" },
                body: "{}",
                signal: AbortSignal.timeout(15_000),
            });
            if (postRes.ok) {
                details = await postRes.json();
            }
        } catch {
            // Try GET fallback below
        }

        if (!details) {
            try {
                const getRes = await fetch(`${api}/msprov_getfinopsapplicationdetails()`, {
                    method: "GET",
                    headers,
                    signal: AbortSignal.timeout(15_000),
                });
                if (getRes.ok) {
                    details = await getRes.json();
                }
            } catch {
                return "";
            }
        }

        if (!details || typeof details !== "object") return "";

        // Inspect likely URL properties returned by msprov_getfinopsapplicationdetails
        const preferredKeys = [
            "finopsenvironmenturl",
            "FinOpsEnvironmentUrl",
            "applicationurl",
            "ApplicationUrl",
            "environmenturl",
            "EnvironmentUrl",
            "finopsurl",
            "FinOpsUrl",
            "url",
            "Url",
        ];
        const candidates = [];
        for (const k of preferredKeys) {
            if (typeof details[k] === "string" && details[k].trim()) {
                candidates.push(details[k].trim());
            }
        }
        for (const [k, v] of Object.entries(details)) {
            if (typeof v === "string" && /url/i.test(k) && v.trim()) {
                candidates.push(v.trim());
            }
        }

        for (const rawCandidate of candidates) {
            const valid = validateStrictHttpsUrl(rawCandidate);
            if (!valid) continue;
            if (valid.toLowerCase() === dataverseUrl.toLowerCase()) continue;
            return valid;
        }
        return "";
    } catch {
        return "";
    }
}

async function updateDotEnvLocalKeys(workspaceRoot, updates) {
    const envFile = path.join(workspaceRoot, ".env.local");
    let eol = "\r\n";
    let lines = [];
    if (existsSync(envFile)) {
        const raw = await readFile(envFile, "utf8");
        eol = raw.includes("\r\n") ? "\r\n" : "\n";
        lines = raw.split(/\r?\n/);
        // Avoid duplicating trailing empty line when appending
        if (lines.length && lines[lines.length - 1] === "") {
            lines.pop();
        }
    }

    const handled = new Set();
    const updatedLines = lines.map((line) => {
        const m = line.match(/^(\s*)([A-Za-z_][A-Za-z0-9_]*)(\s*=\s*)(.*)$/);
        if (!m) return line;
        const key = m[2];
        if (!(key in updates)) return line;
        handled.add(key);
        return `${m[1]}${key}=${updates[key]}`;
    });

    for (const [key, val] of Object.entries(updates)) {
        if (!handled.has(key)) {
            updatedLines.push(`${key}=${val}`);
        }
    }

    const finalContent = updatedLines.join(eol) + eol;
    await atomicWriteFile(envFile, finalContent);
}

export async function switchActiveEnvironment(
    workspaceRoot,
    { environmentId = "", dataverseUrl = "", displayName = "", envType = "", confirm = false } = {}
) {
    if (confirm !== true) {
        return {
            ok: false,
            error: "Explicit human confirmation (confirm: true) is required to switch the active environment.",
        };
    }

    const cleanDvUrl = validateStrictHttpsUrl(dataverseUrl);
    if (!cleanDvUrl) {
        return {
            ok: false,
            error: "Invalid dataverseUrl. Must be a strict https://<hostname> URL with no path, whitespace, or control characters.",
        };
    }

    const cleanEnvId = sanitizeEnvValue(environmentId);
    if (cleanEnvId && !GUID_RE.test(cleanEnvId)) {
        return {
            ok: false,
            error: "Invalid environmentId format (expected GUID).",
        };
    }

    const cleanName = sanitizeEnvValue(displayName) || extractHost(cleanDvUrl);
    const cleanType = normalizeEnvType(sanitizeEnvValue(envType), false, cleanName) || "Sandbox";

    // Auto-discover linked F&O URL (returns "" cleanly for Dataverse-only sandboxes)
    const fnoBaseUrl = await discoverLinkedFnoUrl(cleanDvUrl);

    // Atomically update ONLY DATAVERSE_URL, FNO_BASE_URL, ACTIVE_ENV_NAME, ACTIVE_ENV_TYPE in .env.local
    await updateDotEnvLocalKeys(workspaceRoot, {
        DATAVERSE_URL: cleanDvUrl,
        FNO_BASE_URL: fnoBaseUrl,
        ACTIVE_ENV_NAME: cleanName,
        ACTIVE_ENV_TYPE: cleanType,
    });

    // Keep PAC CLI aligned with .env.local
    const pacTarget = cleanEnvId || cleanDvUrl;
    let pacOk = false;
    let pacOutput = "";
    try {
        const { stdout, stderr } = await execFileAsync(
            pacExe(),
            ["env", "select", "--environment", pacTarget],
            {
                cwd: workspaceRoot,
                timeout: 25_000,
                maxBuffer: 256 * 1024,
                windowsHide: true,
            }
        );
        pacOk = true;
        pacOutput = [stdout, stderr].filter(Boolean).join("\n").trim();
    } catch (err) {
        pacOk = false;
        pacOutput = [err.stdout, err.stderr, err.message].filter(Boolean).join("\n").trim();
    }

    // Update cached directory entry so resolveActiveEnvironment immediately knows the switched env's ID & protection state
    let dirCache = envDirectoryCache.get(workspaceRoot);
    if (!dirCache) {
        dirCache = { at: Date.now(), byUrl: new Map(), byId: new Map(), baseUrl: "" };
        envDirectoryCache.set(workspaceRoot, dirCache);
    }
    const existing = dirCache.byUrl.get(cleanDvUrl.toLowerCase()) || {};
    const updatedEntry = {
        ...existing,
        id: cleanEnvId || existing.id || "",
        displayName: cleanName,
        url: cleanDvUrl,
        type: cleanType,
    };
    dirCache.byUrl.set(cleanDvUrl.toLowerCase(), updatedEntry);
    if (updatedEntry.id) dirCache.byId.set(updatedEntry.id.toLowerCase(), updatedEntry);

    const resolved = await resolveActiveEnvironment(workspaceRoot);

    return {
        ok: true,
        dataverseUrl: resolved.dataverseUrl,
        fnoBaseUrl: resolved.fnoBaseUrl,
        displayName: resolved.envDisplayName,
        envType: resolved.envType,
        isProtected: resolved.isProtected,
        protectionReason: resolved.protectionReason,
        pacOk,
        pacOutput,
        dvConnectHint: "Run `dv-connect` if you also want the local Dataverse MCP server pointed at this environment.",
    };
}

export async function assertEnvironmentWritable(workspaceRoot) {
    let active = await resolveActiveEnvironment(workspaceRoot);
    if (active.isProtected) {
        return { allowed: false, reason: active.protectionReason || "Protected environment" };
    }

    // On cold start before the switcher has been opened, populate the env directory cache once
    // if BASE_ENVIRONMENT_ID is configured or envType is unknown so BASE/Production/Default can never slip through.
    const dirCache = envDirectoryCache.get(workspaceRoot);
    const hasCachedEntry = Boolean(active.dataverseUrl && dirCache?.byUrl?.has(active.dataverseUrl.toLowerCase()));
    if (active.dataverseUrl && !hasCachedEntry && (active.baseEnvironmentId || !active.envType)) {
        try {
            await listAvailableEnvironments(workspaceRoot);
            active = await resolveActiveEnvironment(workspaceRoot);
        } catch {
            // If pac is unavailable, proceed with what .env.local declares
        }
    }

    if (active.isProtected) {
        return { allowed: false, reason: active.protectionReason || "Protected environment" };
    }
    return { allowed: true, reason: "", env: active };
}

