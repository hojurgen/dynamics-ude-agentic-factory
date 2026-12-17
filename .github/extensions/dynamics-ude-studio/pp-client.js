// Dynamics UDE Studio — Standalone Power Platform Visual Studio (12 tools) + Workflow Cockpit & Morning Doctor
(function () {
  "use strict";

  const st = {
    ppSubTab: "designer",
    ppSelectedSolution: "",
    ppSelectedEntity: "",
    ppSideFilter: "",
    explorer: null,
    authEnvs: null,
    almOp: null,
    // 1. Metadata Browser
    metaFilter: "",
    metaTables: null,
    metaDetail: null,
    // 2. Plug-in Trace Logs
    traceFilter: "",
    traceErrorsOnly: false,
    traces: null,
    selectedTraceId: "",
    // 3. Solution Layers & Dependencies
    layersSolution: "",
    layers: null,
    layerMsg: "",
    // 4. Env Vars & Connection References
    envConns: null,
    envMsg: "",
    // 5. Dataverse Request Studio (REST Builder)
    reqMethod: "GET",
    reqPath: "/WhoAmI",
    reqBody: "{}",
    reqAllowWrite: false,
    reqResult: null,
    reqCodeLang: "js",
    // 6. FetchXML & SQL Studio
    queryMode: "fetchxml", // fetchxml | sql
    fetchEntitySet: "std_sampleitems",
    fetchXml: "<fetch top='25'><entity name='mserp_custcustomerv3entity'><attribute name='mserp_customeraccount'/><attribute name='mserp_organizationname'/><attribute name='mserp_dataareaid'/><filter><condition attribute='mserp_dataareaid' operator='eq' value='usmf'/></filter></entity></fetch>",
    sqlText: "SELECT TOP 10 mserp_customeraccount, mserp_organizationname, mserp_dataareaid FROM mserp_custcustomerv3entity WHERE mserp_dataareaid = 'usmf' ORDER BY mserp_customeraccount ASC",
    queryResult: null,
    // 7. Security Role Matrix & Access Checker
    secRoleId: "",
    secData: null,
    secAccess: { userId: "", entitySet: "accounts", recordId: "", result: null },
    // 8. Cloud Flow Run History & Solution Flows Design Panel
    flowId: "",
    flowData: null,
    flowRunsScope: "all", // all | solution
    ppSelectedFlowKey: "",
    flowCatalog: null,
    flowCatalogFilter: "all", // all | solution | drift | cloud | agent
    flowCatalogIncludeSecondary: false,
    flowCatalogDetail: null,
    // 9. Ribbon & Web Resources
    ribbonWeb: null,
    webResMsg: "",
    // 10. Codegen (C# / TS)
    codegenMode: "typescript",
    codegenEntities: "account",
    codegenResult: null,
    // 11. Translations
    translations: null,
    transFilter: "",
    // 12. PCF / Canvas / GenPage
    procode: null,
    // 13. Copilot Studio Agents
    agentsData: null,
    selectedAgentId: "",
    pacAgentOp: null,
    // 14. Power Pages & Code Apps
    pagesData: null,
    // 15. Custom Connectors, AI Prompts & Power Fx
    connAiData: null,
    // 16. Governance, Pipelines & Seed Data
    govData: null,
    seedEntitySet: "accounts",
    seedSelect: "name,accountnumber",
    seedMsg: "",
    // 17. F&O Business Skills (AxSkills) & AI Descriptions
    erpSkillsData: null,
    erpSkillMsg: "",
    // DX Flow: Morning Doctor + Workflow Cockpit (independent progressive state)
    doctor: null,
    gitGraph: null,
    gitScope: "active", // active | all
    github: null,
    cockpitLoading: false,
    selectedCommitSha: "",
    commitDetail: null,
    doctorFixMsg: "",
  };

  function esc(v) {
    return String(v ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function downloadCsv(filename, columns, rows) {
    const csvCell = (v) => `"${String(v ?? "").replace(/"/g, '""')}"`;
    const lines = [columns.map(csvCell).join(",")];
    for (const r of rows) lines.push(columns.map((c) => csvCell(r[c])).join(","));
    const blob = new Blob([lines.join("\r\n")], { type: "text/csv;charset=utf-8" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = filename;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }

  function buildRequestSnippet(lang, method, relPath, bodyText) {
    const p = relPath.startsWith("/") ? relPath : "/" + relPath;
    if (lang === "js") {
      if (method === "GET") {
        return `// Dynamics 365 / Model-Driven App Web API (JS)\nconst res = await fetch(Xrm.Utility.getGlobalContext().getClientUrl() + "/api/data/v9.2${p}", {\n  headers: { "OData-MaxVersion": "4.0", "OData-Version": "4.0", Accept: "application/json", Prefer: 'odata.include-annotations="*"' }\n});\nconst data = await res.json();\nconsole.log(data);`;
      }
      return `const res = await fetch(Xrm.Utility.getGlobalContext().getClientUrl() + "/api/data/v9.2${p}", {\n  method: "${method}",\n  headers: { "Content-Type": "application/json", "OData-MaxVersion": "4.0", "OData-Version": "4.0" },\n  body: JSON.stringify(${bodyText || "{}"})\n});`;
    }
    if (lang === "cs") {
      return `// .NET HttpClient (Dataverse Web API)\nusing var req = new HttpRequestMessage(HttpMethod.${method[0] + method.slice(1).toLowerCase()}, "api/data/v9.2${p}");\nreq.Headers.Add("OData-MaxVersion", "4.0");\nreq.Headers.Add("OData-Version", "4.0");\n${method !== "GET" && method !== "DELETE" ? `req.Content = new StringContent(${JSON.stringify(bodyText || "{}")}, Encoding.UTF8, "application/json");\n` : ""}var resp = await httpClient.SendAsync(req);`;
    }
    if (lang === "ps") {
      return `# PowerShell + Azure CLI Entra Token\n$token = az account get-access-token --resource $env:DATAVERSE_URL --query accessToken -o tsv\nInvoke-RestMethod -Method ${method} -Uri "$($env:DATAVERSE_URL)/api/data/v9.2${p}" -Headers @{ Authorization = "Bearer $token"; "OData-MaxVersion" = "4.0"; "OData-Version" = "4.0" }${method !== "GET" && method !== "DELETE" ? ` -ContentType 'application/json' -Body '${(bodyText || "{}").replace(/'/g, "''")}'` : ""}`;
    }
    return `curl -X ${method} "$DATAVERSE_URL/api/data/v9.2${p}" \\\n  -H "Authorization: Bearer $TOKEN" \\\n  -H "OData-MaxVersion: 4.0" -H "OData-Version: 4.0" -H "Accept: application/json"${method !== "GET" && method !== "DELETE" ? ` \\\n  -H "Content-Type: application/json" -d '${(bodyText || "{}").replace(/'/g, "'\\''")}'` : ""}`;
  }

  function depthDot(depth) {
    if (!depth) return '<span style="color:#444">—</span>';
    const map = {
      Org: { bg: "#4ec9b0", txt: "O", title: "Organization (Global)" },
      "Parent-Child BU": { bg: "#73c991", txt: "P", title: "Parent-Child Business Unit" },
      BU: { bg: "#cca700", txt: "B", title: "Business Unit" },
      User: { bg: "#ce9178", txt: "U", title: "User (Basic)" },
    };
    const d = map[depth] || { bg: "#3794ff", txt: "?", title: depth };
    return `<span title="${esc(d.title)}" style="display:inline-flex;align-items:center;justify-content:center;width:18px;height:18px;border-radius:50%;background:${d.bg};color:#1e1e1e;font-size:10px;font-weight:700">${d.txt}</span>`;
  }

  function renderFlowGraphHtml(triggers, actions) {
    const trigs = triggers || [];
    const acts = actions || [];
    if (!trigs.length && !acts.length) {
      return '<div style="color:#8b8b8b;font-size:12px">No JSON trigger/action definition available for this flow yet.</div>';
    }
    let out = '<div style="display:flex;flex-direction:column;gap:0;max-width:680px">';
    trigs.forEach((t, i) => {
      if (i > 0) out += '<div style="height:12px;margin-left:22px;border-left:2px dashed #3794ff"></div>';
      out +=
        '<div style="border:1px solid #3794ff;border-left:4px solid #3794ff;border-radius:4px;padding:8px 10px;background:#1a2634">' +
          '<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
            '<span style="font-weight:600;color:#fff">⚡ ' + esc(t.name.replace(/_/g, " ")) + '</span>' +
            '<span style="display:flex;gap:4px;flex-wrap:wrap"><span class="badge badge-blue">Trigger</span>' +
            (t.connector ? '<span class="badge">' + esc(t.connector) + '</span>' : "") +
            (t.operationId ? '<span class="badge badge-teal">' + esc(t.operationId) + '</span>' : "") + '</span>' +
          '</div>' +
          (t.entityName ? '<div style="font-size:11px;color:#9cdcfe;margin-top:3px">Table: <code>' + esc(t.entityName) + '</code></div>' : "") +
        '</div>';
    });
    acts.forEach((a) => {
      const borderCol = a.isBranch ? "#cca700" : "#4ec9b0";
      const bgCol = a.isBranch ? "#2a2719" : "#1d2625";
      out += '<div style="height:16px;margin-left:22px;border-left:2px solid #555;display:flex;align-items:center;padding-left:8px;font-size:10px;color:#8b8b8b">' +
        (a.runAfter && a.runAfter.length ? "after: " + esc(a.runAfter.join(", ").replace(/_/g, " ")) : "↓") + '</div>';
      out +=
        '<div style="border:1px solid #3c3c3c;border-left:4px solid ' + borderCol + ';border-radius:4px;padding:7px 10px;background:' + bgCol + '">' +
          '<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">' +
            '<span style="font-weight:600;color:#e5e5e5">' + (a.isBranch ? "⑂ " : "▸ ") + esc(a.name.replace(/_/g, " ")) + '</span>' +
            '<span style="display:flex;gap:4px;flex-wrap:wrap">' +
              '<span class="badge">' + esc(a.type) + '</span>' +
              (a.connector && a.connector !== a.type ? '<span class="badge badge-blue">' + esc(a.connector) + '</span>' : "") +
              (a.operationId ? '<span class="badge badge-teal">' + esc(a.operationId) + '</span>' : "") +
              (a.childCount ? '<span class="badge badge-warn">' + a.childCount + ' nested</span>' : "") +
            '</span>' +
          '</div>' +
        '</div>';
    });
    out += "</div>";
    return out;
  }

  function renderErdSvg(sol) {
    const vts = sol.entities.filter((e) => e.isVirtual);
    const natives = sol.entities.filter((e) => !e.isVirtual);
    const flows = (sol.flows || []).filter((f) => !f.isSecondary);
    const app = sol.apps[0];
    const role = sol.roles[0];
    const ev = sol.envVars[0];
    const leftCards = 1 + (role ? 1 : 0) + (ev ? 1 : 0) + Math.min(flows.length, 3);
    const rows = Math.max(natives.length, vts.length, leftCards, 2);
    const h = Math.max(195, 48 + rows * 58);
    let svg = `<svg viewBox="0 0 860 ${h}" width="100%" style="max-width:860px;height:auto" xmlns="http://www.w3.org/2000/svg">`;
    svg += `<defs><marker id="ppArr" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 1 L8 5 L0 9 Z" fill="#c586c0"/></marker></defs>`;
    svg += `<rect x="18" y="24" width="215" height="52" rx="6" fill="#04395e" stroke="#3794ff" stroke-width="1.4"/>`;
    svg += `<text x="125" y="45" text-anchor="middle" fill="#fff" font-size="12" font-weight="700">${esc(app ? app.displayName : sol.uniqueName)}</text>`;
    svg += `<text x="125" y="62" text-anchor="middle" fill="#9cdcfe" font-size="10">Model-Driven App · ${esc(sol.prefix)}_</text>`;
    let leftY = 92;
    if (role) {
      svg += `<rect x="18" y="${leftY}" width="215" height="36" rx="4" fill="#252526" stroke="#73c991" stroke-width="1.1"/>`;
      svg += `<text x="125" y="${leftY + 22}" text-anchor="middle" fill="#73c991" font-size="10">Role: ${esc(role.name.slice(0, 34))}</text>`;
      leftY += 46;
    }
    if (ev) {
      svg += `<rect x="18" y="${leftY}" width="215" height="34" rx="4" fill="#252526" stroke="#cca700" stroke-width="1"/>`;
      svg += `<text x="125" y="${leftY + 21}" text-anchor="middle" fill="#dcdcaa" font-size="10">EnvVar: ${esc(ev.schemaName)} = ${esc(ev.defaultValue)}</text>`;
      leftY += 44;
    }
    flows.slice(0, 3).forEach((fl) => {
      svg += `<rect x="18" y="${leftY}" width="215" height="36" rx="4" fill="#182534" stroke="#3794ff" stroke-width="1.2"/>`;
      svg += `<text x="125" y="${leftY + 22}" text-anchor="middle" fill="#75beff" font-size="10">⚡ ${esc(fl.flowKind)}: ${esc(fl.name.slice(0, 26))}</text>`;
      if (natives.length) {
        svg += `<line x1="233" y1="${leftY + 18}" x2="296" y2="62" stroke="#3794ff" stroke-width="1.1" stroke-dasharray="3 3" marker-end="url(#ppArr)"/>`;
      }
      leftY += 44;
    });
    natives.forEach((ent, i) => {
      const y = 38 + i * 64;
      svg += `<line x1="233" y1="54" x2="296" y2="${y + 24}" stroke="#c586c0" stroke-width="1.4" marker-end="url(#ppArr)"/>`;
      svg += `<rect x="300" y="${y}" width="235" height="50" rx="5" fill="#252526" stroke="#c586c0" stroke-width="1.3"/>`;
      svg += `<text x="312" y="${y + 20}" fill="#fff" font-size="11.5" font-weight="600">${esc(ent.displayName)}</text>`;
      svg += `<text x="312" y="${y + 37}" fill="#9e9e9e" font-size="9.8">${esc(ent.logicalName)} · ${ent.attributes.length} cols · ${ent.viewCount} views</text>`;
    });
    vts.forEach((vt, i) => {
      const y = 38 + i * 74;
      svg += `<path d="M 233 36 Q 412 2 586 ${y + 20}" fill="none" stroke="#4ec9b0" stroke-width="1.5" stroke-dasharray="4 3" marker-end="url(#ppArr)"/>`;
      svg += `<rect x="590" y="${y}" width="250" height="54" rx="5" fill="#172c2a" stroke="#4ec9b0" stroke-width="1.5"/>`;
      svg += `<text x="602" y="${y + 21}" fill="#4ec9b0" font-size="11.5" font-weight="700">⇄ ${esc(vt.logicalName)}</text>`;
      svg += `<text x="602" y="${y + 39}" fill="#cccccc" font-size="9.8">Live F&amp;O Virtual Table (Zero Data Copy)</text>`;
    });
    svg += "</svg>";
    return svg;
  }

  const PP_ICONS = {
    designer: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M2 2h12v12H2V2zm1.2 2.4V13h9.6V4.4H3.2zm1.3 1.4h7v1.5h-7V5.8zm0 2.7h3.2v3.2H4.5V8.5zm4.3 0H11.5v3.2H8.8V8.5z"/></svg>',
    metadata: '<svg viewBox="0 0 16 16" fill="#3794ff"><path d="M8 1.8c3.6 0 6 1.1 6 2.5v7.4c0 1.4-2.4 2.5-6 2.5s-6-1.1-6-2.5V4.3c0-1.4 2.4-2.5 6-2.5zm0 1.2c-2.8 0-4.7.7-4.7 1.3S5.2 5.6 8 5.6s4.7-.7 4.7-1.3S10.8 3 8 3zm-4.7 3.1v2.1c0 .6 1.9 1.3 4.7 1.3s4.7-.7 4.7-1.3V6.1c-1.1.6-2.8.9-4.7.9s-3.6-.3-4.7-.9z"/></svg>',
    translations: '<svg viewBox="0 0 16 16" fill="#ce9178"><path d="M2 2h5.5l6.5 6.5-5.5 5.5L2 7.5V2zm3 2.5a1 1 0 1 0 0 2 1 1 0 0 0 0-2z"/></svg>',
    ribbon: '<svg viewBox="0 0 16 16" fill="#dcdcaa"><path d="M1.5 3.5h13v3h-13v-3zm1 4.5h4.5v5.5H2.5V8zm6 0H14v2.2H8.5V8zm0 3.3H14v2.2H8.5v-2.2z"/></svg>',
    procode: '<svg viewBox="0 0 16 16" fill="#c586c0"><path d="M5.4 4.2L1.6 8l3.8 3.8 1-1L3.6 8l2.8-2.8-1-1zm5.2 0l-1 1L12.4 8l-2.8 2.8 1 1L14.4 8l-3.8-3.8zM9 2.5L6.8 13.5l1.2.2L10.2 2.7 9 2.5z"/></svg>',
    query: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M2 3h12v1.6H2V3zm0 4h8v1.6H2V7zm0 4h5v1.6H2V11zm9.2-2.2l3.3 2.7-3.3 2.7V8.8z"/></svg>',
    request: '<svg viewBox="0 0 16 16" fill="#75beff"><path d="M2 3.5h12v9H2v-9zm1.2 1.2v6.6h9.6V4.7H3.2zm1.5 1.5l2.3 1.8-2.3 1.8v-3.6zm3.3 2.5h3.5v1.1H8V8.7z"/></svg>',
    codegen: '<svg viewBox="0 0 16 16" fill="#c586c0"><path d="M8 1.5l5.5 3.2v6.6L8 14.5l-5.5-3.2V4.7L8 1.5zm0 1.4L3.8 5.3v5.4L8 13.1l4.2-2.4V5.3L8 2.9z"/></svg>',
    explorer: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M8 1.5L14.5 5v6L8 14.5 1.5 11V5L8 1.5zm0 1.3L2.8 5.6 8 8.4l5.2-2.8L8 2.8z"/></svg>',
    traces: '<svg viewBox="0 0 16 16" fill="#f14c4c"><path d="M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2zm-.7 3h1.4v4H7.3V5zm0 5.2h1.4v1.4H7.3v-1.4z"/></svg>',
    layers: '<svg viewBox="0 0 16 16" fill="#cca700"><path d="M8 2L14 5.5 8 9 2 5.5 8 2zm0 8.5L13.2 7.5 14 8l-6 3.5L2 8l.8-.5L8 10.5zm0 2.5l5.2-3 .8.5L8 14 2 10.5l.8-.5L8 13z"/></svg>',
    envconns: '<svg viewBox="0 0 16 16" fill="#73c991"><path d="M6.2 2.5L2.5 6.2a2.5 2.5 0 0 0 3.5 3.5l1.2-1.2-.9-.9-1.2 1.2a1.2 1.2 0 1 1-1.7-1.7l3.7-3.7a1.2 1.2 0 1 1 1.7 1.7l-.7.7.9.9.7-.7a2.5 2.5 0 0 0-3.5-3.5zm3.6 3.8l-1.2 1.2.9.9 1.2-1.2a1.2 1.2 0 1 1 1.7 1.7l-3.7 3.7a1.2 1.2 0 1 1-1.7-1.7l.7-.7-.9-.9-.7.7a2.5 2.5 0 1 0 3.5 3.5l3.7-3.7a2.5 2.5 0 0 0-3.5-3.5z"/></svg>',
    security: '<svg viewBox="0 0 16 16" fill="#73c991"><path d="M8 1.5L13.5 3.8v4.1c0 3.4-2.3 5.8-5.5 6.8-3.2-1-5.5-3.4-5.5-6.8V3.8L8 1.5zm0 1.4L3.8 4.7v3.2c0 2.6 1.7 4.5 4.2 5.4 2.5-.9 4.2-2.8 4.2-5.4V4.7L8 2.9z"/></svg>',
    flows: '<svg viewBox="0 0 16 16" fill="#3794ff"><path d="M2.5 3h5l2 3.5-2 3.5h-5l2-3.5-2-3.5zm6.5 3h4.5l1.5 3.5-1.5 3.5H9l1.5-3.5L9 6z"/></svg>',
    flows_design: '<svg viewBox="0 0 16 16" fill="#3794ff"><path d="M2.5 3h5l2 3.5-2 3.5h-5l2-3.5-2-3.5zm6.5 3h4.5l1.5 3.5-1.5 3.5H9l1.5-3.5L9 6z"/></svg>',
    auth: '<svg viewBox="0 0 16 16" fill="#9cdcfe"><path d="M8 2a3 3 0 1 1 0 6 3 3 0 0 1 0-6zm-5 11.5c0-2.5 2.2-4.2 5-4.2s5 1.7 5 4.2V14H3v-.5z"/></svg>',
    alm: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M13.4 4.3L6.5 11.2 2.6 7.3 4 5.9l2.5 2.5 5.5-5.5 1.4 1.4z"/></svg>',
    table: '<svg viewBox="0 0 16 16" fill="#c586c0"><path d="M2 2.5h12v11H2v-11zm1.2 2.5v2h4.2V5H3.2zm5.4 0v2h4.2V5H8.6zM3.2 8.2v2h4.2v-2H3.2zm5.4 0v2h4.2v-2H8.6z"/></svg>',
    vtable: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M2 2.5h12v11H2v-11zm1.2 2.5v2h4.2V5H3.2zm5.4 0v2h4.2V5H8.6zM3.2 8.2v2h4.2v-2H3.2zm5.4 0v2h4.2v-2H8.6z"/></svg>',
    agents: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M8 1.5a2 2 0 0 1 2 2v.6h2.5A1.5 1.5 0 0 1 14 5.6v5.9a1.5 1.5 0 0 1-1.5 1.5h-9A1.5 1.5 0 0 1 2 11.5V5.6a1.5 1.5 0 0 1 1.5-1.5H6v-.6a2 2 0 0 1 2-2zm-2.3 5a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 0 0 0-2.2zm4.6 0a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 0 0 0-2.2zm-4.1 3.7h3.6v1H6.2v-1z"/></svg>',
    pages: '<svg viewBox="0 0 16 16" fill="#75beff"><path d="M8 1.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13zm0 1.2c1.1 0 2.1 2 2.3 4.7H5.7C5.9 4.7 6.9 2.7 8 2.7zM3 8.6h2.7c.1 1.7.6 3.2 1.3 4.2A5.3 5.3 0 0 1 3 8.6zm5 4.7c-1.1 0-2.1-2-2.3-4.7h4.6c-.2 2.7-1.2 4.7-2.3 4.7zm1-0.5c.7-1 1.2-2.5 1.3-4.2H13a5.3 5.3 0 0 1-4 4.2z"/></svg>',
    connectors: '<svg viewBox="0 0 16 16" fill="#dcdcaa"><path d="M9.5 1.5L4 8.5h4.2L6.5 14.5 12 7.5H7.8l1.7-6z"/></svg>',
    governance: '<svg viewBox="0 0 16 16" fill="#cca700"><path d="M8 1.5L14 4.5v4c0 3.3-2.5 5.6-6 6.5-3.5-.9-6-3.2-6-6.5v-4L8 1.5zm-.8 8.7l4.1-4.1-1-1-3.1 3.1-1.5-1.5-1 1 2.5 2.5z"/></svg>',
  };

  function getPpGroupForTab(subId) {
    if (["query", "request", "codegen"].includes(subId)) return "query";
    if (["explorer", "traces", "layers", "envconns", "security", "flows", "governance", "auth", "alm"].includes(subId)) return "ops";
    return "design";
  }

  function renderPowerPlatformSidebar(ctx, groups, sols, sol, rerender) {
    const treeEl = document.getElementById("pp-side-tree");
    const filterEl = document.getElementById("pp-side-filter");
    const titleEl = document.querySelector("#pp-sidebar .side-titlebar span");
    if (!treeEl) return;
    if (filterEl && !filterEl.dataset.bound) {
      filterEl.dataset.bound = "1";
      filterEl.addEventListener("input", (e) => {
        st.ppSideFilter = e.target.value;
        renderPowerPlatformSidebar(ctx, groups, sols, sol, rerender);
      });
    }
    const activeGroupId = getPpGroupForTab(st.ppSubTab);
    const activeGroup = groups.find((g) => g.id === activeGroupId) || groups[0];
    if (titleEl) titleEl.textContent = `PP · ${activeGroup.label}`;

    const q = (st.ppSideFilter || "").trim().toLowerCase();
    let html = "";

    // Show Solution Switcher & Solution Tables ONLY inside the Solutions & Design sidebar (not duplicated in Query or Live Ops!)
    if (activeGroupId === "design") {
      if (sols.length > 1) {
        html += '<div style="padding:6px 8px 2px"><select class="vsc-input" id="pp-sol-switch" aria-label="Active Dataverse Solution">' +
          sols.map((s) => '<option value="' + esc(s.uniqueName) + '"' + (sol && s.uniqueName === sol.uniqueName ? " selected" : "") + ">" + esc(s.uniqueName) + (s.hasCdsProj ? " [.cdsproj]" : "") + "</option>").join("") +
        "</select></div>";
      }
      if (sol) {
        const matchedEnts = (sol.entities || []).filter((e) =>
          !q || e.displayName.toLowerCase().includes(q) || e.logicalName.toLowerCase().includes(q)
        );
        const matchedFlows = (sol.flows || []).filter((f) =>
          !q || f.name.toLowerCase().includes(q) || f.flowKind.toLowerCase().includes(q) || (f.workflowId || "").toLowerCase().includes(q)
        );
        if (matchedEnts.length || matchedFlows.length || !q) {
          html += `<div class="pp-sec-label">Solution · ${esc(sol.uniqueName)}${sol.hasCdsProj ? " (.cdsproj)" : ""}</div>`;
          for (const e of matchedEnts) {
            const isEntSelected = st.ppSubTab === "designer" && (st.ppSelectedEntity || sol.entities[0]?.logicalName) === e.logicalName;
            // Subtle dot indicator on selected table — NEVER double-highlight with .active!
            html += `<button class="pp-nav-row" data-pp-side-ent="${esc(e.logicalName)}" style="${isEntSelected ? "color:#ffffff;background:rgba(255,255,255,0.05)" : ""}">` +
              `<span class="pp-ico">${e.isVirtual ? PP_ICONS.vtable : PP_ICONS.table}</span>` +
              `<span class="pp-lbl">${esc(e.displayName)}</span>` +
              `<span class="pp-cnt">${isEntSelected ? '<span style="color:#4ec9b0">●</span> ' : ""}${e.isVirtual ? "Virtual" : e.attributes.length + "c"}</span></button>`;
          }
          for (const f of matchedFlows) {
            const fKey = f.workflowId || f.fileName;
            const isFlSelected = st.ppSubTab === "flows_design" && st.ppSelectedFlowKey === fKey;
            html += `<button class="pp-nav-row" data-pp-side-flow="${esc(fKey)}" style="${isFlSelected ? "color:#ffffff;background:rgba(255,255,255,0.05)" : ""}" title="${esc(f.name + " (" + f.flowKind + " Flow)")}">` +
              `<span class="pp-ico">${PP_ICONS.flows_design}</span>` +
              `<span class="pp-lbl">${esc(f.name)}</span>` +
              `<span class="pp-cnt">${isFlSelected ? '<span style="color:#3794ff">●</span> ' : ""}${esc(f.flowKind)}</span></button>`;
          }
        }
      }
    }

    // Show ONLY the active Activity Bar group's tools (or search across all groups when filtering!)
    const visibleGroups = q ? groups : [activeGroup];
    for (const g of visibleGroups) {
      const items = g.tabs.filter((t) => !q || t.label.toLowerCase().includes(q) || g.label.toLowerCase().includes(q));
      if (!items.length) continue;
      html += `<div class="pp-sec-label">${esc(g.label)}</div>`;
      for (const t of items) {
        const isAct = st.ppSubTab === t.id;
        html += `<button class="pp-nav-row${isAct ? " active" : ""}" data-pp-sub="${t.id}">` +
          `<span class="pp-ico">${PP_ICONS[t.id] || PP_ICONS.explorer}</span>` +
          `<span class="pp-lbl">${esc(t.label)}</span></button>`;
      }
    }

    treeEl.innerHTML = html || '<div style="padding:10px;color:#8b8b8b">No matching Power Platform tools.</div>';
    document.getElementById("pp-sol-switch")?.addEventListener("change", (e) => {
      st.ppSelectedSolution = e.target.value;
      st.ppSelectedEntity = "";
      st.ppSelectedFlowKey = "";
      st.flowCatalog = null;
      st.flowCatalogDetail = null;
      rerender();
    });
    treeEl.querySelectorAll("[data-pp-sub]").forEach((b) => b.addEventListener("click", () => {
      st.ppSubTab = b.dataset.ppSub;
      rerender();
    }));
    treeEl.querySelectorAll("[data-pp-side-ent]").forEach((b) => b.addEventListener("click", () => {
      st.ppSelectedEntity = b.dataset.ppSideEnt;
      st.ppSubTab = "designer";
      rerender();
    }));
    treeEl.querySelectorAll("[data-pp-side-flow]").forEach((b) => b.addEventListener("click", () => {
      st.ppSelectedFlowKey = b.dataset.ppSideFlow;
      st.ppSubTab = "flows_design";
      rerender();
    }));
  }

  // =========================================================================
  // POWER PLATFORM STUDIO — ALL STANDALONE TOOLS + COPILOT STUDIO + GOVERNANCE
  // =========================================================================
  function renderPowerPlatformStudio(ctx) {
    const { editorEl, data, api, setStatus, askChat, reloadAll, iconHtml } = ctx;
    const isProtected = Boolean(data?.activeEnv?.isProtected);
    const lockReason = data?.activeEnv?.protectionReason || "Protected environment";
    const lockAttr = isProtected ? ` disabled title="${esc("Blocked by Read-Only Safety Lock: " + lockReason)}"` : "";
    if (isProtected) {
      st.reqAllowWrite = false;
      if (st.reqMethod !== "GET") st.reqMethod = "GET";
    }
    if (data.fetchXmlResult && !st.queryResult) st.queryResult = data.fetchXmlResult;
    const sols = data.powerPlatform?.solutions || [];
    const sol = (st.ppSelectedSolution ? sols.find((s) => s.uniqueName === st.ppSelectedSolution) : null) || sols[0];

    const groups = [
      {
        id: "design",
        label: "Solutions & Design",
        tabs: [
          { id: "designer", label: "MDA Designer & ERD" },
          { id: "agents", label: "Copilot Studio Agents" },
          { id: "flows_design", label: "Flows (Cloud & Agent)" },
          { id: "metadata", label: "Metadata Browser" },
          { id: "pages", label: "Power Pages & Code Apps" },
          { id: "connectors", label: "Connectors & AI Prompts" },
          { id: "translations", label: "Translations" },
          { id: "ribbon", label: "Ribbon & Web Resources" },
          { id: "procode", label: "PCF · Canvas · GenPage" },
        ],
      },
      {
        id: "query",
        label: "Query & Code",
        tabs: [
          { id: "query", label: "FetchXML & SQL Studio" },
          { id: "request", label: "Request Studio (REST)" },
          { id: "codegen", label: "Codegen (C# / TS)" },
        ],
      },
      {
        id: "ops",
        label: "Live Ops & Security",
        tabs: [
          { id: "explorer", label: "Live Dataverse Explorer" },
          { id: "traces", label: "Plug-in Trace Logs" },
          { id: "layers", label: "Solution Layers & Deps" },
          { id: "envconns", label: "Env Vars & Connections" },
          { id: "security", label: "Security Role Matrix" },
          { id: "flows", label: "Cloud Flow Runs" },
          { id: "governance", label: "Governance, Pipelines & Seed" },
          { id: "auth", label: "PAC Auth & Envs" },
          { id: "alm", label: "Solution ALM" },
        ],
      },
    ];

    const rerender = () => renderPowerPlatformStudio(ctx);
    renderPowerPlatformSidebar(ctx, groups, sols, sol, rerender);
    syncPpActivitySelection();
    const activeTabMeta = groups.flatMap((g) => g.tabs).find((t) => t.id === st.ppSubTab) || groups[0].tabs[0];
    let body = "";

    // --- SUB-TAB: MDA DESIGNER ---
    if (st.ppSubTab === "designer") {
      if (!sol) {
        body = '<div class="pp-card"><div class="pp-card-body" style="color:#8b8b8b">No unpacked Power Platform solutions found under <code>src/power-platform/solutions/</code>.</div></div>';
      } else {
        if (!st.ppSelectedEntity && sol.entities.length) st.ppSelectedEntity = sol.entities[0].logicalName;
        const activeEnt = sol.entities.find((e) => e.logicalName === st.ppSelectedEntity) || sol.entities[0];
        const mainForm = activeEnt?.forms?.[0];
        const customCount = sol.entities.filter((e) => !e.isVirtual).length;
        const vtCount = sol.entities.filter((e) => e.isVirtual).length;
        body =
          '<div class="pp-kpi-grid">' +
            '<div class="pp-kpi"><div class="k-val">v' + esc(sol.version) + '</div><div class="k-lbl">' + esc(sol.uniqueName) + '</div></div>' +
            '<div class="pp-kpi purple"><div class="k-val">' + customCount + '</div><div class="k-lbl">Custom Tables</div></div>' +
            '<div class="pp-kpi"><div class="k-val">' + vtCount + '</div><div class="k-lbl">F&amp;O Virtual Tables</div></div>' +
            '<div class="pp-kpi blue"><div class="k-val">' + sol.apps.length + '</div><div class="k-lbl">Model-Driven Apps</div></div>' +
            '<button type="button" class="pp-kpi blue" id="btn-kpi-flows" style="text-align:left;cursor:pointer" title="Open Flows (Cloud &amp; Agent)"><div class="k-val">' + (sol.flows || []).length + '</div><div class="k-lbl">Solution Flows</div></button>' +
            '<div class="pp-kpi gold"><div class="k-val">' + sol.roles.length + ' / ' + sol.envVars.length + '</div><div class="k-lbl">Roles · Env Vars</div></div>' +
          '</div>' +
          '<div class="pp-card"><div class="pp-card-head"><span>Same-UDE Solution Relationship Diagram (' + esc(sol.publisher) + ' · ' + esc(sol.prefix) + '_)</span><span class="badge badge-teal">Zero-Copy Virtual Bridge</span></div>' +
          '<div class="erd-wrap" style="padding:12px">' + renderErdSvg(sol) + "</div></div>" +
          '<div class="pp-card"><div class="pp-card-head"><span>Table, Form &amp; View Designer — ' + esc(activeEnt ? activeEnt.displayName : "No Table") + '</span><span style="display:flex;gap:4px;flex-wrap:wrap">' +
          sol.entities.map((e) => '<button class="tb-btn' + (activeEnt && e.logicalName === activeEnt.logicalName ? " active" : "") + '" data-pp-ent="' + esc(e.logicalName) + '">' + esc(e.displayName) + (e.isVirtual ? " (Virtual)" : "") + "</button>").join("") +
          '</span></div><div class="pp-card-body">' +
          (activeEnt
            ? '<div class="grid-2"><div>' +
                '<div style="font-weight:600;color:#fff;margin-bottom:6px">Columns (' + (activeEnt.isVirtual ? activeEnt.virtualColumns.length + " projected" : activeEnt.attributes.length + " custom") + ')</div>' +
                (activeEnt.isVirtual
                  ? '<div style="display:flex;flex-wrap:wrap;gap:5px;margin-bottom:10px">' + activeEnt.virtualColumns.map((c) => '<span class="badge badge-teal">' + esc(c) + "</span>").join("") + "</div>"
                  : '<div class="tbl-wrap" style="margin-bottom:10px"><table class="vsc-tbl"><thead><tr><th>Logical Name</th><th>Display Name</th><th>Type</th></tr></thead><tbody>' +
                    activeEnt.attributes.map((a) => "<tr><td><code>" + esc(a.logicalName) + "</code></td><td>" + esc(a.displayName) + "</td><td>" + esc(a.type) + (a.required ? " *" : "") + "</td></tr>").join("") + "</tbody></table></div>") +
                '<div style="font-weight:600;color:#fff;margin-bottom:6px">Saved Views (' + (activeEnt.views || []).length + ')</div>' +
                '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>View Name</th><th>Columns</th><th></th></tr></thead><tbody>' +
                (activeEnt.views || []).map((v, idx) =>
                  "<tr><td><strong>" + esc(v.name) + "</strong>" + (v.isDefault ? ' <span class="badge badge-blue">Default</span>' : "") + "</td><td><code>" + esc(v.columns.slice(0, 5).join(", ")) + '</code></td><td>' +
                  (v.fetchXml ? '<button class="tb-btn primary" data-run-view="' + idx + '">Run FetchXML</button>' : "") + "</td></tr>"
                ).join("") + "</tbody></table></div></div>" +
                '<div style="border:1px solid #3c3c3c;border-radius:3px;overflow:hidden;background:#ffffff;color:#201f1e">' +
                  '<div style="background:#002050;color:#fff;padding:6px 12px;font-size:12px;font-weight:600;display:flex;justify-content:space-between"><span>Dynamics 365 · ' + esc(sol.apps[0]?.displayName || "Model-Driven App") + '</span><span style="opacity:0.8">UCI Form Preview</span></div>' +
                  '<div style="background:#f3f2f1;border-bottom:1px solid #e1dfdd;padding:5px 12px;font-size:11.5px;color:#323130;display:flex;gap:14px"><strong>+ New</strong><span>Save</span><span>Refresh</span><span>Delete</span></div>' +
                  '<div style="padding:12px 14px">' +
                    '<div style="font-size:17px;font-weight:600;margin-bottom:8px">' + esc(activeEnt.displayName) + (mainForm ? ' <span style="font-size:11.5px;color:#605e5c;font-weight:400">(' + esc(mainForm.name) + ')</span>' : "") + "</div>" +
                    (mainForm && mainForm.fields.length
                      ? mainForm.fields.map((f) => '<div style="display:grid;grid-template-columns:42% 58%;align-items:center;margin-bottom:7px;font-size:12px"><span style="color:#605e5c">' + esc(f.label) + '</span><div style="border:1px solid #8a8886;border-radius:2px;padding:3px 7px;color:#605e5c;font-family:Consolas,monospace;font-size:11px;background:#faf9f8">' + esc(f.dataField) + "</div></div>").join("")
                      : '<div style="color:#605e5c;font-size:12px">Virtual Table grid view — projected live from F&amp;O:<br><br>' + activeEnt.virtualColumns.map((c) => '<span style="display:inline-block;margin:2px;padding:2px 6px;background:#deecf9;color:#0078d4;border-radius:2px;font-family:Consolas,monospace;font-size:11px">' + esc(c) + "</span>").join("") + "</div>") +
                  "</div></div></div>"
            : '<div style="color:#8b8b8b">Empty solution skeleton — add custom or virtual tables to design forms &amp; views.</div>') +
          "</div></div>";
      }
    }

    // --- 1. LIVE DATAVERSE METADATA BROWSER ---
    else if (st.ppSubTab === "metadata") {
      const md = st.metaDetail;
      body =
        '<div class="vsc-section card-fill"><div class="vsc-sec-head"><span>Live Dataverse Metadata Browser (EntityDefinitions · Choices · Relationships · Polymorphic Lookups · Keys)</span></div><div class="vsc-sec-body card-body-fill">' +
          '<form id="pp-meta-form" style="display:flex;gap:6px;margin-bottom:10px;flex-shrink:0;flex-wrap:wrap;align-items:center">' +
            '<input class="vsc-input" id="pp-meta-q" style="flex:1;min-width:170px;max-width:300px" value="' + esc(st.metaFilter.startsWith("__") ? "" : st.metaFilter) + '" placeholder="Search tables (e.g. account, mserp_, std_)…" />' +
            '<button class="tb-btn primary" id="btn-load-meta" type="submit">Load Live Tables</button>' +
            '<button class="tb-btn' + (st.metaFilter === "__workspace__" ? " active" : "") + '" type="button" data-meta-chip="__workspace__">My Unmanaged</button>' +
            '<button class="tb-btn' + (st.metaFilter === "__virtual__" ? " active" : "") + '" type="button" data-meta-chip="__virtual__">F&amp;O Virtual (mserp_)</button>' +
            '<button class="tb-btn' + (st.metaFilter === "__standard__" ? " active" : "") + '" type="button" data-meta-chip="__standard__">Standard</button>' +
            '<button class="tb-btn' + (!st.metaFilter ? " active" : "") + '" type="button" data-meta-chip="">All</button>' +
          "</form>" +
          '<div class="grid-master-fill">' +
            '<div class="master-list-scroll">' +
              (!st.metaTables
                ? '<div style="padding:12px;color:#8b8b8b">Click <strong>Load Live Tables</strong> (or a quick filter chip above) to browse live Dataverse EntityDefinitions.</div>'
                : !st.metaTables.ok
                ? '<div style="padding:12px;color:#f14c4c">' + esc(st.metaTables.error) + "</div>"
                : '<table class="list-tbl"><thead><tr><th>Table (' + st.metaTables.total + ')</th><th style="width:76px;text-align:right">Kind</th></tr></thead><tbody>' +
                  st.metaTables.tables.map((t) => {
                    const kind = t.kind || (t.isVirtual ? "Virtual" : t.isWorkspace ? "Unmanaged" : t.isCustom ? "Managed" : "Standard");
                    const bCls = kind === "Unmanaged" ? "badge-blue" : kind === "Virtual" ? "badge-teal" : kind === "Standard" ? "badge-ok" : "";
                    return '<tr style="cursor:pointer" class="' + (md?.entity?.logicalName === t.logicalName ? "selected" : "") + '" data-meta-tbl="' + esc(t.logicalName) + '" title="' + esc(t.displayName + " (" + t.logicalName + ")") + '">' +
                      '<td><span class="list-title">' + esc(t.displayName) + '</span><span class="list-sub">' + esc(t.logicalName) + '</span></td>' +
                      '<td style="text-align:right"><span class="badge ' + bCls + '">' + esc(kind === "Unmanaged" ? "Custom" : kind) + '</span></td></tr>';
                  }).join("") + "</tbody></table>") +
            "</div>" +
            '<div class="master-detail-scroll">' +
              (!md
                ? '<div style="color:#8b8b8b;padding:12px">Select any table on the left to inspect all Columns, Choices (OptionSets), 1:N / N:1 / N:N Relationships, Polymorphic Lookups, and Alternate Keys.</div>'
                : !md.ok
                ? '<div style="color:#f14c4c;padding:10px">' + esc(md.error) + "</div>"
                : '<div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px;margin-bottom:8px">' +
                    '<div style="min-width:0"><strong style="color:#fff;font-size:14px">' + esc(md.entity.displayName) + '</strong> <code>' + esc(md.entity.logicalName) + '</code> · Set: <code>' + esc(md.entity.entitySetName) + '</code></div>' +
                    '<div style="display:flex;gap:6px;flex-shrink:0"><button class="tb-btn primary" id="btn-meta-to-sql">Query in SQL</button><button class="tb-btn" id="btn-meta-to-ts">Gen TS Types</button></div>' +
                  '</div>' +
                  '<div style="font-size:11.5px;color:#9e9e9e;margin-bottom:8px;word-break:break-word">PK: <code>' + esc(md.entity.primaryId) + '</code> · Primary Name: <code>' + esc(md.entity.primaryName) + '</code> · Ownership: ' + esc(md.entity.ownership) + ' · Audit: ' + (md.entity.auditEnabled ? "On" : "Off") + ' · ChangeTracking: ' + (md.entity.changeTracking ? "On" : "Off") + "</div>" +
                  '<div style="font-weight:600;color:#fff;margin-bottom:4px">Attributes (' + md.attributes.length + ')</div>' +
                  '<div class="tbl-wrap" style="max-height:clamp(220px,42vh,520px);overflow-y:auto;border:1px solid #3c3c3c;margin-bottom:12px"><table class="vsc-tbl"><thead><tr><th>Logical Name</th><th>Display Name</th><th>Type</th><th>Choices / Lookups</th></tr></thead><tbody>' +
                  md.attributes.slice(0, 150).map((a) =>
                    "<tr><td><code>" + esc(a.logicalName) + "</code>" + (a.isCustom ? ' <span class="badge badge-blue">C</span>' : "") + "</td><td>" + esc(a.displayName) + "</td><td>" + esc(a.type) + (a.required === "ApplicationRequired" ? " *" : "") + "</td><td>" +
                    (a.choices ? a.choices.options.slice(0, 5).map((o) => '<span class="badge">' + o.value + "=" + esc(o.label) + "</span>").join(" ") : "") +
                    (a.isPolymorphic ? '<span class="badge badge-teal">Polymorphic</span> ' : "") +
                    (a.lookupTargets.length ? "→ <code>" + esc(a.lookupTargets.slice(0, 4).join(", ")) + "</code>" : "") +
                    "</td></tr>"
                  ).join("") + "</tbody></table></div>" +
                  '<div class="grid-3" style="font-size:11.5px;padding-bottom:10px">' +
                    '<div style="border:1px solid #333;border-radius:4px;padding:8px;background:#1e1e1e"><strong style="color:#fff">N:1 Lookups (' + md.manyToOne.length + ')</strong><div style="margin-top:4px;line-height:1.6">' + (md.manyToOne.length ? md.manyToOne.slice(0, 20).map((r) => '<div style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="' + esc(r.field + " → " + r.target) + '"><code>' + esc(r.field) + "</code> → " + esc(r.target) + "</div>").join("") : '<span style="color:#8b8b8b">None</span>') + "</div></div>" +
                    '<div style="border:1px solid #333;border-radius:4px;padding:8px;background:#1e1e1e"><strong style="color:#fff">1:N Children (' + md.oneToMany.length + ')</strong><div style="margin-top:4px;line-height:1.6">' + (md.oneToMany.length ? md.oneToMany.slice(0, 20).map((r) => '<div style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="' + esc(r.target + "." + r.field) + '">' + esc(r.target) + ".<code>" + esc(r.field) + "</code></div>").join("") : '<span style="color:#8b8b8b">None</span>') + "</div></div>" +
                    '<div style="border:1px solid #333;border-radius:4px;padding:8px;background:#1e1e1e"><strong style="color:#fff">N:N (' + md.manyToMany.length + ") · Keys (" + md.keys.length + ')</strong><div style="margin-top:4px;line-height:1.6">' +
                      md.keys.map((k) => '<div><span class="badge badge-teal">Key</span> ' + esc(k.logicalName) + ": <code>" + esc(k.attributes.join(",")) + "</code></div>").join("") +
                      md.manyToMany.slice(0, 12).map((r) => '<div style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap"><code>' + esc(r.intersect) + "</code></div>").join("") +
                      (!md.keys.length && !md.manyToMany.length ? '<span style="color:#8b8b8b">None</span>' : "") +
                    "</div></div>" +
                  "</div>") +
            "</div>" +
          "</div></div></div>";
    }

    // --- 2. PLUG-IN TRACE LOG VIEWER ---
    else if (st.ppSubTab === "traces") {
      const tr = st.traces;
      const sel = tr?.logs?.find((l) => l.id === st.selectedTraceId) || tr?.logs?.[0];
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Dataverse Plug-in Trace Log Viewer (plugintracelogs)</span>' +
        '<div style="display:flex;gap:6px;align-items:center">' +
          '<input class="vsc-input" id="pp-tr-q" style="width:200px" value="' + esc(st.traceFilter) + '" placeholder="Filter class, msg, entity…" />' +
          '<label style="font-size:11.5px;display:flex;gap:4px;align-items:center"><input type="checkbox" id="pp-tr-err"' + (st.traceErrorsOnly ? " checked" : "") + '/> Errors Only</label>' +
          '<button class="tb-btn primary" id="btn-load-traces">Refresh Traces</button>' +
        '</div></div><div class="vsc-sec-body">' +
        (!tr
          ? '<div style="color:#8b8b8b">Click <strong>Refresh Traces</strong> to inspect live Dataverse plug-in execution traces, durations, correlation chains, and exception stack traces.</div>'
          : !tr.ok
          ? '<div style="color:#f14c4c">' + esc(tr.error) + "</div>"
          : tr.logs.length === 0
          ? '<div style="color:#8b8b8b">0 plug-in trace log rows returned. (Tip: Enable Plug-in Trace Log = Exception or All in PPAC Settings → Auditing/Administration if needed.)</div>'
          : '<div class="tbl-wrap" style="margin-bottom:10px"><table class="vsc-tbl"><thead><tr><th>Time</th><th>Plug-in Type</th><th>Message / Entity</th><th>Mode</th><th>Depth</th><th>ms</th><th>Status</th></tr></thead><tbody>' +
            tr.logs.map((l) =>
              '<tr style="cursor:pointer" data-tr-id="' + esc(l.id) + '"><td>' + esc(l.createdOn.slice(0, 19).replace("T", " ")) + "</td><td><code>" + esc(l.typeName.slice(0, 48)) + "</code></td><td>" + esc(l.messageName) + " · <code>" + esc(l.entity) + "</code></td><td>" + esc(l.mode) + "</td><td>" + l.depth + "</td><td>" + l.durationMs + '</td><td><span class="badge ' + (l.hasError ? "badge-fail" : "badge-ok") + '">' + (l.hasError ? "ERROR" : "OK") + "</span></td></tr>"
            ).join("") + "</tbody></table></div>" +
            (sel
              ? '<div class="vsc-section" style="margin-bottom:0"><div class="vsc-sec-head"><span>Selected Trace: <code>' + esc(sel.typeName) + '</code> (Correlation: ' + esc(sel.correlationId) + ')</span>' +
                '<button class="tb-btn primary" id="btn-ask-trace">Ask Chat to Debug</button></div><div class="vsc-sec-body">' +
                (sel.exception ? '<div style="color:#f14c4c;font-weight:600;margin-bottom:4px">Exception Details</div><div class="code-scroll" style="max-height:150px;margin-bottom:8px">' + esc(sel.exception) + "</div>" : "") +
                '<div style="color:#9cdcfe;font-weight:600;margin-bottom:4px">Trace Message Block</div><div class="code-scroll" style="max-height:170px">' + esc(sel.trace || "(empty trace block)") + "</div></div></div>"
              : "")) +
        "</div></div>";
    }

    // --- 3. SOLUTION LAYERS & DEPENDENCY INSPECTOR ---
    else if (st.ppSubTab === "layers") {
      const ly = st.layers;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Solution Layers (msdyn_componentlayers) &amp; Dependency Analyzer</span>' +
        '<div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap">' +
          (ly?.solutions?.length
            ? '<select class="vsc-input" id="pp-ly-sol" style="width:230px">' + ly.solutions.map((s) => '<option value="' + esc(s.uniqueName) + '"' + (ly.selectedSolution?.uniqueName === s.uniqueName ? " selected" : "") + ">" + esc(s.friendlyName) + (s.managed ? "" : " (Unmanaged)") + "</option>").join("") + "</select>"
            : '<input class="vsc-input" id="pp-ly-sol" style="width:200px" value="' + esc(st.layersSolution) + '" placeholder="Solution name (optional)" />') +
          '<button class="tb-btn primary" id="btn-load-layers">Inspect Layers</button>' +
        '</div></div><div class="vsc-sec-body">' +
        (st.layerMsg ? '<div class="badge badge-teal" style="margin-bottom:8px">' + esc(st.layerMsg) + "</div>" : "") +
        (!ly
          ? '<div style="color:#8b8b8b">Click <strong>Inspect Layers</strong> to detect unmanaged <strong>Active Solution Layer</strong> overrides and delete dependencies before running ALM imports.</div>'
          : !ly.ok
          ? '<div style="color:#f14c4c">' + esc(ly.error) + "</div>"
          : '<div style="margin-bottom:8px">Solution: <strong>' + esc(ly.selectedSolution?.friendlyName) + "</strong> (<code>" + esc(ly.selectedSolution?.uniqueName) + "</code> · " + (ly.selectedSolution?.totalComponents || 0) + ' total components) · Active Layer Warnings: <span class="badge ' + (ly.activeLayerWarnings.length ? "badge-fail" : "badge-ok") + '">' + ly.activeLayerWarnings.length + "</span></div>" +
            '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Component</th><th>Type</th><th>Solution Layers (bottom → top)</th><th>Deps</th><th></th></tr></thead><tbody>' +
            ly.components.map((c) =>
              "<tr><td><code>" + esc(c.name) + "</code></td><td>" + esc(c.typeLabel) + "</td><td>" +
              (c.layers.length ? c.layers.map((l) => '<span class="badge ' + (l.solution.toLowerCase() === "active" ? "badge-fail" : "badge-blue") + '">' + l.order + ": " + esc(l.solution) + "</span>").join(" → ") : '<span style="color:#8b8b8b">—</span>') +
              "</td><td>" + c.dependencyCount + "</td><td>" +
              (c.hasActiveLayer ? '<button class="tb-btn" style="border-color:#f14c4c" data-rm-layer="' + esc(c.objectId) + '" data-rm-type="' + esc(c.layerComponentName) + '"' + lockAttr + '>Remove Active Layer</button>' : "") +
              "</td></tr>"
            ).join("") + "</tbody></table></div>") +
        "</div></div>";
    }

    // --- 4. ENVIRONMENT VARIABLES & CONNECTION REFERENCES MANAGER ---
    else if (st.ppSubTab === "envconns") {
      const ec = st.envConns;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Environment Variables &amp; Connection References Live Manager (Post-Copy UDE Checklist)</span>' +
        '<button class="tb-btn primary" id="btn-load-envconns">Refresh Live Bindings</button></div><div class="vsc-sec-body">' +
        (st.envMsg ? '<div class="badge badge-ok" style="margin-bottom:8px">' + esc(st.envMsg) + "</div>" : "") +
        (!ec
          ? '<div style="color:#8b8b8b">Click <strong>Refresh Live Bindings</strong> to inspect and update Environment Variable values and check Connection Reference binding health on your active UDE.</div>'
          : !ec.ok
          ? '<div style="color:#f14c4c">' + esc(ec.error) + "</div>"
          : '<div style="font-weight:600;color:#fff;margin-bottom:6px">Environment Variables (' + ec.envVars.length + ')</div>' +
            '<div class="tbl-wrap" style="margin-bottom:14px"><table class="vsc-tbl"><thead><tr><th>Schema Name</th><th>Type</th><th>Default</th><th>Live Current Value</th><th></th></tr></thead><tbody>' +
            ec.envVars.slice(0, 25).map((v, i) =>
              "<tr><td><code>" + esc(v.schemaName) + "</code>" + (v.managed ? "" : ' <span class="badge badge-teal">Unmanaged</span>') + "</td><td>" + esc(v.type) + "</td><td><code>" + esc(v.defaultValue) + '</code></td><td><input class="vsc-input" id="ev-val-' + i + '" value="' + esc(v.currentValue) + '" placeholder="(inherits default)"' + (isProtected ? " disabled" : "") + ' /></td><td><button class="tb-btn" data-save-ev="' + i + '"' + lockAttr + '>Save Live</button></td></tr>'
            ).join("") + "</tbody></table></div>" +
            '<div style="font-weight:600;color:#fff;margin-bottom:6px">Connection References (' + ec.connectionReferences.length + ')</div>' +
            '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Logical Name</th><th>Connector</th><th>Status</th><th>Connection ID</th></tr></thead><tbody>' +
            ec.connectionReferences.slice(0, 30).map((c) =>
              "<tr><td><strong>" + esc(c.displayName) + "</strong><br><code>" + esc(c.logicalName) + "</code></td><td><code>" + esc(c.connector) + '</code></td><td><span class="badge ' + (c.connectionId ? "badge-ok" : "badge-fail") + '">' + esc(c.status) + "</span></td><td><code>" + esc(c.connectionId || "—") + "</code></td></tr>"
            ).join("") + "</tbody></table></div>") +
        "</div></div>";
    }

    // --- 5. DATAVERSE REQUEST STUDIO (REST BUILDER) ---
    else if (st.ppSubTab === "request") {
      const r = st.reqResult;
      const snippet = buildRequestSnippet(st.reqCodeLang, st.reqMethod, st.reqPath, st.reqBody);
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Dataverse Request Studio / REST Builder (OData · Custom APIs · Actions · Functions)</span><span class="badge ' + (isProtected ? "badge-fail" : st.reqAllowWrite ? "badge-fail" : "badge-ok") + '">' + (isProtected ? "🔒 Read-Only Locked (GET Only)" : st.reqAllowWrite ? "Writes Unlocked (Human Confirm)" : "Read-Only GET Mode") + '</span></div><div class="vsc-sec-body">' +
          '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px">' +
            '<button class="tb-btn" data-req-preset="/WhoAmI">WhoAmI</button>' +
            '<button class="tb-btn" data-req-preset="/solutions?$select=uniquename,friendlyname,version&$filter=isvisible eq true&$top=10">Solutions</button>' +
            '<button class="tb-btn" data-req-preset="/customapis?$select=uniquename,displayname,bindingtype&$top=15">Custom APIs</button>' +
            '<button class="tb-btn" data-req-preset="/mserp_custcustomerv3entities?$select=mserp_customeraccount,mserp_organizationname&$filter=mserp_dataareaid eq \'usmf\'&$top=5">F&amp;O Virtual Customers</button>' +
            '<label style="margin-left:auto;font-size:11.5px;display:flex;gap:4px;align-items:center;color:' + (isProtected ? "#8b8b8b" : "#dcdcaa") + '"' + (isProtected ? ` title="${esc("Blocked by Read-Only Safety Lock: " + lockReason)}"` : "") + '><input type="checkbox" id="req-allow-w"' + (st.reqAllowWrite && !isProtected ? " checked" : "") + (isProtected ? " disabled" : "") + '/> Allow POST/PATCH/DELETE</label>' +
          "</div>" +
          '<form id="pp-req-form">' +
            '<div style="display:flex;gap:6px;margin-bottom:6px">' +
              '<select class="vsc-input" id="req-method" style="width:105px">' +
                ["GET", "POST", "PATCH", "DELETE"].map((m) => '<option value="' + m + '"' + (st.reqMethod === m ? " selected" : "") + (m !== "GET" && !st.reqAllowWrite ? " disabled" : "") + ">" + m + "</option>").join("") +
              "</select>" +
              '<input class="vsc-input" id="req-path" value="' + esc(st.reqPath) + '" placeholder="/api/data/v9.2 relative path, e.g. /WhoAmI" />' +
              '<button class="tb-btn primary" type="submit">Send Request</button>' +
            "</div>" +
            (st.reqMethod !== "GET" && st.reqMethod !== "DELETE"
              ? '<textarea class="xpp-textarea" id="req-body" style="height:85px;border:1px solid #3c3c3c;margin-bottom:8px" spellcheck="false">' + esc(st.reqBody) + "</textarea>"
              : "") +
          "</form>" +
          '<div class="grid-2" style="margin-top:8px">' +
            '<div><div style="font-weight:600;color:#fff;margin-bottom:4px">Live Response ' + (r ? '<span class="badge ' + (r.ok ? "badge-ok" : "badge-fail") + '">' + (r.status || "ERR") + " · " + (r.durationMs || 0) + "ms</span>" : "") + '</div>' +
            '<div class="code-scroll split-code" style="border:1px solid #3c3c3c">' + esc(r ? (r.error ? r.error : typeof r.data === "string" ? r.data : JSON.stringify(r.data, null, 2)) : "Click Send Request to call the live UDE Dataverse Web API.") + "</div></div>" +
            '<div><div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:4px;margin-bottom:4px"><strong style="color:#fff">Generated Client Code</strong><span style="display:flex;gap:4px">' +
              [["js", "JS"], ["cs", "C#"], ["ps", "PowerShell"], ["curl", "curl"]].map(([k, lbl]) => '<button class="tb-btn' + (st.reqCodeLang === k ? " active" : "") + '" data-req-lang="' + k + '">' + lbl + "</button>").join("") +
            '</span></div><div class="code-scroll split-code" style="border:1px solid #3c3c3c">' + esc(snippet) + "</div></div>" +
          "</div>" +
        "</div></div>";
    }

    // --- 6. FETCHXML & SQL-4-CDS STUDIO ---
    else if (st.ppSubTab === "query") {
      const r = st.queryResult;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Dataverse FetchXML &amp; SQL Query Studio (Zero-Dependency SQL → FetchXML Transpiler)</span>' +
        '<span style="display:flex;gap:4px">' +
          '<button class="tb-btn' + (st.queryMode === "fetchxml" ? " active" : "") + '" data-qmode="fetchxml">FetchXML Mode</button>' +
          '<button class="tb-btn' + (st.queryMode === "sql" ? " active" : "") + '" data-qmode="sql">SQL Mode (SQL 4 CDS)</button>' +
        '</span></div><div class="vsc-sec-body">' +
        (st.queryMode === "fetchxml"
          ? '<form id="fx-form"><div style="display:flex;gap:8px;margin-bottom:6px"><input class="vsc-input" id="fx-set" style="max-width:280px" value="' + esc(st.fetchEntitySet) + '" placeholder="Entity set (optional, auto-inferred)" /><button class="tb-btn primary" type="submit">Execute FetchXML</button></div>' +
            '<textarea class="xpp-textarea" id="fx-xml" style="height:105px;border:1px solid #3c3c3c" spellcheck="false">' + esc(st.fetchXml) + "</textarea></form>"
          : '<form id="sql-form"><div style="display:flex;gap:8px;margin-bottom:6px"><button class="tb-btn primary" type="submit">Run SQL against Dataverse</button><button class="tb-btn" type="button" id="btn-sql-transpile">Preview FetchXML Only</button></div>' +
            '<textarea class="xpp-textarea" id="sql-txt" style="height:85px;border:1px solid #3c3c3c" spellcheck="false">' + esc(st.sqlText) + "</textarea></form>" +
            (r?.fetchXml ? '<details style="margin-top:6px"><summary style="cursor:pointer;color:#9cdcfe">Generated FetchXML (click to expand)</summary><div class="code-scroll" style="max-height:130px;margin-top:4px">' + esc(r.fetchXml) + "</div></details>" : "")) +
        "</div></div>" +
        (r && r.rows
          ? '<div class="vsc-section"><div class="vsc-sec-head"><span>Results: <code>' + esc(r.entitySet || "") + '</code> (' + r.count + ' rows)</span>' +
            '<button class="tb-btn" id="btn-export-csv">Export CSV</button></div>' +
            '<div style="overflow-x:auto"><table class="vsc-tbl"><thead><tr>' + (r.columns || []).map((c) => "<th>" + esc(c) + "</th>").join("") + "</tr></thead><tbody>" +
            r.rows.map((row) => "<tr>" + (r.columns || []).map((c) => "<td>" + esc(row[c] ?? "") + "</td>").join("") + "</tr>").join("") + "</tbody></table></div></div>"
          : r && !r.ok
          ? '<div class="vsc-section"><div class="vsc-sec-body" style="color:#f14c4c">' + esc(r.error) + "</div></div>"
          : "");
    }

    // --- 7. SECURITY ROLE MATRIX & ACCESS CHECKER ---
    else if (st.ppSubTab === "security") {
      const sd = st.secData;
      const cols = ["Create", "Read", "Write", "Delete", "Append", "AppendTo", "Assign", "Share"];
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Dataverse Security Role Privilege Matrix &amp; RetrievePrincipalAccess Checker</span>' +
        '<button class="tb-btn primary" id="btn-load-sec">Load Live Roles &amp; Users</button></div><div class="vsc-sec-body">' +
        (!sd
          ? '<div style="color:#8b8b8b">Click <strong>Load Live Roles &amp; Users</strong> to inspect classic Org/BU/User privilege circles and test <code>RetrievePrincipalAccess</code> for any user + record.</div>'
          : !sd.ok
          ? '<div style="color:#f14c4c">' + esc(sd.error) + "</div>"
          : '<div style="display:flex;gap:8px;align-items:center;margin-bottom:10px;flex-wrap:wrap">' +
              '<label style="font-size:12px">Role:</label><select class="vsc-input" id="sec-role-sel" style="max-width:320px">' +
              sd.roles.map((r) => '<option value="' + esc(r.id) + '"' + (sd.selectedRole?.id === r.id ? " selected" : "") + ">" + esc(r.name) + (r.managed ? " (Managed)" : " (Unmanaged)") + "</option>").join("") +
              '</select><span style="font-size:11px;color:#9e9e9e">Legend: ' + depthDot("Org") + " Org · " + depthDot("Parent-Child BU") + " Parent-Child BU · " + depthDot("BU") + " BU · " + depthDot("User") + " User</span></div>" +
            '<div style="max-height:240px;overflow:auto;border:1px solid #3c3c3c;margin-bottom:12px"><table class="vsc-tbl"><thead><tr><th>Table / Entity</th>' + cols.map((c) => "<th>" + c + "</th>").join("") + "</tr></thead><tbody>" +
            sd.matrix.slice(0, 80).map((m) => "<tr><td><code>" + esc(m.entity) + "</code></td>" + cols.map((c) => "<td style='text-align:center'>" + depthDot(m[c]) + "</td>").join("") + "</tr>").join("") +
            '</tbody></table></div>' +
            '<div style="font-weight:600;color:#fff;margin-bottom:6px">Check User Record Access (RetrievePrincipalAccess)</div>' +
            '<form id="sec-acc-form" style="display:flex;gap:6px;flex-wrap:wrap;align-items:center">' +
              '<select class="vsc-input" id="sec-user" style="max-width:240px">' + sd.users.map((u) => '<option value="' + esc(u.id) + '"' + (st.secAccess.userId === u.id ? " selected" : "") + ">" + esc(u.name) + "</option>").join("") + "</select>" +
              '<input class="vsc-input" id="sec-set" style="max-width:170px" value="' + esc(st.secAccess.entitySet) + '" placeholder="EntitySet (e.g. accounts)" />' +
              '<input class="vsc-input" id="sec-rec" style="max-width:270px" value="' + esc(st.secAccess.recordId) + '" placeholder="Record GUID (00000000-...)" />' +
              '<button class="tb-btn primary" type="submit">Check Access</button>' +
            "</form>" +
            (st.secAccess.result
              ? '<div style="margin-top:8px"><span class="badge ' + (st.secAccess.result.ok ? "badge-ok" : "badge-fail") + '">' + esc(st.secAccess.result.ok ? "Effective AccessRights: " + st.secAccess.result.accessRights : st.secAccess.result.error) + "</span></div>"
              : "")) +
        "</div></div>";
    }

    // --- 8. CLOUD FLOW RUN HISTORY (PP · Live Ops & Security) ---
    else if (st.ppSubTab === "flows") {
      const fd = st.flowData;
      const solName = sol ? sol.uniqueName : "";
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Power Automate Cloud Flow Run History Inspector</span>' +
        '<span style="display:flex;gap:6px;align-items:center;flex-wrap:wrap">' +
          (solName
            ? '<button class="tb-btn' + (st.flowRunsScope === "all" ? " active" : "") + '" data-flow-runs-scope="all">All Env Flows</button>' +
              '<button class="tb-btn' + (st.flowRunsScope === "solution" ? " active" : "") + '" data-flow-runs-scope="solution">Solution: ' + esc(solName) + '</button>'
            : "") +
          '<button class="tb-btn primary" id="btn-load-flows">Load Live Cloud Flows</button>' +
        '</span></div><div class="vsc-sec-body">' +
        (!fd
          ? '<div style="color:#8b8b8b">Click <strong>Load Live Cloud Flows</strong> to inspect activated flows and their Dataverse <code>flowruns</code> execution history (filterable by active solution).</div>'
          : !fd.ok
          ? '<div style="color:#f14c4c">' + esc(fd.error) + "</div>"
          : '<div style="display:flex;gap:8px;align-items:center;margin-bottom:10px;flex-wrap:wrap"><label>Cloud Flow:</label><select class="vsc-input" id="pp-flow-sel" style="max-width:380px">' +
              (fd.flows.length
                ? fd.flows.map((f) => '<option value="' + esc(f.id) + '"' + (fd.selectedFlow?.id === f.id ? " selected" : "") + ">" + esc(f.name) + " (" + esc(f.state) + (f.inSolution ? " · In Solution" : "") + ")</option>").join("")
                : '<option value="">(No matching flows)</option>') +
            '</select>' +
            (fd.selectedFlow ? '<button class="tb-btn" id="btn-runs-to-design">Inspect Flow Design</button>' : "") +
            '</div>' +
            (fd.note ? '<div style="color:#dcdcaa;font-size:12px;margin-bottom:8px">' + esc(fd.note) + "</div>" : "") +
            (fd.runs.length
              ? '<table class="vsc-tbl"><thead><tr><th>Start Time</th><th>Status</th><th>Trigger</th><th>Error</th><th></th></tr></thead><tbody>' +
                fd.runs.map((rn, idx) =>
                  "<tr><td>" + esc(rn.startTime) + '</td><td><span class="badge ' + (rn.status === "Succeeded" ? "badge-ok" : "badge-fail") + '">' + esc(rn.status) + "</span></td><td>" + esc(rn.trigger) + "</td><td><code>" + esc(rn.errorMessage || rn.errorCode || "—") + '</code></td><td>' +
                  (rn.status !== "Succeeded" ? '<button class="tb-btn" data-diag-flow="' + idx + '">Ask Chat</button>' : "") + "</td></tr>"
                ).join("") + "</tbody></table>"
              : (fd.adminRunsRaw || fd.adminActionsRaw)
              ? (fd.adminRunsRaw ? '<div style="font-weight:600;color:#fff;margin-bottom:4px">Admin Run History (<code>pac power-automate list-flow-runs</code>)</div><div class="code-scroll" style="max-height:200px;margin-bottom:10px">' + esc(fd.adminRunsRaw) + "</div>" : "") +
                (fd.adminActionsRaw ? '<div style="font-weight:600;color:#fff;margin-bottom:4px">Flow Actions (<code>pac power-automate list-flow-actions</code>)</div><div class="code-scroll" style="max-height:200px">' + esc(fd.adminActionsRaw) + "</div>" : "")
              : '<div style="color:#8b8b8b">No run rows returned for this flow.</div>')) +
        "</div></div>";
    }

    // --- 8B. FLOWS (CLOUD & AGENT) — Solution Source + Live Drift + Visual Graph (PP · Solutions & Design) ---
    else if (st.ppSubTab === "flows_design") {
      const localFlows = sol?.flows || [];
      const cat = st.flowCatalog;
      const liveFlows = cat?.ok ? cat.flows || [] : [];
      const mergedMap = new Map();
      for (const lf of localFlows) {
        const key = lf.workflowId || lf.fileName;
        mergedMap.set(key, {
          key,
          workflowId: lf.workflowId || "",
          name: lf.name,
          flowKind: lf.flowKind,
          isSecondary: lf.isSecondary,
          state: lf.state,
          description: lf.description,
          inGit: true,
          inLiveSolution: false,
          inLiveEnv: false,
          managed: false,
          relativePath: lf.relativePath,
          inSolutionXml: lf.inSolutionXml,
          triggers: lf.triggers || [],
          actions: lf.actions || [],
          connectionReferences: lf.connectionReferences || [],
          unmappedConnectionRefs: lf.unmappedConnectionRefs || [],
          envVarRefs: lf.envVarRefs || [],
          hygieneIssues: lf.hygieneIssues || [],
          local: lf,
          live: null,
        });
      }
      for (const rf of liveFlows) {
        const key = rf.workflowId;
        const existing = mergedMap.get(key);
        if (existing) {
          existing.inLiveEnv = true;
          existing.inLiveSolution = rf.inLiveSolution;
          existing.state = rf.state;
          existing.managed = rf.managed;
          existing.modifiedOn = rf.modifiedOn;
          existing.live = rf;
        } else {
          mergedMap.set(key, {
            key,
            workflowId: rf.workflowId,
            name: rf.name,
            flowKind: rf.flowKind,
            isSecondary: rf.isSecondary,
            state: rf.state,
            description: rf.description,
            modifiedOn: rf.modifiedOn,
            inGit: false,
            inLiveSolution: rf.inLiveSolution,
            inLiveEnv: true,
            managed: rf.managed,
            relativePath: "",
            inSolutionXml: false,
            triggers: [],
            actions: [],
            connectionReferences: [],
            unmappedConnectionRefs: [],
            envVarRefs: [],
            hygieneIssues: rf.inLiveSolution ? ["In live Dataverse solution, not unpacked into Git yet."] : ["Environment drift: not a member of active solution."],
            local: null,
            live: rf,
          });
        }
      }
      const allItems = Array.from(mergedMap.values()).filter((item) => st.flowCatalogIncludeSecondary || !item.isSecondary);
      const filteredItems = allItems.filter((item) => {
        if (st.flowCatalogFilter === "solution") return item.inGit || item.inLiveSolution;
        if (st.flowCatalogFilter === "drift") return item.inLiveEnv && !item.inLiveSolution && !item.inGit;
        if (st.flowCatalogFilter === "cloud") return item.flowKind === "Cloud";
        if (st.flowCatalogFilter === "agent") return item.flowKind === "Agent";
        return true;
      });
      const selFlow = filteredItems.find((x) => x.key === st.ppSelectedFlowKey) || allItems.find((x) => x.key === st.ppSelectedFlowKey) || filteredItems[0] || null;
      const liveDet = selFlow && st.flowCatalogDetail && st.flowCatalogDetail.workflowId === selFlow.workflowId ? st.flowCatalogDetail : null;
      const effTriggers = selFlow ? (selFlow.triggers.length ? selFlow.triggers : liveDet?.triggers || []) : [];
      const effActions = selFlow ? (selFlow.actions.length ? selFlow.actions : liveDet?.actions || []) : [];
      const effConnRefs = selFlow ? (selFlow.connectionReferences.length ? selFlow.connectionReferences : liveDet?.connectionReferences || []) : [];
      const effEnvVars = selFlow ? (selFlow.envVarRefs.length ? selFlow.envVarRefs : liveDet?.envVarRefs || []) : [];
      const effHygiene = selFlow ? [...new Set([...(selFlow.hygieneIssues || []), ...(liveDet?.hygieneIssues || [])])] : [];
      const effKind = liveDet?.flowKind || selFlow?.flowKind || "Cloud";

      const gitCount = allItems.filter((i) => i.inGit).length;
      const liveSolCount = allItems.filter((i) => i.inLiveSolution).length;
      const driftCount = allItems.filter((i) => i.inLiveEnv && !i.inLiveSolution && !i.inGit).length;
      const hygieneCount = allItems.reduce((acc, i) => acc + (i.hygieneIssues?.length || 0), 0);

      const syncBadge = (item) => {
        if (item.inGit && item.inLiveSolution) return '<span class="badge badge-ok">Git + Live</span>';
        if (item.inGit && !item.inLiveEnv) return '<span class="badge badge-blue">In Git</span>';
        if (item.inGit && item.inLiveEnv && !item.inLiveSolution) return '<span class="badge badge-warn">Git · Not in Live Sol</span>';
        if (!item.inGit && item.inLiveSolution) return '<span class="badge badge-warn">Live Sol Only</span>';
        return '<span class="badge badge-fail">Env Drift</span>';
      };

      body =
        '<div class="pp-card card-fill"><div class="pp-card-head"><span>Flows (Cloud &amp; Agent) — Solution Source, Live Drift &amp; Step Graph' + (sol ? ' · <code>' + esc(sol.uniqueName) + '</code>' : "") + '</span>' +
        '<span style="display:flex;gap:6px;align-items:center;flex-wrap:wrap">' +
          '<label style="font-size:11.5px;color:#ccc;display:flex;align-items:center;gap:4px"><input type="checkbox" id="chk-flow-secondary"' + (st.flowCatalogIncludeSecondary ? " checked" : "") + ' /> Desktop / Classic</label>' +
          '<button class="tb-btn primary" id="btn-load-flow-catalog">Refresh Live Flows &amp; Drift</button>' +
          '<button class="tb-btn" id="btn-chat-cloud-flow">Author Cloud Flow</button>' +
          '<button class="tb-btn" id="btn-chat-agent-flow" style="border-color:#4ec9b0;color:#4ec9b0">Author Agent Flow</button>' +
        '</span></div><div class="pp-card-body card-body-fill">' +
        (cat && !cat.ok ? '<div style="color:#f14c4c;margin-bottom:8px">' + esc(cat.error) + "</div>" : "") +
        '<div class="pp-kpi-grid" style="flex-shrink:0">' +
          '<div class="pp-kpi blue"><div class="k-val">' + gitCount + '</div><div class="k-lbl">In Git Solution</div></div>' +
          '<div class="pp-kpi"><div class="k-val">' + (cat?.ok ? liveSolCount : "—") + '</div><div class="k-lbl">Live in Solution</div></div>' +
          '<div class="pp-kpi ' + (driftCount ? "gold" : "") + '"><div class="k-val">' + (cat?.ok ? driftCount : "—") + '</div><div class="k-lbl">Env Drift</div></div>' +
          '<div class="pp-kpi ' + (hygieneCount ? "purple" : "") + '"><div class="k-val">' + hygieneCount + '</div><div class="k-lbl">ALM / Hygiene Notes</div></div>' +
        '</div>' +
        (!allItems.length
          ? '<div style="padding:18px;border:1px dashed #3c3c3c;border-radius:4px;color:#cccccc">' +
              '<div style="font-weight:600;color:#fff;margin-bottom:6px">No flows in <code>' + esc(sol ? sol.uniqueName : "this solution") + '</code> yet</div>' +
              '<div style="color:#9e9e9e;font-size:12px;margin-bottom:12px">Unpacked Cloud &amp; Agent Flows under <code>src/power-platform/solutions/&lt;Solution&gt;/src/Workflows/*.json</code> appear here automatically with their visual Trigger → Action step graph, Connection References, and ALM checks. Click <strong>Refresh Live Flows &amp; Drift</strong> to compare against the connected Dataverse environment, or author a new flow via Copilot Chat.</div>' +
              '<div style="display:flex;gap:8px;flex-wrap:wrap">' +
                '<button class="tb-btn primary" id="btn-empty-load-flows">Refresh Live Flows &amp; Drift</button>' +
                '<button class="tb-btn" id="btn-empty-cloud-flow">Author Cloud Flow via Chat</button>' +
                '<button class="tb-btn" id="btn-empty-agent-flow">Author Agent Flow via Copilot Studio MCP</button>' +
              '</div></div>'
          : '<div style="display:flex;gap:5px;flex-wrap:wrap;margin-bottom:8px;flex-shrink:0">' +
              [["all", "All (" + allItems.length + ")"], ["solution", "In Solution"], ["drift", "Env Drift"], ["cloud", "Cloud"], ["agent", "Agent"]].map(([fid, flbl]) =>
                '<button class="tb-btn' + (st.flowCatalogFilter === fid ? " active" : "") + '" data-fl-filter="' + fid + '">' + flbl + "</button>"
              ).join("") +
            '</div>' +
            '<div class="grid-master-fill">' +
              '<div class="master-list-scroll"><table class="list-tbl"><thead><tr><th>Flow</th><th style="width:96px;text-align:right">Status</th></tr></thead><tbody>' +
              (filteredItems.length
                ? filteredItems.map((item) =>
                    '<tr style="cursor:pointer" class="' + (selFlow?.key === item.key ? "selected" : "") + '" data-pick-flow="' + esc(item.key) + '">' +
                    '<td><span class="list-title">' + esc(item.name) + '</span><span class="list-sub">' + esc(item.flowKind) + ' · ' + esc(item.state) + (item.workflowId ? " · " + esc(item.workflowId.slice(0, 8)) : "") + '</span></td>' +
                    '<td style="text-align:right">' + syncBadge(item) + '</td></tr>'
                  ).join("")
                : '<tr><td colspan="2" style="color:#8b8b8b;padding:10px">No flows match this filter.</td></tr>') +
              '</tbody></table></div>' +
              '<div class="master-detail-scroll">' +
                (selFlow
                  ? '<div style="display:flex;justify-content:space-between;align-items:flex-start;flex-wrap:wrap;gap:8px;margin-bottom:10px">' +
                      '<div style="min-width:0"><strong style="color:#fff;font-size:14px">' + esc(selFlow.name) + '</strong> ' + syncBadge(selFlow) +
                        '<div style="font-size:11.5px;color:#9e9e9e;margin-top:3px">' +
                          '<span class="badge badge-blue">' + esc(effKind) + ' Flow</span> ' +
                          '<span class="badge ' + (selFlow.state === "Activated" ? "badge-ok" : "") + '">' + esc(selFlow.state) + '</span> ' +
                          (selFlow.managed ? '<span class="badge">Managed</span> ' : '<span class="badge badge-teal">Unmanaged</span> ') +
                          (selFlow.workflowId ? '<code>' + esc(selFlow.workflowId) + '</code>' : "") +
                        '</div>' +
                        (selFlow.relativePath ? '<div style="font-size:11px;color:#8b8b8b;margin-top:2px">Source: <code>' + esc(selFlow.relativePath) + '</code></div>' : "") +
                      '</div>' +
                      '<div style="display:flex;gap:5px;flex-wrap:wrap">' +
                        (selFlow.workflowId && selFlow.inLiveEnv && !selFlow.isSecondary ? '<button class="tb-btn primary" id="btn-flow-view-runs">View Live Runs</button>' : "") +
                        (selFlow.workflowId && !selFlow.inGit && !liveDet ? '<button class="tb-btn" id="btn-flow-load-def">Load Live Graph</button>' : "") +
                        '<button class="tb-btn" id="btn-flow-chat-edit">Edit / Diagnose via Chat</button>' +
                      '</div></div>' +
                    (effHygiene.length
                      ? '<div style="border:1px solid #cca700;background:#2a2515;border-radius:4px;padding:8px 10px;margin-bottom:10px;font-size:11.5px">' +
                          '<strong style="color:#dcdcaa">ALM &amp; Hygiene Checks (' + effHygiene.length + ')</strong><ul style="margin:4px 0 0 16px;padding:0;color:#e5d89c">' +
                          effHygiene.map((h) => "<li>" + esc(h) + "</li>").join("") + '</ul></div>'
                      : '<div style="margin-bottom:10px"><span class="badge badge-ok">✓ ALM Hygiene Clean</span></div>') +
                    '<div style="font-weight:600;color:#fff;margin-bottom:6px">Visual Flow Graph (' + effTriggers.length + ' trigger · ' + effActions.length + ' action' + (effActions.length === 1 ? "" : "s") + ')</div>' +
                    '<div style="margin-bottom:12px">' + renderFlowGraphHtml(effTriggers, effActions) + '</div>' +
                    '<div style="font-weight:600;color:#fff;margin-bottom:6px">Connection References (' + effConnRefs.length + ') &amp; Env Vars (' + effEnvVars.length + ')</div>' +
                    (effConnRefs.length
                      ? '<div class="tbl-wrap" style="margin-bottom:8px"><table class="vsc-tbl"><thead><tr><th>Key</th><th>Logical Name</th><th>Connector</th><th>Status</th></tr></thead><tbody>' +
                        effConnRefs.map((c) => {
                          const unmapped = (selFlow.unmappedConnectionRefs || []).includes(c.logicalName);
                          return "<tr><td><code>" + esc(c.key) + "</code></td><td><code>" + esc(c.logicalName || "—") + "</code></td><td>" + esc(c.connector) + '</td><td>' +
                            (!c.hasLogicalName ? '<span class="badge badge-fail">Missing Ref</span>' : unmapped ? '<span class="badge badge-warn">Not in src/connectionreferences</span>' : '<span class="badge badge-ok">Mapped</span>') + "</td></tr>";
                        }).join("") + '</tbody></table></div>'
                      : '<div style="color:#8b8b8b;font-size:12px;margin-bottom:8px">No Connection References declared in this flow.</div>') +
                    (effEnvVars.length ? '<div style="font-size:11.5px;color:#ccc">Referenced Environment Variables: ' + effEnvVars.map((v) => '<code>' + esc(v) + '</code>').join(", ") + "</div>" : "")
                  : '<div style="color:#8b8b8b;padding:12px">Select a flow on the left to inspect its Trigger → Action graph, Connection References, and ALM checks.</div>') +
              '</div></div>') +
        "</div></div>";
    }

    // --- 13. COPILOT STUDIO AGENTS (Live Dataverse bots + MCP Chat Actions + pac copilot) ---
    else if (st.ppSubTab === "agents") {
      const ad = st.agentsData;
      const sel = ad?.agents?.find((a) => a.id === st.selectedAgentId) || ad?.agents?.[0];
      body =
        '<div class="pp-card card-fill"><div class="pp-card-head"><span>Copilot Studio Agents (Live Dataverse <code>bots</code> + Copilot Studio MCP Lifecycle)</span>' +
        '<span style="display:flex;gap:6px;flex-wrap:wrap"><button class="tb-btn primary" id="btn-load-agents">Refresh Live Agents</button>' +
        '<button class="tb-btn" id="btn-mcp-credits" style="border-color:#4ec9b0;color:#4ec9b0">Check Credits via MCP</button></span></div><div class="pp-card-body card-body-fill">' +
        (!ad
          ? '<div style="color:#8b8b8b">Click <strong>Refresh Live Agents</strong> to inspect Copilot Studio agents (<code>bots</code> &amp; <code>botcomponents</code>: Topics, Knowledge, MCP/REST Tools, Triggers), clone/pull via <code>pac copilot</code>, or drive authoring/evaluations/credits via the official <strong>Copilot Studio MCP</strong> server.</div>'
          : !ad.ok
          ? '<div style="color:#f14c4c">' + esc(ad.error) + "</div>"
          : '<div class="pp-kpi-grid" style="flex-shrink:0">' +
              '<div class="pp-kpi"><div class="k-val">' + ad.agents.length + '</div><div class="k-lbl">Live Agents</div></div>' +
              '<div class="pp-kpi purple"><div class="k-val">' + ad.agents.filter((a) => !a.managed).length + '</div><div class="k-lbl">Unmanaged Custom</div></div>' +
              '<div class="pp-kpi blue"><div class="k-val">' + ad.localWorkspaces.length + '</div><div class="k-lbl">Local Workspaces</div></div>' +
            '</div>' +
            '<div class="grid-master-fill">' +
              '<div class="master-list-scroll"><table class="list-tbl"><thead><tr><th>Agent</th><th style="width:62px;text-align:right">State</th></tr></thead><tbody>' +
              ad.agents.map((a) =>
                '<tr style="cursor:pointer" class="' + (sel?.id === a.id ? "selected" : "") + '" data-pick-agent="' + esc(a.id) + '" title="' + esc(a.name + " (" + a.schemaName + ")") + '">' +
                '<td><span class="list-title">' + esc(a.name) + '</span><span class="list-sub">' + esc(a.schemaName) + '</span></td>' +
                '<td style="text-align:right"><span class="badge ' + (a.state === "Active" ? "badge-ok" : "") + '">' + esc(a.state) + "</span></td></tr>"
              ).join("") + "</tbody></table></div>" +
              '<div class="master-detail-scroll">' +
                (sel
                  ? '<div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px;margin-bottom:8px">' +
                      '<div style="min-width:0"><strong style="color:#fff;font-size:14px">' + esc(sel.name) + '</strong> <code style="word-break:break-all">' + esc(sel.schemaName) + '</code></div>' +
                      '<div style="display:flex;gap:5px;flex-wrap:wrap">' +
                        '<button class="tb-btn primary" id="btn-mcp-edit-agent">Edit Draft via MCP</button>' +
                        '<button class="tb-btn" id="btn-mcp-eval-agent">Run Evals via MCP</button>' +
                        '<button class="tb-btn" style="border-color:#4ec9b0" data-pac-bot="clone">pac copilot clone</button>' +
                        '<button class="tb-btn" data-pac-bot="pull">pull</button>' +
                      '</div></div>' +
                    '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px">' +
                      '<span class="badge badge-teal">Topics: ' + sel.topicCount + '</span>' +
                      '<span class="badge badge-blue">Tools / Actions: ' + sel.toolCount + '</span>' +
                      '<span class="badge badge-purple">Knowledge: ' + sel.knowledgeCount + '</span>' +
                      '<span class="badge badge-warn">Triggers: ' + sel.triggerCount + '</span>' +
                      (sel.publishedOn ? '<span class="badge">Published: ' + esc(sel.publishedOn.slice(0, 10)) + '</span>' : '<span class="badge">Draft Only</span>') +
                    '</div>' +
                    (st.pacAgentOp ? '<div class="code-scroll" style="max-height:110px;margin-bottom:8px;border:1px solid #333">' + esc(st.pacAgentOp.output || st.pacAgentOp.error || "") + "</div>" : "") +
                    '<div class="tbl-wrap" style="border:1px solid #333"><table class="vsc-tbl"><thead><tr><th>Component Name</th><th>Type</th><th>Schema</th></tr></thead><tbody>' +
                    (sel.components.length
                      ? sel.components.map((c) => "<tr><td>" + esc(c.name) + '</td><td><span class="badge">' + esc(c.typeLabel) + "</span></td><td><code>" + esc(c.schemaName) + "</code></td></tr>").join("")
                      : '<tr><td colspan="3" style="color:#8b8b8b;padding:10px">No <code>botcomponents</code> rows returned for this agent in this UDE.</td></tr>') +
                    "</tbody></table></div>"
                  : '<div style="color:#8b8b8b">Select an agent to inspect its components.</div>') +
              '</div></div>') +
        "</div></div>";
    }

    // --- 14. POWER PAGES (Sites + Table Permissions Audit) & POWER APPS CODE APPS ---
    else if (st.ppSubTab === "pages") {
      const pd = st.pagesData;
      body =
        '<div class="pp-card"><div class="pp-card-head"><span>Power Pages (Sites &amp; Table Permissions Security Audit) · Power Apps Code Apps (<code>pac code</code>)</span>' +
        '<button class="tb-btn primary" id="btn-load-pages">Scan Pages &amp; Code Apps</button></div><div class="pp-card-body">' +
        (!pd
          ? '<div style="color:#8b8b8b">Click <strong>Scan Pages &amp; Code Apps</strong> to inspect live Power Pages websites, Web Roles, risky Global Write/Delete Table Permissions, and Power Apps Code Apps (<code>pac code list</code>).</div>'
          : '<div class="grid-2">' +
              '<div><div style="font-weight:600;color:#fff;margin-bottom:6px">Power Pages Websites (' + pd.sites.length + ') · Risky Global Perms: <span class="badge ' + (pd.riskyPermissionsCount ? "badge-fail" : "badge-ok") + '">' + pd.riskyPermissionsCount + '</span></div>' +
              (pd.sites.length
                ? '<div class="tbl-wrap" style="margin-bottom:10px"><table class="vsc-tbl"><thead><tr><th>Website</th><th>Domain</th><th>State</th></tr></thead><tbody>' +
                  pd.sites.map((s) => "<tr><td><strong>" + esc(s.name) + "</strong></td><td><code>" + esc(s.domain) + "</code></td><td>" + esc(s.state) + "</td></tr>").join("") + "</tbody></table></div>"
                : '<div style="color:#8b8b8b;margin-bottom:10px">No Power Pages sites provisioned in this UDE.</div>') +
              (pd.tablePermissions.length
                ? '<div style="font-weight:600;color:#fff;margin-bottom:4px">Table Permissions Audit (' + pd.tablePermissions.length + ')</div><div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Table</th><th>Scope</th><th>CRUD</th></tr></thead><tbody>' +
                  pd.tablePermissions.slice(0, 25).map((p) => "<tr><td><code>" + esc(p.entity) + '</code>' + (p.risky ? ' <span class="badge badge-fail">RISK</span>' : "") + "</td><td>" + esc(p.scope) + "</td><td>" + [p.create ? "C" : "", p.read ? "R" : "", p.write ? "W" : "", p.del ? "D" : ""].filter(Boolean).join("/") + "</td></tr>").join("") + "</tbody></table></div>"
                : "") +
              '</div>' +
              '<div><div style="font-weight:600;color:#fff;margin-bottom:6px">Power Apps Code Apps (<code>pac code list</code>)</div>' +
              '<div class="code-scroll split-code" style="border:1px solid #333">' + esc(pd.codeAppsRaw) + "</div></div>" +
            '</div>') +
        "</div></div>";
    }

    // --- 15. CUSTOM CONNECTORS, AI BUILDER PROMPTS & POWER FX LOW-CODE PLUG-INS ---
    else if (st.ppSubTab === "connectors") {
      const ca = st.connAiData;
      const activeCat = st.connAiCat || (ca?.connectors?.length ? "connectors" : ca?.aiPrompts?.length ? "prompts" : ca?.powerFxPlugins?.length ? "fx" : "prompts");
      const q = (st.connAiFilter || "").trim().toLowerCase();
      body =
        '<div class="pp-card card-fill"><div class="pp-card-head"><span>Custom Connectors · AI Builder Custom Prompts (<code>msdyn_aimodels</code>) · Power Fx Plug-ins</span>' +
        '<button class="tb-btn primary" id="btn-load-connai">Refresh Live Catalog</button></div><div class="pp-card-body card-body-fill">' +
        (!ca
          ? '<div style="color:#8b8b8b">Click <strong>Refresh Live Catalog</strong> to inspect Custom &amp; MCP Connectors, AI Builder Custom Prompts, and Dataverse Power Fx low-code plug-ins.</div>'
          : '<div class="pp-kpi-grid" style="flex-shrink:0">' +
              '<button type="button" class="pp-kpi blue" data-ca-cat="connectors" style="text-align:left;cursor:pointer;' + (activeCat === "connectors" ? "background:#2a3441;border-color:#3794ff" : "") + '"><div class="k-val">' + ca.connectors.length + '</div><div class="k-lbl">Custom Connectors</div></button>' +
              '<button type="button" class="pp-kpi purple" data-ca-cat="prompts" style="text-align:left;cursor:pointer;' + (activeCat === "prompts" ? "background:#312838;border-color:#c586c0" : "") + '"><div class="k-val">' + ca.aiPrompts.length + '</div><div class="k-lbl">AI Builder Prompts</div></button>' +
              '<button type="button" class="pp-kpi" data-ca-cat="fx" style="text-align:left;cursor:pointer;' + (activeCat === "fx" ? "background:#223432;border-color:#4ec9b0" : "") + '"><div class="k-val">' + ca.powerFxPlugins.length + '</div><div class="k-lbl">Power Fx Plug-ins</div></button>' +
            '</div>' +
            '<div style="display:flex;gap:8px;align-items:center;margin-bottom:8px;flex-shrink:0">' +
              '<input class="vsc-input" id="ca-filter" style="max-width:320px" value="' + esc(st.connAiFilter || "") + '" placeholder="Filter ' + (activeCat === "connectors" ? "connectors" : activeCat === "prompts" ? "AI Builder prompts" : "Power Fx plug-ins") + '…" />' +
            '</div>' +
            '<div class="master-list-scroll">' +
              (activeCat === "connectors"
                ? (() => {
                    const list = ca.connectors.filter((c) => !q || (c.displayName + " " + c.name).toLowerCase().includes(q));
                    return '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Connector</th><th>Logical Name</th><th>Operations</th></tr></thead><tbody>' +
                      (list.length ? list.map((c) => "<tr><td><strong>" + esc(c.displayName) + "</strong></td><td><code>" + esc(c.name) + "</code></td><td>" + c.operations + "</td></tr>").join("") : '<tr><td colspan="3" style="color:#8b8b8b;padding:12px">No Custom Connectors found in this UDE.</td></tr>') +
                      "</tbody></table></div>";
                  })()
                : activeCat === "prompts"
                ? (() => {
                    const list = ca.aiPrompts.filter((a) => !q || (a.name || "").toLowerCase().includes(q));
                    return '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>AI Builder Prompt / Model (' + list.length + ')</th><th style="width:110px">State</th></tr></thead><tbody>' +
                      (list.length ? list.map((a) => "<tr><td><strong>" + esc(a.name) + '</strong></td><td><span class="badge ' + (a.state === "Published" ? "badge-ok" : "") + '">' + esc(a.state) + "</span></td></tr>").join("") : '<tr><td colspan="2" style="color:#8b8b8b;padding:12px">No matching AI Builder Prompts.</td></tr>') +
                      "</tbody></table></div>";
                  })()
                : (() => {
                    const list = ca.powerFxPlugins.filter((f) => !q || (f.name + " " + f.entity).toLowerCase().includes(q));
                    return '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Power Fx Plug-in Expression</th><th>Target Table</th></tr></thead><tbody>' +
                      (list.length ? list.map((f) => "<tr><td><code>" + esc(f.name) + "</code></td><td><code>" + esc(f.entity) + "</code></td></tr>").join("") : '<tr><td colspan="2" style="color:#8b8b8b;padding:12px">No Dataverse Power Fx Plug-ins found in this UDE.</td></tr>') +
                      "</tbody></table></div>";
                  })()) +
            '</div>') +
        "</div></div>";
    }

    // --- 16. GOVERNANCE (DLP), PIPELINES, CAPACITY & REFERENCE SEED DATA ALM ---
    else if (st.ppSubTab === "governance") {
      const gv = st.govData;
      body =
        '<div class="pp-card"><div class="pp-card-head"><span>Power Platform Pipelines · DLP Policies · Storage Warnings (<code>pac</code>)</span>' +
        '<button class="tb-btn primary" id="btn-load-gov">Refresh Governance &amp; Pipelines</button></div><div class="pp-card-body">' +
        (!gv
          ? '<div style="color:#8b8b8b">Click <strong>Refresh Governance &amp; Pipelines</strong> to query <code>pac pipeline list</code>, <code>pac governance list-rule-based-policies</code>, and <code>pac licensing list-storage-warnings</code>.</div>'
          : '<div class="grid-2">' +
              '<div><strong style="color:#fff">Power Platform Pipelines</strong><div class="code-scroll split-code" style="margin-top:4px;border:1px solid #333">' + esc(gv.pipelines?.raw || "") + "</div></div>" +
              '<div><strong style="color:#fff">DLP Rule-Based Policies</strong><div class="code-scroll split-code" style="margin-top:4px;border:1px solid #333">' + esc(gv.dlpPolicies?.raw || "") + "</div></div>" +
            '</div>' +
            '<div style="margin-top:10px"><strong style="color:#fff">Storage &amp; Capacity Warnings</strong><div class="code-scroll" style="max-height:120px;margin-top:4px;border:1px solid #333">' + esc(gv.storageWarnings?.raw || "") + "</div></div>") +
        '</div></div>' +
        '<div class="pp-card"><div class="pp-card-head"><span>Configuration / Reference Seed Data ALM (<code>src/power-platform/seed-data/</code>)</span><span class="badge badge-teal">Human-Confirmed</span></div><div class="pp-card-body">' +
          (st.seedMsg ? '<div class="badge badge-ok" style="margin-bottom:8px">' + esc(st.seedMsg) + "</div>" : "") +
          '<form id="pp-seed-export" style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px">' +
            '<input class="vsc-input" id="seed-set" style="max-width:220px" value="' + esc(st.seedEntitySet) + '" placeholder="EntitySet (e.g. accounts)" />' +
            '<input class="vsc-input" id="seed-sel" style="max-width:260px" value="' + esc(st.seedSelect) + '" placeholder="$select columns (optional)" />' +
            '<button class="tb-btn primary" type="submit">Export Seed JSON</button>' +
          "</form>" +
          (gv?.seedFiles?.length
            ? '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Seed File</th><th>Entity Set</th><th>Records</th><th></th></tr></thead><tbody>' +
              gv.seedFiles.map((sf) => "<tr><td><code>" + esc(sf.relativePath) + "</code></td><td><code>" + esc(sf.entitySet) + "</code></td><td>" + sf.recordCount + '</td><td><button class="tb-btn" data-upsert-seed="' + esc(sf.fileName) + '"' + lockAttr + '>Upsert to UDE</button></td></tr>').join("") + "</tbody></table></div>"
            : '<div style="color:#8b8b8b">No <code>*.seed.json</code> files under <code>src/power-platform/seed-data/</code> yet.</div>') +
        "</div></div>";
    }

    // --- 9. RIBBON / COMMAND BAR & WEB RESOURCES ---
    else if (st.ppSubTab === "ribbon") {
      const rw = st.ribbonWeb;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Command Bar / RibbonDiff Inspector &amp; Web Resource Diff / Publisher</span>' +
        '<button class="tb-btn primary" id="btn-load-ribbon">Scan Ribbons &amp; Web Resources</button></div><div class="vsc-sec-body">' +
        (st.webResMsg ? '<div class="badge badge-ok" style="margin-bottom:8px">' + esc(st.webResMsg) + "</div>" : "") +
        (!rw
          ? '<div style="color:#8b8b8b">Click <strong>Scan Ribbons &amp; Web Resources</strong> to inspect unpacked <code>RibbonDiff.xml</code> buttons/rules and compare local vs. live Dataverse Web Resources.</div>'
          : '<div style="font-weight:600;color:#fff;margin-bottom:4px">Unpacked Entity RibbonDiff.xml (' + rw.ribbons.length + ')</div>' +
            '<div class="tbl-wrap" style="margin-bottom:12px"><table class="vsc-tbl"><thead><tr><th>Entity</th><th>Custom Actions</th><th>Commands</th><th>Enable / Display Rules</th><th>File</th></tr></thead><tbody>' +
            rw.ribbons.map((r) => "<tr><td><code>" + esc(r.entity) + "</code></td><td>" + (r.customActions.length ? r.customActions.map(esc).join(", ") : '<span style="color:#8b8b8b">Default</span>') + "</td><td>" + r.commands.length + "</td><td>" + r.enableRules.length + " / " + r.displayRules.length + "</td><td><code>" + esc(r.relativePath) + "</code></td></tr>").join("") +
            '</tbody></table></div>' +
            '<div style="font-weight:600;color:#fff;margin-bottom:4px">Live Unmanaged Web Resources (' + rw.liveWebResources.length + ") · Local Repo Files (" + rw.localWebRes.length + ')</div>' +
            (rw.liveError ? '<div style="color:#dcdcaa;font-size:11.5px;margin-bottom:6px">Live query note: ' + esc(rw.liveError) + "</div>" : "") +
            '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Name</th><th>Type</th><th>In Repo?</th><th>Modified</th></tr></thead><tbody>' +
            rw.liveWebResources.slice(0, 25).map((w) => "<tr><td><code>" + esc(w.name) + "</code></td><td>" + esc(w.type) + '</td><td><span class="badge ' + (w.inRepo ? "badge-ok" : "") + '">' + (w.inRepo ? "Synced" : "Live Only") + "</span></td><td>" + esc((w.modifiedOn || "").slice(0, 10)) + "</td></tr>").join("") +
            "</tbody></table></div>") +
        "</div></div>";
    }

    // --- 10. EARLY-BOUND C# & TYPESCRIPT CODEGEN ---
    else if (st.ppSubTab === "codegen") {
      const cg = st.codegenResult;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Dataverse Early-Bound C# (<code>pac modelbuilder</code>) &amp; TypeScript Code Generator</span></div><div class="vsc-sec-body">' +
          '<form id="pp-cg-form" style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:10px">' +
            '<select class="vsc-input" id="cg-mode" style="width:200px"><option value="typescript"' + (st.codegenMode === "typescript" ? " selected" : "") + '>TypeScript (.d.ts) from Live API</option><option value="earlybound_cs"' + (st.codegenMode === "earlybound_cs" ? " selected" : "") + '>C# Early-Bound (pac modelbuilder)</option></select>' +
            '<input class="vsc-input" id="cg-ents" style="max-width:320px" value="' + esc(st.codegenEntities) + '" placeholder="Comma-separated logical names (e.g. account,contact)" />' +
            '<button class="tb-btn primary" type="submit">Preview / Generate</button>' +
            '<button class="tb-btn" type="button" id="btn-cg-save">Generate &amp; Save to Workspace</button>' +
          "</form>" +
          (cg
            ? (cg.ok
                ? (cg.savedPath ? '<div class="badge badge-ok" style="margin-bottom:6px">Saved to ' + esc(cg.savedPath) + "</div>" : "") +
                  '<div class="code-scroll" style="max-height:320px;border:1px solid #3c3c3c">' + esc(cg.code || cg.output || "Done.") + "</div>"
                : '<div style="color:#f14c4c">' + esc(cg.error) + "</div>")
            : '<div style="color:#8b8b8b">Generate strongly typed TypeScript interfaces directly from live Dataverse <code>EntityDefinitions</code>, or run <code>pac modelbuilder build</code> for C# plug-ins.</div>') +
        "</div></div>";
    }

    // --- 11. MULTI-LANGUAGE TRANSLATIONS ---
    else if (st.ppSubTab === "translations") {
      const tr = st.translations;
      const q = st.transFilter.trim().toLowerCase();
      const filtered = (tr?.rows || []).filter((r) => !q || r.text.toLowerCase().includes(q) || r.file.toLowerCase().includes(q) || r.lcid.includes(q));
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Dataverse Multi-Language Translation Explorer (Unpacked Solution XML)</span>' +
        '<div style="display:flex;gap:6px">' +
          '<input class="vsc-input" id="pp-tr-f" style="width:200px" value="' + esc(st.transFilter) + '" placeholder="Filter text, file, LCID…" />' +
          '<button class="tb-btn primary" id="btn-load-trans">Scan Labels</button>' +
          (filtered.length ? '<button class="tb-btn" id="btn-trans-csv">Export CSV</button>' : "") +
        '</div></div><div class="vsc-sec-body">' +
        (!tr
          ? '<div style="color:#8b8b8b">Click <strong>Scan Labels</strong> to inspect all unpacked Dataverse <code>LocalizedName</code>, <code>Description</code>, and form <code>label</code> entries by LCID.</div>'
          : '<div style="margin-bottom:8px">LCIDs detected: ' + tr.lcids.map((l) => '<span class="badge badge-blue">' + esc(l) + "</span>").join(" ") + " · Showing " + filtered.length + " of " + tr.count + "</div>" +
            '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>LCID</th><th>Tag</th><th>Localized Text</th><th>Solution XML File</th></tr></thead><tbody>' +
            filtered.slice(0, 120).map((r) => "<tr><td><span class='badge'>" + esc(r.lcid) + "</span></td><td>" + esc(r.tag) + "</td><td><strong>" + esc(r.text) + "</strong></td><td><code>" + esc(r.file) + "</code></td></tr>").join("") +
            "</tbody></table></div>") +
        "</div></div>";
    }

    // --- 12. PCF / CANVAS (.pa.yaml) / GENERATIVE PAGES (.tsx) ---
    else if (st.ppSubTab === "procode") {
      const pc = st.procode;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>PCF Controls · Canvas App (.pa.yaml) · Model-Driven Generative Pages (.tsx)</span>' +
        '<button class="tb-btn primary" id="btn-load-procode">Scan Workspace</button></div><div class="vsc-sec-body">' +
        (!pc
          ? '<div style="color:#8b8b8b">Click <strong>Scan Workspace</strong> to discover PCF manifests, unpacked Canvas App YAML screens, and Generative Page TSX components under <code>src/power-platform/</code>.</div>'
          : '<div class="grid-3">' +
              '<div><strong style="color:#fff">PCF Controls (' + pc.pcfControls.length + ')</strong>' +
                (pc.pcfControls.length ? pc.pcfControls.map((c) => '<div style="margin-top:6px;padding:6px;border:1px solid #3c3c3c"><code>' + esc(c.namespace + "." + c.constructor) + "</code> v" + esc(c.version) + "<br><small>" + c.properties.map((p) => esc(p.name + ":" + p.type)).join(", ") + "</small></div>").join("") : '<div style="color:#8b8b8b;margin-top:6px">None yet. Use the upstream <code>pcf</code> skill to scaffold one.</div>') +
              "</div>" +
              '<div><strong style="color:#fff">Canvas App Screens (' + pc.canvasScreens.length + ')</strong>' +
                (pc.canvasScreens.length ? pc.canvasScreens.map((s) => '<div style="margin-top:6px;padding:6px;border:1px solid #3c3c3c"><strong>' + esc(s.name) + "</strong> (" + s.controls.length + " controls)</div>").join("") : '<div style="color:#8b8b8b;margin-top:6px">None yet. Use the upstream <code>canvas-app</code> skill to author <code>.pa.yaml</code> screens.</div>') +
              "</div>" +
              '<div><strong style="color:#fff">Generative Pages (' + pc.generativePages.length + ')</strong>' +
                (pc.generativePages.length ? pc.generativePages.map((g) => '<div style="margin-top:6px;padding:6px;border:1px solid #3c3c3c"><strong>' + esc(g.name) + "</strong> (" + g.lines + " lines)</div>").join("") : '<div style="color:#8b8b8b;margin-top:6px">None yet. Use the upstream <code>genpage</code> skill for Model-Driven App <code>.tsx</code> pages.</div>') +
              "</div>" +
            "</div>") +
        "</div></div>";
    }

    // --- LIVE EXPLORER / AUTH / ALM ---
    else if (st.ppSubTab === "explorer") {
      const ex = st.explorer;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Live Power Platform Explorer (Visual Studio Parity)</span>' +
        '<button class="tb-btn primary" id="btn-load-pp-explorer">Refresh Live Dataverse</button></div><div class="vsc-sec-body">' +
        (!ex
          ? '<div style="color:#8b8b8b">Click <strong>Refresh Live Dataverse</strong> to inspect Solutions, Plug-in Assemblies/Packages/Steps, Custom APIs, Cloud Flows, Web Resources, and Enabled Virtual Entities.</div>'
          : !ex.ok
          ? '<div style="color:#f14c4c">' + esc(ex.error) + "</div>"
          : '<div class="grid-2"><div>' +
              '<div style="font-weight:600;color:#fff;margin-bottom:4px">Enabled F&amp;O Virtual Entities (' + ex.virtualEntities.length + ')</div>' +
              '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Physical F&amp;O Entity</th><th>Dataverse Logical Name</th></tr></thead><tbody>' + ex.virtualEntities.slice(0, 15).map((v) => "<tr><td><code>" + esc(v.physicalName) + "</code></td><td><code>" + esc(v.logicalName) + "</code></td></tr>").join("") + "</tbody></table></div>" +
              '<div style="font-weight:600;color:#fff;margin:10px 0 4px">Dataverse Solutions (' + ex.solutions.length + ')</div>' +
              '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Solution</th><th>Ver</th><th>Type</th></tr></thead><tbody>' + ex.solutions.slice(0, 15).map((s) => "<tr><td><strong>" + esc(s.friendlyName) + "</strong> <code>" + esc(s.uniqueName) + "</code></td><td>" + esc(s.version) + '</td><td><span class="badge ' + (s.managed ? "" : "badge-teal") + '">' + (s.managed ? "Managed" : "Unmanaged") + "</span></td></tr>").join("") + "</tbody></table></div>" +
              '<div style="font-weight:600;color:#fff;margin:10px 0 4px">Cloud Flows (' + ex.cloudFlows.length + ')</div>' +
              '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Flow</th><th>State</th></tr></thead><tbody>' + ex.cloudFlows.slice(0, 12).map((f) => "<tr><td>" + esc(f.name) + '</td><td><span class="badge ' + (f.state === "Activated" ? "badge-ok" : "") + '">' + esc(f.state) + "</span></td></tr>").join("") + "</tbody></table></div></div>" +
            '<div><div style="font-weight:600;color:#fff;margin-bottom:4px">Plug-in Assemblies (' + ex.pluginAssemblies.length + ") &amp; Packages (" + ex.pluginPackages.length + ')</div>' +
              '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Assembly / Package</th><th>Ver</th><th>Mode</th></tr></thead><tbody>' + ex.pluginAssemblies.slice(0, 12).map((a) => "<tr><td><code>" + esc(a.name) + "</code></td><td>" + esc(a.version) + "</td><td>" + esc(a.isolationMode) + "</td></tr>").join("") + "</tbody></table></div>" +
              '<div style="font-weight:600;color:#fff;margin:10px 0 4px">Plug-in Steps (' + ex.pluginSteps.length + ')</div>' +
              '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Step</th><th>Stage</th><th>Mode</th></tr></thead><tbody>' + ex.pluginSteps.slice(0, 12).map((x) => "<tr><td><code>" + esc(x.name.slice(0, 44)) + "</code></td><td>" + esc(x.stage) + "</td><td>" + esc(x.mode) + "</td></tr>").join("") + "</tbody></table></div>" +
              '<div style="font-weight:600;color:#fff;margin:10px 0 4px">Custom APIs (' + ex.customApis.length + ')</div>' +
              '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Custom API</th><th>Kind</th><th>Binding</th></tr></thead><tbody>' + ex.customApis.slice(0, 10).map((c) => "<tr><td><code>" + esc(c.uniqueName) + "</code></td><td>" + esc(c.kind) + "</td><td>" + esc(c.bindingType) + "</td></tr>").join("") + "</tbody></table></div></div></div>") +
        "</div></div>";
    } else if (st.ppSubTab === "auth") {
      const ae = st.authEnvs;
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>PAC Auth Profiles &amp; Environments (VS Code Tools Parity)</span>' +
        '<button class="tb-btn primary" id="btn-load-pp-auth">Refresh PAC Auth &amp; Envs</button></div><div class="vsc-sec-body">' +
        (!ae
          ? '<div style="color:#8b8b8b">Click <strong>Refresh PAC Auth &amp; Envs</strong> to list local <code>pac auth list</code> and <code>pac env list</code>.</div>'
          : '<div style="font-weight:600;color:#fff;margin-bottom:4px">pac auth list</div><div class="code-scroll" style="max-height:170px;margin-bottom:10px">' + esc(ae.authRaw) + "</div>" +
            '<div style="font-weight:600;color:#fff;margin-bottom:4px">pac env list</div><div class="code-scroll" style="max-height:220px">' + esc(ae.envsRaw) + "</div>") +
        "</div></div>";
    } else if (st.ppSubTab === "alm") {
      body =
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Power Platform Solution ALM (Human-Confirmed Only)</span><span class="badge ' + (isProtected ? "badge-fail" : "badge-blue") + '">' + (isProtected ? "🔒 Read-Only Locked" : "pac solution") + '</span></div><div class="vsc-sec-body">' +
          (isProtected ? '<div style="margin-bottom:8px;color:#f4a261;font-size:11.8px">🔒 Read-Only Safety Lock active (' + esc(lockReason) + '). Local pack, export/unpack, and Solution Checker remain available; importing into this environment is blocked.</div>' : "") +
          '<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">' +
            '<button class="tb-btn primary" data-pp-alm="validate_pack">Hygiene Scan &amp; Pack</button>' +
            '<button class="tb-btn" style="border-color:#4ec9b0" data-pp-alm="export_unpack">Export &amp; Unpack from UDE</button>' +
            '<button class="tb-btn" style="border-color:#cca700" data-pp-alm="solution_checker">Run Solution Checker</button>' +
            '<button class="tb-btn" style="border-color:#007acc" data-pp-alm="deploy"' + lockAttr + '>Pack &amp; Import to UDE</button>' +
            '<a class="tb-btn" href="https://make.powerapps.com" target="_blank" rel="noreferrer">Open Maker Portal ↗</a>' +
          "</div>" +
          (st.almOp ? '<div style="margin-top:10px"><span class="badge ' + (st.almOp.ok ? "badge-ok" : "badge-fail") + '">' + esc(st.almOp.operation) + ": " + (st.almOp.ok ? "OK" : "FAILED") + '</span><div class="code-scroll" style="max-height:240px;margin-top:6px">' + esc(st.almOp.output || st.almOp.error || "") + "</div></div>" : "") +
        "</div></div>";
    }

    // Preserve scroll positions across same-subtab rerenders (e.g. clicking a table in Metadata Browser or an agent)
    const sameSub = editorEl.dataset.ppSub === st.ppSubTab;
    const prevListTop = sameSub ? (editorEl.querySelector(".master-list-scroll")?.scrollTop || 0) : 0;
    const prevPanelTop = sameSub ? (editorEl.querySelector(".panel-scroll")?.scrollTop || 0) : 0;

    // Clean single-line VS Code Editor Tab Header (navigation lives in the contextual Power Platform Explorer sidebar!)
    const isFillSub = st.ppSubTab === "metadata" || st.ppSubTab === "agents" || st.ppSubTab === "connectors";
    editorEl.dataset.ppSub = st.ppSubTab;
    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab pp-ed-tab">' + (PP_ICONS[st.ppSubTab] || iconHtml) +
      "<span>Power Platform Studio · " + esc(activeTabMeta.label) + "</span></div></div>" +
      '<div class="editor-toolbar">' +
        (sol ? '<span class="badge badge-teal" style="margin-right:4px">' + esc(sol.uniqueName) + " v" + esc(sol.version) + "</span>" : "") +
        '<button class="tb-btn" id="btn-pp-ask-chat" style="border-color:#4ec9b0;color:#4ec9b0">Ask Chat</button>' +
      "</div></div>" +
      '<div class="' + (isFillSub ? "panel-fill" : "panel-scroll") + '">' + body + "</div>";

    if (prevListTop > 0) {
      const ml = editorEl.querySelector(".master-list-scroll");
      if (ml) ml.scrollTop = prevListTop;
    }
    if (prevPanelTop > 0) {
      const ps = editorEl.querySelector(".panel-scroll");
      if (ps) ps.scrollTop = prevPanelTop;
    }

    const withBusy = async (btnId, label, fn) => {
      const btn = typeof btnId === "string" ? document.getElementById(btnId) : btnId;
      const orig = btn ? btn.textContent : "";
      if (btn) { btn.disabled = true; btn.textContent = label || "Loading…"; }
      try {
        await fn();
      } catch (err) {
        setStatus("Error: " + (err?.message || String(err)));
      } finally {
        if (btn && btn.isConnected) { btn.disabled = false; btn.textContent = orig; }
      }
    };

    document.getElementById("btn-pp-ask-chat")?.addEventListener("click", () => {
      askChat(`I am currently in Dynamics UDE Studio → Power Platform Studio → "${activeTabMeta.label}" (solution: ${sol?.uniqueName || "none"}). Please assist with this Power Platform view.`);
    });

    // Wire events
    editorEl.querySelectorAll("[data-pp-sub]").forEach((b) => b.addEventListener("click", () => { st.ppSubTab = b.dataset.ppSub; rerender(); }));
    editorEl.querySelectorAll("[data-pp-ent]").forEach((b) => b.addEventListener("click", () => { st.ppSelectedEntity = b.dataset.ppEnt; rerender(); }));
    editorEl.querySelectorAll("[data-run-view]").forEach((b) => b.addEventListener("click", async () => {
      const activeEnt = sol?.entities.find((e) => e.logicalName === st.ppSelectedEntity) || sol?.entities[0];
      const v = activeEnt?.views?.[Number(b.dataset.runView)];
      if (!v || !v.fetchXml) return;
      const setName = activeEnt.logicalName.endsWith("y") ? activeEnt.logicalName.slice(0, -1) + "ies" : activeEnt.logicalName + "s";
      st.fetchEntitySet = setName;
      st.fetchXml = v.fetchXml;
      st.queryMode = "fetchxml";
      st.ppSubTab = "query";
      setStatus("Dynamics UDE Studio · Running FetchXML…");
      st.queryResult = await api("/api/pp/fetchxml", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ entitySet: setName, fetchXml: v.fetchXml }) });
      rerender();
      setStatus(st.queryResult.ok ? `FetchXML returned ${st.queryResult.count} row(s)` : "FetchXML error");
    }));

    // 1. Metadata Browser
    const loadMetaTables = async (qVal, btnEl) => {
      await withBusy(btnEl || "btn-load-meta", "Loading…", async () => {
        st.metaFilter = qVal;
        setStatus("Loading live Dataverse EntityDefinitions…");
        st.metaTables = await api("/api/pp/metadata/tables?q=" + encodeURIComponent(st.metaFilter));
        rerender();
        setStatus(st.metaTables.ok ? `Loaded ${st.metaTables.total} Dataverse tables` : st.metaTables.error);
      });
    };
    document.getElementById("pp-meta-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      await loadMetaTables(document.getElementById("pp-meta-q").value.trim(), "btn-load-meta");
    });
    editorEl.querySelectorAll("[data-meta-chip]").forEach((b) => b.addEventListener("click", () => loadMetaTables(b.dataset.metaChip, b)));
    editorEl.querySelectorAll("[data-meta-tbl]").forEach((tr) => tr.addEventListener("click", async () => {
      const name = tr.dataset.metaTbl;
      setStatus("Loading metadata for " + name + "…");
      st.metaDetail = await api("/api/pp/metadata/table?name=" + encodeURIComponent(name));
      rerender();
      setStatus(st.metaDetail.ok ? `Loaded ${st.metaDetail.attributes.length} attributes for ${name}` : st.metaDetail.error);
    }));
    document.getElementById("btn-meta-to-sql")?.addEventListener("click", () => {
      const md = st.metaDetail?.entity;
      if (!md) return;
      st.sqlText = `SELECT TOP 15 ${md.primaryName || md.primaryId}, ${md.primaryId} FROM ${md.logicalName}`;
      st.queryMode = "sql";
      st.ppSubTab = "query";
      rerender();
    });
    document.getElementById("btn-meta-to-ts")?.addEventListener("click", () => {
      const md = st.metaDetail?.entity;
      if (!md) return;
      st.codegenEntities = md.logicalName;
      st.codegenMode = "typescript";
      st.ppSubTab = "codegen";
      rerender();
    });

    // 2. Plug-in Trace Logs
    document.getElementById("btn-load-traces")?.addEventListener("click", () => withBusy("btn-load-traces", "Loading…", async () => {
      st.traceFilter = document.getElementById("pp-tr-q").value.trim();
      st.traceErrorsOnly = document.getElementById("pp-tr-err").checked;
      setStatus("Querying live plugintracelogs…");
      st.traces = await api(`/api/pp/plugin-traces?q=${encodeURIComponent(st.traceFilter)}&errorsOnly=${st.traceErrorsOnly ? "1" : "0"}`);
      rerender();
      setStatus(st.traces.ok ? `Loaded ${st.traces.count} plug-in trace log(s)` : st.traces.error);
    }));
    editorEl.querySelectorAll("[data-tr-id]").forEach((r) => r.addEventListener("click", () => { st.selectedTraceId = r.dataset.trId; rerender(); }));
    document.getElementById("btn-ask-trace")?.addEventListener("click", () => {
      const sel = st.traces?.logs?.find((l) => l.id === st.selectedTraceId) || st.traces?.logs?.[0];
      if (!sel) return;
      askChat(`Help me debug this Dataverse plug-in trace log:\nType: ${sel.typeName}\nMessage/Entity: ${sel.messageName} on ${sel.entity}\nDuration: ${sel.durationMs}ms (Depth ${sel.depth})\nException:\n${sel.exception || "(none)"}\nTrace:\n${sel.trace.slice(0, 800)}`);
    });

    // 3. Solution Layers
    document.getElementById("btn-load-layers")?.addEventListener("click", () => withBusy("btn-load-layers", "Inspecting…", async () => {
      st.layersSolution = document.getElementById("pp-ly-sol").value.trim();
      setStatus("Inspecting live msdyn_componentlayers & dependencies…");
      st.layers = await api("/api/pp/layers?solution=" + encodeURIComponent(st.layersSolution));
      rerender();
      setStatus(st.layers.ok ? `Inspected ${st.layers.components.length} components (${st.layers.activeLayerWarnings.length} Active layer warning(s))` : st.layers.error);
    }));
    editorEl.querySelectorAll("[data-rm-layer]").forEach((b) => b.addEventListener("click", async () => {
      if (!window.confirm(`Remove Active unmanaged solution layer from ${b.dataset.rmType} (${b.dataset.rmLayer})?`)) return;
      const res = await api("/api/pp/layers/remove-active", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ componentId: b.dataset.rmLayer, layerComponentName: b.dataset.rmType, confirm: true }),
      });
      st.layerMsg = res.message || res.error || "Done";
      st.layers = await api("/api/pp/layers?solution=" + encodeURIComponent(st.layersSolution));
      rerender();
    }));

    // 4. Env Vars & Conns
    document.getElementById("btn-load-envconns")?.addEventListener("click", () => withBusy("btn-load-envconns", "Loading…", async () => {
      setStatus("Loading live Environment Variables & Connection References…");
      st.envConns = await api("/api/pp/envvars-conns");
      rerender();
      setStatus(st.envConns.ok ? `Loaded ${st.envConns.envVars.length} EnvVars, ${st.envConns.connectionReferences.length} Connection References` : st.envConns.error);
    }));
    editorEl.querySelectorAll("[data-save-ev]").forEach((b) => b.addEventListener("click", async () => {
      const idx = Number(b.dataset.saveEv);
      const v = st.envConns?.envVars?.[idx];
      const newVal = document.getElementById("ev-val-" + idx)?.value ?? "";
      if (!v || !window.confirm(`Update live Environment Variable '${v.schemaName}' to '${newVal}'?`)) return;
      const res = await api("/api/pp/envvars/update", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ definitionId: v.definitionId, schemaName: v.schemaName, currentValueId: v.currentValueId, value: newVal, confirm: true }),
      });
      st.envMsg = res.message || res.error || "Updated";
      st.envConns = await api("/api/pp/envvars-conns");
      rerender();
    }));

    // 5. Request Studio
    editorEl.querySelectorAll("[data-req-preset]").forEach((b) => b.addEventListener("click", () => { st.reqMethod = "GET"; st.reqPath = b.dataset.reqPreset; rerender(); }));
    editorEl.querySelectorAll("[data-req-lang]").forEach((b) => b.addEventListener("click", () => { st.reqCodeLang = b.dataset.reqLang; rerender(); }));
    document.getElementById("req-allow-w")?.addEventListener("change", (e) => { st.reqAllowWrite = e.target.checked; if (!st.reqAllowWrite) st.reqMethod = "GET"; rerender(); });
    document.getElementById("req-method")?.addEventListener("change", (e) => { st.reqMethod = e.target.value; rerender(); });
    document.getElementById("pp-req-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      st.reqMethod = document.getElementById("req-method").value;
      st.reqPath = document.getElementById("req-path").value.trim();
      const bEl = document.getElementById("req-body");
      if (bEl) st.reqBody = bEl.value;
      let confirm = false;
      if (st.reqMethod !== "GET") {
        if (!window.confirm(`Confirm live ${st.reqMethod} request to Dataverse: ${st.reqPath}?`)) return;
        confirm = true;
      }
      setStatus(`Sending ${st.reqMethod} ${st.reqPath}…`);
      st.reqResult = await api("/api/pp/request", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ method: st.reqMethod, relativePath: st.reqPath, body: st.reqMethod === "GET" || st.reqMethod === "DELETE" ? null : st.reqBody, allowWrite: st.reqAllowWrite, confirm }),
      });
      rerender();
      setStatus(st.reqResult.ok ? `HTTP ${st.reqResult.status} (${st.reqResult.durationMs}ms)` : "Request error");
    });

    // 6. FetchXML & SQL
    editorEl.querySelectorAll("[data-qmode]").forEach((b) => b.addEventListener("click", () => { st.queryMode = b.dataset.qmode; rerender(); }));
    document.getElementById("fx-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      st.fetchEntitySet = document.getElementById("fx-set").value.trim();
      st.fetchXml = document.getElementById("fx-xml").value.trim();
      setStatus("Executing FetchXML…");
      st.queryResult = await api("/api/pp/fetchxml", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ entitySet: st.fetchEntitySet, fetchXml: st.fetchXml }) });
      rerender();
      setStatus(st.queryResult.ok ? `Returned ${st.queryResult.count} row(s)` : st.queryResult.error);
    });
    document.getElementById("sql-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      st.sqlText = document.getElementById("sql-txt").value.trim();
      setStatus("Transpiling SQL → FetchXML and executing live…");
      st.queryResult = await api("/api/pp/sql", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ sql: st.sqlText }) });
      rerender();
      setStatus(st.queryResult.ok ? `SQL returned ${st.queryResult.count} row(s)` : st.queryResult.error);
    });
    document.getElementById("btn-sql-transpile")?.addEventListener("click", async () => {
      st.sqlText = document.getElementById("sql-txt").value.trim();
      const res = await api("/api/pp/sql", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ sql: st.sqlText, transpileOnly: true }) });
      st.queryResult = res;
      if (res.ok) { st.fetchXml = res.fetchXml; }
      rerender();
    });
    document.getElementById("btn-export-csv")?.addEventListener("click", () => {
      if (st.queryResult?.rows?.length) downloadCsv("dataverse-query.csv", st.queryResult.columns, st.queryResult.rows);
    });

    // 7. Security Matrix
    document.getElementById("btn-load-sec")?.addEventListener("click", () => withBusy("btn-load-sec", "Loading…", async () => {
      setStatus("Loading Dataverse Security Roles & Privilege Matrix…");
      st.secData = await api("/api/pp/security/roles?roleId=" + encodeURIComponent(st.secRoleId));
      if (st.secData?.users?.[0] && !st.secAccess.userId) st.secAccess.userId = st.secData.users[0].id;
      rerender();
      setStatus(st.secData.ok ? `Loaded ${st.secData.roles.length} roles (${st.secData.matrix.length} table privilege rows)` : st.secData.error);
    }));
    document.getElementById("sec-role-sel")?.addEventListener("change", async (e) => {
      st.secRoleId = e.target.value;
      st.secData = await api("/api/pp/security/roles?roleId=" + encodeURIComponent(st.secRoleId));
      rerender();
    });
    document.getElementById("sec-acc-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      st.secAccess.userId = document.getElementById("sec-user").value;
      st.secAccess.entitySet = document.getElementById("sec-set").value.trim();
      st.secAccess.recordId = document.getElementById("sec-rec").value.trim();
      st.secAccess.result = await api("/api/pp/security/access", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(st.secAccess) });
      rerender();
    });

    // 8. Flow Runs & Solution Flows Design Panel
    document.getElementById("btn-kpi-flows")?.addEventListener("click", () => {
      st.ppSubTab = "flows_design";
      rerender();
    });
    const loadLiveRuns = async () => {
      setStatus("Loading live Cloud Flows & run history…");
      const solParam = st.flowRunsScope === "solution" && sol ? "&solution=" + encodeURIComponent(sol.uniqueName) : "";
      st.flowData = await api("/api/pp/flow-runs?workflowId=" + encodeURIComponent(st.flowId) + solParam);
      rerender();
      setStatus(st.flowData.ok ? `Loaded ${st.flowData.flows.length} Cloud Flow(s)` : st.flowData.error);
    };
    document.getElementById("btn-load-flows")?.addEventListener("click", () => withBusy("btn-load-flows", "Loading…", loadLiveRuns));
    editorEl.querySelectorAll("[data-flow-runs-scope]").forEach((b) => b.addEventListener("click", async () => {
      st.flowRunsScope = b.dataset.flowRunsScope;
      st.flowId = "";
      await loadLiveRuns();
    }));
    document.getElementById("pp-flow-sel")?.addEventListener("change", async (e) => {
      st.flowId = e.target.value;
      await loadLiveRuns();
    });
    document.getElementById("btn-runs-to-design")?.addEventListener("click", () => {
      if (st.flowData?.selectedFlow?.id) {
        st.ppSelectedFlowKey = st.flowData.selectedFlow.id;
        st.ppSubTab = "flows_design";
        rerender();
      }
    });
    editorEl.querySelectorAll("[data-diag-flow]").forEach((b) => b.addEventListener("click", () => {
      const rn = st.flowData?.runs?.[Number(b.dataset.diagFlow)];
      if (rn) askChat(`Diagnose this failed Power Automate Cloud Flow run for '${st.flowData.selectedFlow?.name}': status=${rn.status}, errorCode=${rn.errorCode}, errorMessage=${rn.errorMessage}`);
    }));

    const loadFlowCatalog = async (workflowId = "") => {
      setStatus("Querying Dataverse solution flows & drift…");
      const solParam = sol ? "solution=" + encodeURIComponent(sol.uniqueName) : "";
      const secParam = st.flowCatalogIncludeSecondary ? "&includeSecondary=1" : "";
      const wfParam = workflowId ? "&workflowId=" + encodeURIComponent(workflowId) : "";
      const res = await api("/api/pp/flows-catalog?" + solParam + secParam + wfParam);
      if (workflowId && res.ok && res.detail) {
        st.flowCatalogDetail = res.detail;
      } else {
        st.flowCatalog = res;
        if (res.ok && res.detail) st.flowCatalogDetail = res.detail;
      }
      rerender();
      setStatus(res.ok ? `Loaded ${res.flows?.length || 0} live flow(s)` : res.error);
    };
    document.getElementById("btn-load-flow-catalog")?.addEventListener("click", () => withBusy("btn-load-flow-catalog", "Loading…", () => loadFlowCatalog()));
    document.getElementById("btn-empty-load-flows")?.addEventListener("click", () => withBusy("btn-empty-load-flows", "Loading…", () => loadFlowCatalog()));
    document.getElementById("chk-flow-secondary")?.addEventListener("change", (e) => {
      st.flowCatalogIncludeSecondary = e.target.checked;
      if (st.flowCatalog) loadFlowCatalog();
      else rerender();
    });
    editorEl.querySelectorAll("[data-fl-filter]").forEach((b) => b.addEventListener("click", () => {
      st.flowCatalogFilter = b.dataset.flFilter;
      rerender();
    }));
    editorEl.querySelectorAll("[data-pick-flow]").forEach((tr) => tr.addEventListener("click", () => {
      st.ppSelectedFlowKey = tr.dataset.pickFlow;
      rerender();
    }));
    document.getElementById("btn-flow-load-def")?.addEventListener("click", () => withBusy("btn-flow-load-def", "Loading…", () => loadFlowCatalog(st.ppSelectedFlowKey)));
    document.getElementById("btn-flow-view-runs")?.addEventListener("click", async () => {
      st.flowId = st.ppSelectedFlowKey;
      st.flowRunsScope = "all";
      st.ppSubTab = "flows";
      rerender();
      await loadLiveRuns();
    });
    const promptCloudFlow = () => askChat(`Author a solution-aware event-driven Power Automate Cloud Flow inside unpacked solution '${sol ? sol.uniqueName : "your active solution"}' using Microsoft's official power-automate skills (build-flow / create-flow) and portable Connection References.`);
    const promptAgentFlow = () => askChat(`Author a Copilot Studio Agent Flow using the official Copilot Studio MCP server (manage_workflows) and link it to solution '${sol ? sol.uniqueName : "your active solution"}'.`);
    document.getElementById("btn-chat-cloud-flow")?.addEventListener("click", promptCloudFlow);
    document.getElementById("btn-empty-cloud-flow")?.addEventListener("click", promptCloudFlow);
    document.getElementById("btn-chat-agent-flow")?.addEventListener("click", promptAgentFlow);
    document.getElementById("btn-empty-agent-flow")?.addEventListener("click", promptAgentFlow);
    document.getElementById("btn-flow-chat-edit")?.addEventListener("click", () => {
      const fName = st.flowCatalogDetail?.name || (sol?.flows || []).find((f) => (f.workflowId || f.fileName) === st.ppSelectedFlowKey)?.name || st.ppSelectedFlowKey;
      askChat(`Inspect, diagnose, or edit Power Automate / Agent Flow '${fName}' (solution '${sol ? sol.uniqueName : ""}') using the official flow skills (diagnose-flow / build-flow / manage_workflows).`);
    });

    // 9. Ribbon & WebRes
    document.getElementById("btn-load-ribbon")?.addEventListener("click", () => withBusy("btn-load-ribbon", "Scanning…", async () => {
      setStatus("Scanning unpacked RibbonDiff.xml & live Web Resources…");
      st.ribbonWeb = await api("/api/pp/ribbon-webres");
      rerender();
      setStatus("Ribbon & Web Resources loaded.");
    }));

    // 10. Codegen
    document.getElementById("pp-cg-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      st.codegenMode = document.getElementById("cg-mode").value;
      st.codegenEntities = document.getElementById("cg-ents").value.trim();
      const confirm = st.codegenMode === "earlybound_cs" ? window.confirm(`Run 'pac modelbuilder build' for ${st.codegenEntities}?`) : false;
      if (st.codegenMode === "earlybound_cs" && !confirm) return;
      setStatus("Generating Dataverse types…");
      st.codegenResult = await api("/api/pp/codegen", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ mode: st.codegenMode, entities: st.codegenEntities, confirm }) });
      rerender();
    });
    document.getElementById("btn-cg-save")?.addEventListener("click", async () => {
      st.codegenMode = document.getElementById("cg-mode").value;
      st.codegenEntities = document.getElementById("cg-ents").value.trim();
      if (!window.confirm(`Generate and write ${st.codegenMode} files into src/power-platform/generated/?`)) return;
      st.codegenResult = await api("/api/pp/codegen", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ mode: st.codegenMode, entities: st.codegenEntities, confirm: true }) });
      rerender();
    });

    // 11. Translations
    document.getElementById("btn-load-trans")?.addEventListener("click", async () => {
      st.transFilter = document.getElementById("pp-tr-f").value;
      st.translations = await api("/api/pp/translations");
      rerender();
    });
    document.getElementById("pp-tr-f")?.addEventListener("input", (e) => { st.transFilter = e.target.value; rerender(); });
    document.getElementById("btn-trans-csv")?.addEventListener("click", () => {
      if (st.translations?.rows?.length) downloadCsv("dataverse-translations.csv", ["lcid", "tag", "text", "file"], st.translations.rows);
    });

    // 12. Pro-Code Artifacts
    document.getElementById("btn-load-procode")?.addEventListener("click", async () => {
      st.procode = await api("/api/pp/procode");
      rerender();
    });

    // 13-16. Copilot Studio Agents, Power Pages & Code Apps, Connectors & AI Prompts, Governance & Seed Data
    document.getElementById("btn-load-agents")?.addEventListener("click", () => withBusy("btn-load-agents", "Loading…", async () => {
      setStatus("Loading live Copilot Studio agents (bots & botcomponents)…");
      st.agentsData = await api("/api/pp/copilot-agents");
      if (st.agentsData?.agents?.length && !st.agentsData.agents.some((a) => a.id === st.selectedAgentId)) {
        st.selectedAgentId = st.agentsData.agents[0].id;
      }
      rerender();
      setStatus(st.agentsData.ok ? `Loaded ${st.agentsData.agents.length} Copilot Studio agent(s)` : st.agentsData.error);
    }));
    editorEl.querySelectorAll("[data-pick-agent]").forEach((tr) => tr.addEventListener("click", async () => {
      const botId = tr.dataset.pickAgent;
      st.selectedAgentId = botId;
      const agent = st.agentsData?.agents?.find((a) => a.id === botId);
      rerender();
      if (agent && !agent._loadedDetail && agent.components.length === 0) {
        setStatus(`Loading components for ${agent.name}…`);
        const detail = await api("/api/pp/copilot-agents/components?botId=" + encodeURIComponent(botId));
        agent._loadedDetail = true;
        if (detail.ok) {
          agent.components = detail.components;
          agent.componentCount = detail.componentCount;
          agent.topicCount = detail.topicCount;
          agent.toolCount = detail.toolCount;
          agent.knowledgeCount = detail.knowledgeCount;
          agent.triggerCount = detail.triggerCount;
          rerender();
          setStatus(`Loaded ${detail.componentCount} component(s) for ${agent.name}`);
        }
      }
    }));
    document.getElementById("btn-mcp-credits")?.addEventListener("click", () => {
      askChat("Use the Copilot Studio MCP server (`get_consumption`: `environment_capacity` and `agents_and_workflows_usage`) to report current Copilot Credit capacity and usage for this environment. Don't change anything.");
    });
    document.getElementById("btn-mcp-edit-agent")?.addEventListener("click", () => {
      const sel = st.agentsData?.agents?.find((a) => a.id === st.selectedAgentId) || st.agentsData?.agents?.[0];
      if (sel) askChat(`Use the Copilot Studio MCP server (read \`get_copilot_studio_skills(name="agent-authoring")\` first, then \`manage_agents\`) to inspect agent "${sel.name}" (${sel.schemaName}) and summarize its instructions, tools, and knowledge sources. Do not publish.`);
    });
    document.getElementById("btn-mcp-eval-agent")?.addEventListener("click", () => {
      const sel = st.agentsData?.agents?.find((a) => a.id === st.selectedAgentId) || st.agentsData?.agents?.[0];
      if (sel) askChat(`Use the Copilot Studio MCP server (\`manage_agents\` evaluation actions + \`testing-and-credits\` skill) to list and summarize evaluation suites and recent evaluation runs for agent "${sel.name}" (${sel.schemaName}).`);
    });
    editorEl.querySelectorAll("[data-pac-bot]").forEach((b) => b.addEventListener("click", async () => {
      const sel = st.agentsData?.agents?.find((a) => a.id === st.selectedAgentId) || st.agentsData?.agents?.[0];
      const op = b.dataset.pacBot;
      if (!sel || !window.confirm(`Confirm \`pac copilot ${op}\` for "${sel.schemaName}" into src/power-platform/agents/${sel.schemaName}?`)) return;
      setStatus(`Running pac copilot ${op}…`);
      st.pacAgentOp = await api("/api/pp/copilot-agents/pac", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ operation: op, schemaName: sel.schemaName, confirm: true }) });
      rerender();
    }));
    document.getElementById("btn-load-pages")?.addEventListener("click", () => withBusy("btn-load-pages", "Scanning…", async () => {
      setStatus("Scanning Power Pages sites, Table Permissions & Power Apps Code Apps…");
      st.pagesData = await api("/api/pp/pages-codeapps");
      rerender();
      setStatus("Power Pages & Code Apps loaded.");
    }));
    document.getElementById("btn-load-connai")?.addEventListener("click", () => withBusy("btn-load-connai", "Loading…", async () => {
      setStatus("Loading Custom Connectors, AI Builder Prompts & Power Fx Plug-ins…");
      st.connAiData = await api("/api/pp/connectors-ai");
      if (!st.connAiCat) {
        st.connAiCat = st.connAiData.connectors?.length ? "connectors" : st.connAiData.aiPrompts?.length ? "prompts" : "fx";
      }
      rerender();
      setStatus("Connectors, AI Prompts & Power Fx Plug-ins loaded.");
    }));
    editorEl.querySelectorAll("[data-ca-cat]").forEach((b) => b.addEventListener("click", () => { st.connAiCat = b.dataset.caCat; rerender(); }));
    document.getElementById("ca-filter")?.addEventListener("input", (e) => {
      st.connAiFilter = e.target.value;
      rerender();
      const inp = document.getElementById("ca-filter");
      if (inp) { inp.focus(); inp.setSelectionRange(inp.value.length, inp.value.length); }
    });
    document.getElementById("btn-load-gov")?.addEventListener("click", () => withBusy("btn-load-gov", "Loading…", async () => {
      setStatus("Running pac pipeline, governance & licensing checks…");
      st.govData = await api("/api/pp/governance");
      rerender();
      setStatus("Governance, Pipelines & Seed Data loaded.");
    }));
    document.getElementById("pp-seed-export")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      st.seedEntitySet = document.getElementById("seed-set").value.trim();
      st.seedSelect = document.getElementById("seed-sel").value.trim();
      if (!window.confirm(`Export synthetic/config seed data from '${st.seedEntitySet}' into src/power-platform/seed-data/${st.seedEntitySet}.seed.json?`)) return;
      const res = await api("/api/pp/seed-data/export", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ entitySet: st.seedEntitySet, select: st.seedSelect, confirm: true }) });
      st.seedMsg = res.ok ? `Exported ${res.count} rows to ${res.relativePath}` : res.error;
      st.govData = await api("/api/pp/governance");
      rerender();
    });
    editorEl.querySelectorAll("[data-upsert-seed]").forEach((b) => b.addEventListener("click", async () => {
      const file = b.dataset.upsertSeed;
      if (!window.confirm(`Confirm inserting seed records from '${file}' into your active UDE?`)) return;
      const res = await api("/api/pp/seed-data/upsert", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ fileName: file, confirm: true }) });
      st.seedMsg = res.ok ? `Inserted ${res.succeeded}/${res.attempted} rows into ${res.entitySet}` : (res.errors?.join("; ") || res.error);
      rerender();
    }));

    // Live Explorer, Auth, ALM
    document.getElementById("btn-load-pp-explorer")?.addEventListener("click", () => withBusy("btn-load-pp-explorer", "Loading…", async () => {
      setStatus("Loading live Power Platform Explorer…");
      st.explorer = await api("/api/pp/explorer");
      rerender();
      setStatus(st.explorer.ok ? `Loaded ${st.explorer.solutions.length} solutions & ${st.explorer.virtualEntities.length} Virtual Entities` : st.explorer.error);
    }));
    document.getElementById("btn-load-pp-auth")?.addEventListener("click", () => withBusy("btn-load-pp-auth", "Loading…", async () => {
      setStatus("Running pac auth list & pac env list…");
      st.authEnvs = await api("/api/pp/auth-envs");
      rerender();
      setStatus("PAC Auth & Environments loaded.");
    }));
    editorEl.querySelectorAll("[data-pp-alm]").forEach((b) => b.addEventListener("click", async () => {
      const op = b.dataset.ppAlm;
      const solName = sol?.uniqueName || "MyFactoryCore";
      if (!window.confirm(`Confirm Power Platform ALM '${op}' for solution '${solName}'?`)) return;
      setStatus(`Running ${op}…`);
      st.almOp = await api("/api/pp/alm", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ operation: op, solutionName: solName, confirm: true }) });
      if (st.almOp.ok) await reloadAll();
      rerender();
    }));
  }

  // =========================================================================
  // WORKFLOW COCKPIT & MORNING DOCTOR TAB
  // =========================================================================
  function applyDoctorBadge(doc) {
    const pill = document.getElementById("doctor-pill");
    if (!pill || !doc) return;
    const color = doc.overall === "pass" ? "#73c991" : doc.overall === "warn" ? "#cca700" : "#f14c4c";
    const label = doc.overall === "pass" ? "Healthy" : doc.overall === "warn" ? "Warnings" : "Action Needed";
    pill.innerHTML = `<span style="color:${color}">●</span> Doctor: ${label}`;
  }

  async function refreshDoctorBadge(api, force = false) {
    if (!force && st.doctor) {
      applyDoctorBadge(st.doctor);
      return;
    }
    const pill = document.getElementById("doctor-pill");
    if (!pill) return;
    try {
      const doc = await api(force ? "/api/dx/doctor?force=1" : "/api/dx/doctor");
      st.doctor = doc;
      applyDoctorBadge(doc);
    } catch {
      pill.textContent = "● Doctor";
    }
  }

  function resetLiveCaches() {
    st.explorer = null;
    st.authEnvs = null;
    st.almOp = null;
    st.metaTables = null;
    st.metaDetail = null;
    st.traces = null;
    st.selectedTraceId = "";
    st.layers = null;
    st.layerMsg = "";
    st.envConns = null;
    st.envMsg = "";
    st.reqAllowWrite = false;
    st.reqMethod = "GET";
    st.reqResult = null;
    st.queryResult = null;
    st.secRoleId = "";
    st.secData = null;
    st.secAccess.result = null;
    st.flowId = "";
    st.flowData = null;
    st.flowCatalog = null;
    st.flowCatalogDetail = null;
    st.ppSelectedFlowKey = "";
    st.ribbonWeb = null;
    st.webResMsg = "";
    st.codegenResult = null;
    st.agentsData = null;
    st.selectedAgentId = "";
    st.pacAgentOp = null;
    st.pagesData = null;
    st.connAiData = null;
    st.govData = null;
    st.seedMsg = "";
    st.erpSkillsData = null;
    st.erpSkillMsg = "";
    st.doctor = null;
    st.doctorFixMsg = "";
  }

  const DOC_ICONS = {
    az: '<svg width="15" height="15" viewBox="0 0 16 16" fill="#3794ff"><path d="M8.7 1.5L3 13.5h3.1l1.2-2.8h4.2l1.1 2.8H15L9.9 1.5H8.7zm-.5 6.8L9.5 4.8l1.3 3.5H8.2z"/></svg>',
    pac: '<svg width="15" height="15" viewBox="0 0 16 16" fill="#4ec9b0"><path d="M8 1.5L14.5 5v6L8 14.5 1.5 11V5L8 1.5zm0 1.4L3 5.6 8 8.3l5-2.7L8 2.9z"/></svg>',
    refmeta: '<svg width="15" height="15" viewBox="0 0 16 16" fill="#c586c0"><path d="M2 2.5h12v11H2v-11zm1.3 2.5v2h4V5h-4zm5.2 0v2h4.2V5H8.5zM3.3 8.2v2h4v-2h-4zm5.2 0v2h4.2v-2H8.5z"/></svg>',
    localdb: '<svg width="15" height="15" viewBox="0 0 16 16" fill="#cca700"><path d="M8 2c3.5 0 6 1.1 6 2.5v7c0 1.4-2.5 2.5-6 2.5s-6-1.1-6-2.5v-7C2 3.1 4.5 2 8 2zm0 1.3c-2.7 0-4.6.7-4.6 1.2S5.3 5.7 8 5.7s4.6-.7 4.6-1.2S10.7 3.3 8 3.3z"/></svg>',
    gh: '<svg width="15" height="15" viewBox="0 0 16 16" fill="#cccccc"><path d="M8 1.5a6.5 6.5 0 0 0-2 12.7c.3.1.4-.1.4-.3v-1.2c-1.8.4-2.2-.8-2.2-.8-.3-.8-.7-1-.7-1-.6-.4 0-.4 0-.4.7 0 1 .7 1 .7.6 1 1.5.7 1.9.5.1-.4.2-.7.4-.9-1.4-.2-2.9-.7-2.9-3.2 0-.7.2-1.3.7-1.7-.1-.2-.3-.8.1-1.7 0 0 .5-.2 1.8.7a6.3 6.3 0 0 1 3.2 0c1.3-.9 1.8-.7 1.8-.7.4.9.2 1.5.1 1.7.5.4.7 1 .7 1.7 0 2.5-1.5 3-2.9 3.2.2.2.5.6.5 1.2v1.8c0 .2.1.4.4.3A6.5 6.5 0 0 0 8 1.5z"/></svg>',
    git: '<svg width="15" height="15" viewBox="0 0 16 16" fill="#73c991"><path d="M5 2a2 2 0 1 0 1 3.7v4.6a2 2 0 1 0 1.4 0V8.2c.6.4 1.4.6 2.3.6H11v1.5a2 2 0 1 0 1.4 0V8.2c0-.4-.3-.8-.8-.8H9.7c-1 0-1.9-.5-2.3-1.2V5.7A2 2 0 0 0 5 2z"/></svg>',
  };

  function renderReadinessGauge(doc) {
    const total = doc.checks.length || 1;
    const passed = doc.checks.filter((c) => c.status === "pass").length;
    const pct = Math.round((passed / total) * 100);
    const r = 24;
    const circ = 2 * Math.PI * r;
    const offset = circ * (1 - passed / total);
    const stroke = doc.overall === "pass" ? "#73c991" : doc.overall === "warn" ? "#cca700" : "#f14c4c";
    return `<svg width="62" height="62" viewBox="0 0 62 62" style="flex-shrink:0">
      <circle cx="31" cy="31" r="${r}" fill="none" stroke="#333842" stroke-width="5.5"/>
      <circle cx="31" cy="31" r="${r}" fill="none" stroke="${stroke}" stroke-width="5.5" stroke-linecap="round"
        stroke-dasharray="${circ.toFixed(1)}" stroke-dashoffset="${offset.toFixed(1)}" transform="rotate(-90 31 31)"/>
      <text x="31" y="34.5" text-anchor="middle" fill="#ffffff" font-size="12.5" font-weight="700">${passed}/${total}</text>
    </svg>`;
  }

  function renderVsCodeGitGraph(graph) {
    if (!graph || !graph.commits || !graph.commits.length) {
      return '<div style="padding:12px;color:#8b8b8b">No Git commit history found.</div>';
    }
    const LANE_COLORS = ["#b180d7", "#cca700", "#4ec9b0", "#f48771", "#73c991", "#75beff", "#c586c0"];
    const laneColor = (laneIdx, isOutgoing) => (laneIdx === 0 && isOutgoing ? "#3794ff" : LANE_COLORS[laneIdx % LANE_COLORS.length]);
    const LANE_W = 14;
    const PAD_X = 11;
    const lx = (i) => PAD_X + i * LANE_W;

    // Precompute lane layout for every commit row
    let lanes = [];
    const layoutRows = [];
    let maxLanes = 2;

    for (const c of graph.commits) {
      const lanesIn = lanes.slice();
      let col = lanes.indexOf(c.hash);
      if (col === -1) {
        col = lanes.indexOf(null);
        if (col === -1) { col = lanes.length; lanes.push(c.hash); }
        else { lanes[col] = c.hash; }
      }
      // Find any duplicate incoming lanes converging onto c.hash
      const converging = [];
      for (let i = 0; i < lanes.length; i++) {
        if (i !== col && lanes[i] === c.hash) {
          converging.push(i);
          lanes[i] = null;
        }
      }

      // Compute outgoing parent lane assignments
      const parentEdges = [];
      if (c.parents.length === 0) {
        lanes[col] = null;
      } else {
        // First parent continues in col unless already present in another lane
        const p0 = c.parents[0];
        const existingP0 = lanes.indexOf(p0);
        if (existingP0 !== -1 && existingP0 !== col) {
          parentEdges.push({ from: col, to: existingP0, color: laneColor(col, c.isOutgoing) });
          lanes[col] = null;
        } else {
          lanes[col] = p0;
          parentEdges.push({ from: col, to: col, color: laneColor(col, c.isOutgoing) });
        }
        // Secondary parents (merges!) fork cleanly to another lane
        for (let pi = 1; pi < c.parents.length; pi++) {
          const p = c.parents[pi];
          let pCol = lanes.indexOf(p);
          if (pCol === -1) {
            pCol = lanes.indexOf(null);
            if (pCol === -1) { pCol = lanes.length; lanes.push(p); }
            else { lanes[pCol] = p; }
          }
          parentEdges.push({ from: col, to: pCol, color: laneColor(pCol, false) });
        }
      }
      // Trim trailing null lanes
      while (lanes.length && lanes[lanes.length - 1] === null) lanes.pop();
      const rowMax = Math.max(lanesIn.length, lanes.length, col + 1);
      if (rowMax > maxLanes) maxLanes = rowMax;

      layoutRows.push({
        c,
        col,
        lanesIn,
        lanesOut: lanes.slice(),
        converging,
        parentEdges,
      });
    }

    const svgW = Math.max(32, PAD_X * 2 + (Math.min(maxLanes, 7) - 1) * LANE_W);
    let html = '<div class="gg-wrap">';
    if (graph.ahead > 0 || graph.behind > 0) {
      html += `<div class="gg-outgoing-bar">` +
        `<svg width="14" height="14" viewBox="0 0 16 16" fill="#3794ff"><circle cx="8" cy="8" r="5" fill="none" stroke="#3794ff" stroke-width="1.6" stroke-dasharray="2.5 2"/></svg>` +
        `<strong>Outgoing Changes</strong> <code>${esc(graph.branch)}</code>` +
        (graph.ahead > 0 ? `<span class="badge badge-blue">↑ ${graph.ahead} ahead</span>` : "") +
        (graph.behind > 0 ? `<span class="badge badge-warn">↓ ${graph.behind} behind</span>` : "") +
        `</div>`;
    }

    for (const row of layoutRows) {
      const { c, col, lanesIn, lanesOut, converging, parentEdges } = row;
      const isHead = c.refs.some((r) => r.kind === "head");
      const isSel = st.selectedCommitSha === c.hash;
      const nodeColor = laneColor(col, c.isOutgoing);

      let svg = `<svg width="${svgW}" height="24" viewBox="0 0 ${svgW} 24">`;
      // Top pass-through rails
      for (let i = 0; i < lanesIn.length; i++) {
        if (!lanesIn[i]) continue;
        if (converging.includes(i)) {
          const x1 = lx(i), x2 = lx(col);
          svg += `<path d="M ${x1} 0 C ${x1} 8, ${x2} 4, ${x2} 12" fill="none" stroke="${laneColor(i, false)}" stroke-width="1.8"/>`;
        } else if (i === col) {
          svg += `<line x1="${lx(i)}" y1="0" x2="${lx(i)}" y2="12" stroke="${nodeColor}" stroke-width="1.8"/>`;
        } else {
          svg += `<line x1="${lx(i)}" y1="0" x2="${lx(i)}" y2="24" stroke="${laneColor(i, false)}" stroke-width="1.8"/>`;
        }
      }
      // Bottom pass-through rails & merge/fork curves
      for (const pe of parentEdges) {
        if (pe.from === pe.to) {
          svg += `<line x1="${lx(pe.from)}" y1="12" x2="${lx(pe.to)}" y2="24" stroke="${pe.color}" stroke-width="1.8"/>`;
        } else {
          const x1 = lx(pe.from), x2 = lx(pe.to);
          svg += `<path d="M ${x1} 12 C ${x1} 20, ${x2} 16, ${x2} 24" fill="none" stroke="${pe.color}" stroke-width="1.8"/>`;
        }
      }
      // Commit dot (hollow ring for HEAD or Merge, crisp solid dot otherwise)
      const cx = lx(col);
      if (isHead) {
        svg += `<circle cx="${cx}" cy="12" r="4.3" fill="#1e1e1e" stroke="${nodeColor}" stroke-width="2.2"/>`;
      } else if (c.isMerge) {
        svg += `<circle cx="${cx}" cy="12" r="3.8" fill="#1e1e1e" stroke="${nodeColor}" stroke-width="2"/>`;
      } else {
        svg += `<circle cx="${cx}" cy="12" r="3.4" fill="${nodeColor}"/>`;
      }
      svg += "</svg>";

      const pills = c.refs.map((r) => {
        const prefix = r.kind === "head" ? "◎ " : r.kind === "remote" ? "☁ " : r.kind === "tag" ? "⚑ " : "⎇ ";
        return `<span class="gg-pill ${r.kind}">${prefix}${esc(r.label)}</span>`;
      }).join("");

      html += `<div class="gg-row${isHead ? " is-head" : ""}${isSel ? " selected" : ""}" data-gg-sha="${esc(c.hash)}" title="${esc(c.shortHash + " · " + c.author + " · " + c.relDate + "\n" + c.subject)}">` +
        `<div class="gg-svg-col">${svg}</div>` +
        `<div class="gg-main">` +
          `<span class="gg-msg">${esc(c.subject)}</span>` +
          `<span class="gg-author">${esc(c.author)}</span>` +
          (pills ? `<span class="gg-refs">${pills}</span>` : "") +
        `</div></div>`;

      // Inline expanded commit file-diff drawer when selected
      if (isSel && st.commitDetail && st.commitDetail.ok && st.commitDetail.hash === c.hash) {
        const d = st.commitDetail;
        html += `<div class="gg-detail">` +
          `<div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:6px">` +
            `<span><code>${esc(c.shortHash)}</code> · <strong>${esc(d.author)}</strong> · ${esc(d.date)} · ${d.files.length} file(s) changed</span>` +
            `<button class="tb-btn primary" id="btn-ask-commit">Ask Chat about Commit</button>` +
          `</div>` +
          d.files.slice(0, 14).map((f) => {
            const cls = f.status === "A" ? "badge-ok" : f.status === "D" ? "badge-fail" : "badge-blue";
            return `<div style="display:flex;gap:6px;align-items:center;margin-bottom:2px"><span class="badge ${cls}" style="width:20px;text-align:center">${esc(f.status)}</span><code>${esc(f.path)}</code></div>`;
          }).join("") +
          (d.files.length > 14 ? `<div style="color:#8b8b8b;margin-top:4px">+ ${d.files.length - 14} more file(s)</div>` : "") +
        `</div>`;
      }
    }
    if (graph.hasMore) {
      html += `<button class="gg-load-more" id="btn-gg-more">Load 35 more commits… (${graph.commits.length} loaded)</button>`;
    }
    html += "</div>";
    return html;
  }

  function renderCockpitTab(ctx) {
    const { editorEl, api, setStatus, askChat } = ctx;
    const rerender = () => {
      if (ctx.data?.state?.tab === "cockpit") renderCockpitTab(ctx);
    };
    const doc = st.doctor;
    const gg = st.gitGraph;
    const gh = st.github;

    let doctorHtml = '<div class="doc-hero" style="color:#8b8b8b">Running Morning Doctor preflight…</div>';
    if (doc) {
      const statusText = doc.overall === "pass" ? "All Systems Ready for Development" : doc.overall === "warn" ? "Ready with Minor Warnings" : "Environment Needs Attention";
      const recActions = gh?.recommendedActions || [];
      doctorHtml =
        '<div class="doc-hero">' +
          '<div class="doc-hero-top">' +
            renderReadinessGauge(doc) +
            '<div class="doc-hero-status">' +
              '<div class="doc-hero-title-row">' +
                '<span class="doc-hero-title">' + esc(statusText) + '</span>' +
                '<span class="badge ' + (doc.overall === "pass" ? "badge-ok" : doc.overall === "warn" ? "badge-warn" : "badge-fail") + '">' + doc.overall.toUpperCase() + '</span>' +
              '</div>' +
              '<div class="doc-hero-meta">' +
                '<span class="doc-hero-pill">Branch: <code>' + esc(doc.branch) + '</code></span>' +
                (doc.refVersion ? '<span class="doc-hero-pill">F&amp;O Metadata: <code>' + esc(doc.refVersion) + '</code></span>' : "") +
                (gg && gg.ahead > 0 ? '<span class="doc-hero-pill doc-hero-outgoing">↑ ' + gg.ahead + ' outgoing</span>' : "") +
              '</div>' +
              (st.doctorFixMsg ? '<div class="doc-hero-toast" title="' + esc(st.doctorFixMsg) + '">✓ ' + esc(st.doctorFixMsg) + '</div>' : "") +
            '</div>' +
          '</div>' +
          (recActions.length
            ? '<div class="doc-hero-actions">' +
                recActions.map((a, idx) => '<button class="tb-btn' + (a.primary ? " primary" : "") + '" data-cp-act="' + idx + '">' + esc(a.label) + "</button>").join("") +
              '</div>'
            : "") +
        '</div>' +
        '<div class="doc-grid">' +
          doc.checks.map((c, idx) => {
            const dotColor = c.status === "pass" ? "#73c991" : c.status === "warn" ? "#cca700" : "#f14c4c";
            const badgeCls = c.status === "pass" ? "badge-ok" : c.status === "warn" ? "badge-warn" : "badge-fail";
            return '<div class="doc-card ' + esc(c.status) + '">' +
              '<div class="doc-card-top">' +
                '<div class="doc-card-title" title="' + esc(c.name) + '">' + (DOC_ICONS[c.id] || "") + '<span>' + esc(c.name) + '</span></div>' +
                '<span class="badge ' + badgeCls + '" style="display:inline-flex;align-items:center;gap:4px;flex-shrink:0"><span class="doc-dot" style="background:' + dotColor + '"></span>' + c.status.toUpperCase() + '</span>' +
              '</div>' +
              '<div class="doc-card-detail" title="' + esc(c.detail) + '">' + esc(c.detail) + '</div>' +
              '<div class="doc-card-foot">' +
                (c.fixHint
                  ? '<span style="font-size:10.5px;color:#8b8b8b;overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="' + esc(c.fixHint) + '">' + esc(c.fixHint) + '</span>'
                  : '<span style="font-size:11px;color:#73c991">✓ Ready</span>') +
                '<span style="display:flex;gap:4px;flex-shrink:0">' +
                  (c.quickFixId ? '<button class="tb-btn primary" data-doc-qfix="' + esc(c.quickFixId) + '">' + esc(c.quickFixLabel) + '</button>' : "") +
                  (c.fixHint ? '<button class="tb-btn" data-doc-fix="' + idx + '">Ask Chat</button>' : "") +
                '</span>' +
              '</div></div>';
          }).join("") +
        '</div>';
    }

    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab"><span>Workflow Cockpit · Morning Doctor &amp; Git Graph</span></div></div>' +
      '<div class="editor-toolbar"><button class="tb-btn primary" id="btn-refresh-cockpit">↻ Refresh</button></div></div>' +
      '<div class="cockpit-shell">' +
        doctorHtml +
        '<div class="cockpit-lower">' +
          '<div class="pp-card cockpit-pane">' +
            '<div class="pp-card-head"><span>Git Source Control Graph</span><span style="display:flex;gap:5px;align-items:center">' +
              '<button class="tb-btn' + (st.gitScope === "active" ? " active" : "") + '" data-gg-scope="active" title="Local &amp; origin branches (fast)">Active</button>' +
              '<button class="tb-btn' + (st.gitScope === "all" ? " active" : "") + '" data-gg-scope="all" title="All refs &amp; tags">All Refs</button>' +
              (gg ? '<span class="badge badge-blue">' + esc(gg.branch) + ' · ' + gg.commits.length + '</span>' : "") +
            '</span></div>' +
            '<div class="cockpit-pane-scroll">' + (gg ? renderVsCodeGitGraph(gg) : '<div style="padding:12px;color:#8b8b8b">Loading Git Graph…</div>') + '</div>' +
          '</div>' +
          '<div class="pp-card cockpit-pane">' +
            '<div class="pp-card-head"><span>Open Pull Requests &amp; Issues</span>' +
              (gh ? '<span class="badge badge-teal">' + gh.openPrs.length + ' PRs · ' + gh.openIssues.length + ' Issues</span>' : "") +
            '</div>' +
            '<div class="cockpit-pane-scroll" style="padding:8px 10px">' +
            (!gh
              ? '<div style="color:#8b8b8b">Loading GitHub PRs &amp; Issues…</div>'
              : (gh.openPrs.length === 0 && gh.openIssues.length === 0
                  ? '<div style="color:#8b8b8b">No open PRs or issues.</div>'
                  : gh.openPrs.map((p) =>
                      '<div style="padding:7px 8px;border:1px solid #333;border-left:3px solid #4ec9b0;border-radius:4px;margin-bottom:6px;background:#1e1e1e">' +
                        '<div style="display:flex;justify-content:space-between;gap:6px;align-items:center"><span class="badge badge-teal">PR #' + p.number + '</span><button class="tb-btn" data-pr-rev="' + p.number + '">Review</button></div>' +
                        '<div style="color:#fff;font-size:12px;font-weight:600;margin-top:4px">' + esc(p.title) + '</div>' +
                        '<div style="margin-top:2px"><code>' + esc(p.branch) + '</code></div>' +
                      '</div>'
                    ).join("") +
                    gh.openIssues.map((i) =>
                      '<div style="padding:7px 8px;border:1px solid #333;border-left:3px solid #3794ff;border-radius:4px;margin-bottom:6px;background:#1e1e1e">' +
                        '<div style="display:flex;justify-content:space-between;gap:6px;align-items:center"><span class="badge badge-blue">#' + i.number + '</span><span>' + i.labels.map((l) => '<span class="badge">' + esc(l) + '</span>').join(" ") + '</span></div>' +
                        '<div style="color:#e2e2e2;font-size:12px;margin-top:4px">' + esc(i.title) + '</div>' +
                      '</div>'
                    ).join(""))) +
            '</div></div>' +
        '</div>' +
      "</div>";

    // Progressive independent fetches: Git Graph renders in ~20ms without waiting on az/pac/gh!
    const loadProgressive = (force = false) => {
      st.cockpitLoading = true;
      const fq = force ? "?force=1" : "";
      api(`/api/dx/git-graph?limit=35&skip=0&scope=${st.gitScope}`).then((g) => {
        st.gitGraph = g;
        rerender();
      }).catch(() => {});
      api(`/api/dx/doctor${fq}`).then((d) => {
        st.doctor = d;
        applyDoctorBadge(d);
        rerender();
      }).catch(() => {});
      api(`/api/dx/github${fq}`).then((g) => {
        st.github = g;
        st.cockpitLoading = false;
        rerender();
        setStatus("Cockpit, Morning Doctor & Git Graph ready.");
      }).catch(() => { st.cockpitLoading = false; });
    };

    document.getElementById("btn-refresh-cockpit")?.addEventListener("click", () => {
      setStatus("Refreshing Morning Doctor, Git Graph & GitHub…");
      loadProgressive(true);
    });
    editorEl.querySelectorAll("[data-gg-scope]").forEach((b) => b.addEventListener("click", async () => {
      st.gitScope = b.dataset.ggScope;
      st.gitGraph = await api(`/api/dx/git-graph?limit=35&skip=0&scope=${st.gitScope}`);
      rerender();
    }));
    document.getElementById("btn-gg-more")?.addEventListener("click", async () => {
      if (!st.gitGraph) return;
      const next = await api(`/api/dx/git-graph?limit=35&skip=${st.gitGraph.commits.length}&scope=${st.gitScope}`);
      if (next.ok && next.commits?.length) {
        const seen = new Set(st.gitGraph.commits.map((c) => c.hash));
        for (const c of next.commits) { if (!seen.has(c.hash)) st.gitGraph.commits.push(c); }
        st.gitGraph.hasMore = next.hasMore;
        rerender();
      }
    });
    editorEl.querySelectorAll("[data-cp-act]").forEach((b) => b.addEventListener("click", () => {
      const a = st.github?.recommendedActions?.[Number(b.dataset.cpAct)];
      if (a) askChat(a.prompt);
    }));
    editorEl.querySelectorAll("[data-pr-rev]").forEach((b) => b.addEventListener("click", () => {
      askChat(`/start-review #${b.dataset.prRev}`);
    }));
    editorEl.querySelectorAll("[data-doc-qfix]").forEach((b) => b.addEventListener("click", async () => {
      const fixId = b.dataset.docQfix;
      if (!window.confirm(`Run local quick-fix "${fixId}" now?`)) return;
      setStatus(`Running ${fixId}…`);
      const res = await api("/api/dx/doctor-fix", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ fixId, confirm: true }) });
      st.doctorFixMsg = res.message || res.error || "Done";
      loadProgressive(true);
    }));
    editorEl.querySelectorAll("[data-doc-fix]").forEach((b) => b.addEventListener("click", () => {
      const c = st.doctor?.checks?.[Number(b.dataset.docFix)];
      if (c) askChat(`Morning Doctor flagged '${c.name}' (${c.detail}). Suggested fix: ${c.fixHint}. Please help me resolve this.`);
    }));
    editorEl.querySelectorAll("[data-gg-sha]").forEach((rowEl) => rowEl.addEventListener("click", async () => {
      const sha = rowEl.dataset.ggSha;
      if (st.selectedCommitSha === sha) {
        st.selectedCommitSha = "";
        st.commitDetail = null;
        rerender();
        return;
      }
      st.selectedCommitSha = sha;
      st.commitDetail = await api("/api/dx/commit?sha=" + encodeURIComponent(sha));
      rerender();
    }));
    document.getElementById("btn-ask-commit")?.addEventListener("click", () => {
      const d = st.commitDetail;
      if (d) askChat(`Explain commit ${d.hash.slice(0, 7)} ("${d.subject}") and its ${d.files.length} changed file(s): ${d.files.slice(0, 10).map((f) => f.path).join(", ")}`);
    });

    if ((!gg || !doc || !gh) && !st.cockpitLoading) loadProgressive(false);
  }

  // =========================================================================
  // F&O BUSINESS SKILLS (AxSkills) & AI DESCRIPTIONS STUDIO VIEW
  // =========================================================================
  function renderSimpleMd(md) {
    return esc(md || "")
      .replace(/^### (.+)$/gm, '<h4 style="margin:8px 0 4px;color:#9cdcfe">$1</h4>')
      .replace(/^## (.+)$/gm, '<h3 style="margin:10px 0 5px;color:#4ec9b0;border-bottom:1px solid #333;padding-bottom:3px">$1</h3>')
      .replace(/^# (.+)$/gm, '<h2 style="margin:8px 0 6px;color:#fff">$1</h2>')
      .replace(/\*\*([^*]+)\*\*/g, '<strong style="color:#fff">$1</strong>')
      .replace(/`([^`]+)`/g, '<code>$1</code>')
      .replace(/^- (.+)$/gm, '<div style="padding-left:12px">• $1</div>')
      .replace(/^(\d+)\. (.+)$/gm, '<div style="padding-left:12px">$1. $2</div>')
      .replace(/\n/g, "<br>");
  }

  function renderSkillElementDesigner(ctx, el) {
    const { editorEl, api, setStatus, askChat, reloadAll } = ctx;
    const p = el.parsed || {};
    const lint = p.lint || { overall: "warn", checks: [] };
    const badgeCls = lint.overall === "pass" ? "badge-ok" : lint.overall === "warn" ? "badge-warn" : "badge-fail";

    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab pp-ed-tab">' + PP_ICONS.agents +
      '<span>' + esc(el.name) + ' [Business Skill · AxSkill]</span></div></div>' +
      '<div class="editor-toolbar">' +
        '<span class="badge ' + badgeCls + '">Lint: ' + lint.overall.toUpperCase() + '</span>' +
        '<button class="tb-btn primary" id="btn-save-axskill">Save SKILL.md</button>' +
        '<button class="tb-btn" id="btn-ask-axskill" style="border-color:#4ec9b0;color:#4ec9b0">Ask Chat to Refine</button>' +
      '</div></div>' +
      '<div class="panel-scroll">' +
        '<div class="pp-card"><div class="pp-card-head"><span>AxSkill Properties &amp; Agent Skills Linter (<code>' + esc(el.relativePath) + '</code>)</span><span class="badge badge-teal">' + esc(el.modelName) + '</span></div>' +
        '<div class="pp-card-body">' +
          '<div class="grid-master" style="margin-bottom:10px">' +
            '<div><label style="font-size:11px;color:#9e9e9e">Runtime Name (kebab-case)</label><input class="vsc-input" id="sk-name" value="' + esc(p.skillName || "") + '" /></div>' +
            '<div><label style="font-size:11px;color:#9e9e9e">Trigger &amp; Negative-Trigger Description</label><input class="vsc-input" id="sk-desc" value="' + esc(p.description || "") + '" /></div>' +
          '</div>' +
          '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px">' +
            lint.checks.map((c) => '<span class="badge ' + (c.status === "pass" ? "badge-ok" : c.status === "warn" ? "badge-warn" : "badge-fail") + '" title="' + esc(c.message) + '">' + (c.status === "pass" ? "✓ " : "! ") + esc(c.id) + "</span>").join("") +
            (p.resources?.length ? '<span class="badge badge-blue">Resources: ' + esc(p.resources.join(", ")) + '</span>' : "") +
          '</div>' +
          '<div class="grid-2">' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:4px">SKILL.md (Markdown — start at ##)</div><textarea class="xpp-textarea skill-split-pane" id="sk-md" style="border:1px solid #3c3c3c" spellcheck="false">' + esc(p.markdown || "") + '</textarea></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:4px">Live Rendered Preview</div><div id="sk-prev" class="skill-split-pane" style="overflow:auto;border:1px solid #3c3c3c;padding:10px 12px;background:#1e1e1e;font-size:12px;line-height:1.5">' + renderSimpleMd(p.markdown || "") + '</div></div>' +
          '</div>' +
        '</div></div>' +
      '</div>';

    document.getElementById("sk-md")?.addEventListener("input", (e) => {
      const prev = document.getElementById("sk-prev");
      if (prev) prev.innerHTML = renderSimpleMd(e.target.value);
    });
    document.getElementById("btn-save-axskill")?.addEventListener("click", async () => {
      const skillName = document.getElementById("sk-name").value.trim();
      const description = document.getElementById("sk-desc").value.trim();
      const markdown = document.getElementById("sk-md").value;
      if (!window.confirm(`Save built-in Business Skill "${el.name}" (${skillName}) to disk?`)) return;
      const res = await api("/api/fno/business-skills/save", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ elementName: el.name, skillName, description, markdown, confirm: true }),
      });
      setStatus(res.ok ? `Saved ${res.relativePath}` : "Save failed: " + res.error);
      if (res.ok) await reloadAll();
    });
    document.getElementById("btn-ask-axskill")?.addEventListener("click", () => {
      askChat(`Review and refine the F&O built-in Business Skill '${el.name}' (${el.relativePath}) following skill \`xpp-business-skills\` (check kebab-case name, negative triggers, ERP object references, no MCP tool names, zero sensitive data).`);
    });
  }

  function renderErpSkillsTab(ctx) {
    const { editorEl, api, setStatus, askChat, reloadAll } = ctx;
    const rerender = () => renderErpSkillsTab(ctx);
    const d = st.erpSkillsData;

    const load = async () => {
      setStatus("Loading F&O Business Skills (AxSkills), AI Descriptions & live McpBusinessSkills OData…");
      st.erpSkillsData = await api("/api/fno/business-skills");
      rerender();
      setStatus("F&O Business Skills & AI Descriptions loaded.");
    };

    const covDone = (d?.coverage || []).filter((c) => c.hasAiDescription).length;
    const covTotal = (d?.coverage || []).length;

    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab pp-ed-tab">' + PP_ICONS.agents +
      '<span>Dynamics 365 ERP · Business Skills &amp; AI Descriptions (MCP)</span></div></div>' +
      '<div class="editor-toolbar"><button class="tb-btn primary" id="btn-reload-erpsk">↻ Refresh Catalog</button></div></div>' +
      '<div class="panel-scroll">' +
        (st.erpSkillMsg ? '<div class="badge badge-ok" style="margin-bottom:8px">' + esc(st.erpSkillMsg) + '</div>' : "") +
        (!d
          ? '<div class="pp-card"><div class="pp-card-body" style="color:#8b8b8b">Loading local <code>AxSkills</code>, <code>[McpAiDescriptionProviderAttribute]</code> coverage, and live UDE <code>/data/McpBusinessSkills</code>…</div></div>'
          : '<div class="pp-kpi-grid">' +
              '<div class="pp-kpi"><div class="k-val">' + d.localSkills.length + '</div><div class="k-lbl">Built-in AxSkills</div></div>' +
              '<div class="pp-kpi purple"><div class="k-val">' + d.aiProviders.length + '</div><div class="k-lbl">AI Desc Providers</div></div>' +
              '<div class="pp-kpi blue"><div class="k-val">' + covDone + ' / ' + covTotal + '</div><div class="k-lbl">Entity/Form Coverage</div></div>' +
              '<div class="pp-kpi"><div class="k-val">' + d.liveSkills.length + '</div><div class="k-lbl">Live UDE Skills</div></div>' +
              '<div class="pp-kpi gold"><div class="k-val">' + d.driftCount + '</div><div class="k-lbl">Modified Drift</div></div>' +
            '</div>' +
            '<div class="pp-card"><div class="pp-card-head"><span>Entity &amp; Form AI Description Coverage (<code>[McpAiDescriptionProviderAttribute]</code> · Limits: 1,500 / 500 chars)</span></div><div class="pp-card-body">' +
              (d.coverage.length
                ? '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Custom Element</th><th>Base Entity / Form</th><th>Status</th><th>Chars</th><th></th></tr></thead><tbody>' +
                  d.coverage.map((c) => {
                    const kind = c.axType.includes("Form") ? "Form" : "DataEntity";
                    return "<tr><td><code>" + esc(c.name) + "</code></td><td><code>" + esc(c.baseName) + '</code></td><td><span class="badge ' + (c.hasAiDescription ? "badge-ok" : "badge-warn") + '">' + (c.hasAiDescription ? "AI Ready (" + c.fieldCount + " fields)" : "Missing AI Desc") + "</span></td><td>" + c.topChars + " / 1500</td><td>" +
                      (!c.hasAiDescription ? '<button class="tb-btn primary" data-scaf-aid="' + esc(c.baseName) + '" data-scaf-kind="' + kind + '">+ Scaffold AI Desc</button>' : '<span style="color:#73c991">✓</span>') +
                      "</td></tr>";
                  }).join("") + "</tbody></table></div>"
                : '<div style="color:#8b8b8b">No custom Data Entities or Forms found in <code>src/xpp/Metadata</code> yet.</div>') +
            '</div></div>' +
            '<div class="pp-card"><div class="pp-card-head"><span>Create New Built-in F&amp;O Business Skill (<code>AxSkills\\&lt;Name&gt;\\SKILL.md</code>)</span><span class="badge badge-teal">Ships in X++ Package</span></div><div class="pp-card-body">' +
              '<form id="fno-new-skill" style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">' +
                '<input class="vsc-input" id="nsk-el" style="max-width:210px" placeholder="AOT Name (e.g. CustHoldReviewSkill)" required />' +
                '<input class="vsc-input" id="nsk-name" style="max-width:190px" placeholder="Runtime name (e.g. cust-hold-review)" required />' +
                '<input class="vsc-input" id="nsk-desc" style="flex:1;min-width:200px" placeholder="Description with triggers + Do NOT use for..." required />' +
                '<button class="tb-btn primary" type="submit">+ Create AxSkill</button>' +
              '</form>' +
            '</div></div>' +
            '<div class="pp-card"><div class="pp-card-head"><span>Live UDE Business Skills Catalog (<code>/data/McpBusinessSkills</code> OData)</span><span class="badge ' + (d.liveOk ? "badge-ok" : "badge-warn") + '">' + (d.liveOk ? d.liveSkills.length + " live" : "Feature / Auth Note") + '</span></div><div class="pp-card-body">' +
              (d.liveOk
                ? (d.liveSkills.length
                    ? '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Skill Name</th><th>Source</th><th>Description</th><th></th></tr></thead><tbody>' +
                      d.liveSkills.map((s, idx) =>
                        "<tr><td><code>" + esc(s.name) + '</code></td><td><span class="badge ' + (s.modifiedDrift ? "badge-fail" : "badge-teal") + '">' + esc(s.source) + "</span></td><td>" + esc(s.description.slice(0, 140)) + '</td><td><button class="tb-btn" data-test-sk="' + idx + '">Test in Chat</button></td></tr>'
                      ).join("") + "</tbody></table></div>"
                    : '<div style="color:#8b8b8b">0 skills currently synced in <code>McpBusinessSkills</code> on this UDE.</div>')
                : '<div style="color:#dcdcaa;font-size:12px">' + esc(d.liveError) + "</div>") +
            '</div></div>') +
      '</div>';

    document.getElementById("btn-reload-erpsk")?.addEventListener("click", load);
    editorEl.querySelectorAll("[data-scaf-aid]").forEach((b) => b.addEventListener("click", async () => {
      const target = b.dataset.scafAid;
      const kind = b.dataset.scafKind;
      if (!window.confirm(`Scaffold [McpAiDescriptionProviderAttribute] extension class for ${kind} "${target}" in D365_CUSTOM_METADATA?`)) return;
      const res = await api("/api/fno/ai-description/scaffold", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ targetElement: target, targetKind: kind, confirm: true }),
      });
      st.erpSkillMsg = res.ok ? res.message : res.error;
      if (res.ok) await reloadAll();
      await load();
    }));
    document.getElementById("fno-new-skill")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      const elementName = document.getElementById("nsk-el").value.trim();
      const skillName = document.getElementById("nsk-name").value.trim();
      const description = document.getElementById("nsk-desc").value.trim();
      if (!window.confirm(`Create built-in Business Skill "${elementName}" (${skillName}) under AxSkills/?`)) return;
      const res = await api("/api/fno/business-skills/save", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ elementName, skillName, description, confirm: true }),
      });
      st.erpSkillMsg = res.ok ? `Created ${res.relativePath}` : res.error;
      if (res.ok) await reloadAll();
      await load();
    });
    editorEl.querySelectorAll("[data-test-sk]").forEach((b) => b.addEventListener("click", () => {
      const s = st.erpSkillsData?.liveSkills?.[Number(b.dataset.testSk)];
      if (s) askChat(`Draft 2 positive and 2 negative evaluation prompts to verify that the Dynamics 365 ERP MCP server selects F&O business skill "${s.name}" ("${s.description}") accurately.`);
    }));

    if (!d) load();
  }

  function syncPpActivitySelection() {
    const activeGroup = getPpGroupForTab(st.ppSubTab);
    document.querySelectorAll('.act-btn[data-tab="power_platform"]').forEach((b) => {
      b.setAttribute("aria-selected", b.dataset.ppGroup === activeGroup ? "true" : "false");
    });
  }

  function setPpSubTab(subId) {
    if (subId) st.ppSubTab = subId;
    syncPpActivitySelection();
  }

  window.UdeStudioPP = {
    renderPowerPlatformStudio,
    renderCockpitTab,
    renderErpSkillsTab,
    renderSkillElementDesigner,
    refreshDoctorBadge,
    resetLiveCaches,
    setPpSubTab,
    syncPpActivitySelection,
  };
})();
