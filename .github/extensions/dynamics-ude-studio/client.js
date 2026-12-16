(() => {
  const esc = (s) =>
    String(s ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");

  const ICONS = {
    // Distinct VS Code Codicon-inspired icons for every AOT element family
    table: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M1.5 2.5A1 1 0 0 1 2.5 1.5h11a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1h-11a1 1 0 0 1-1-1v-11zm1.5 3v2h4v-2H3zm5 0v2h5v-2H8zm-5 3v2h4v-2H3zm5 0v2h5v-2H8zm-5 3v1.5h4V11.5H3zm5 0v1.5h5V11.5H8z"/></svg>',
    view: '<svg viewBox="0 0 16 16" fill="#38bdf8"><path d="M8 3C4.4 3 1.7 5.4.8 8c.9 2.6 3.6 5 7.2 5s6.3-2.4 7.2-5C14.3 5.4 11.6 3 8 3zm0 8.2A3.2 3.2 0 1 1 8 4.8a3.2 3.2 0 0 1 0 6.4zm0-5a1.8 1.8 0 1 0 0 3.6 1.8 1.8 0 0 0 0-3.6z"/></svg>',
    form: '<svg viewBox="0 0 16 16" fill="#3794ff"><path d="M2 2.5A1 1 0 0 1 3 1.5h10a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1v-11zm1.5 2.5v8h9V5h-9zm1 1.2h7v1.8h-7V6.2zm0 2.8h3v3h-3V9zm4 0h3v3h-3V9z"/></svg>',
    class: '<svg viewBox="0 0 16 16" fill="#ee9d28"><path d="M11.34 9.71h.71l2.67-2.67v-.71L13.38 5h-.7l-1.82 1.81V5H9.86v2.04l-1.86 1.85V4.5l-.29-.35L5.3 1.74h-.7L2.15 4.2v.7l2.4 2.4h.71L7 5.56v4.84l.29.35 2.4 2.4h.71l2.45-2.45v-.71l-1.51-1.51v1.23zM4.94 6.08L3.21 4.35l1.73-1.73 1.73 1.73-1.73 1.73zm5.11 5.79L8.32 10.14l1.73-1.73 1.73 1.73-1.73 1.73z"/></svg>',
    enum: '<svg viewBox="0 0 16 16" fill="#c586c0"><path d="M2 3h2v2H2V3zm3.5.5h8.5v1H5.5v-1zM2 7h2v2H2V7zm3.5.5h8.5v1H5.5v-1zM2 11h2v2H2v-2zm3.5.5h8.5v1H5.5v-1z"/></svg>',
    edt: '<svg viewBox="0 0 16 16" fill="#89d185"><path d="M2 2.5h12v2h-1.4v-1H8.8v9h1.7v1H5.5v-1h1.7v-9H3.4v1H2v-2z"/></svg>',
    edtString: '<svg viewBox="0 0 16 16" fill="#89d185"><path d="M2 3.2h12v2h-1.3v-.9H8.8v8h1.5v1.1H5.7v-1.1h1.5v-8H3.3v.9H2v-2z"/></svg>',
    edtEnum: '<svg viewBox="0 0 16 16" fill="#c586c0"><rect x="1.5" y="4.2" width="13" height="7.6" rx="3.8" fill="none" stroke="#c586c0" stroke-width="1.4"/><circle cx="10.7" cy="8" r="2.2" fill="#c586c0"/></svg>',
    edtInt: '<svg viewBox="0 0 16 16" fill="#4fc1ff"><path d="M5.6 2.5h1.3l-.6 3h3.2l.6-3h1.3l-.6 3H13v1.3h-2.5l-.6 3h2.6v1.3H9.6l-.6 2.9H7.7l.6-2.9H5.1l-.6 2.9H3.2l.6-2.9H2V9.8h2.1l.6-3H2.5V5.5h2.5l.6-3zm.4 4.3l-.6 3h3.2l.6-3H6z"/></svg>',
    edtInt64: '<svg viewBox="0 0 16 16" fill="#38bdf8"><rect x="1.3" y="2.5" width="13.4" height="11" rx="2" fill="none" stroke="#38bdf8" stroke-width="1.2"/><text x="8" y="10.8" text-anchor="middle" font-size="7.5" font-weight="700" font-family="Consolas,monospace" fill="#38bdf8">64</text></svg>',
    edtReal: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><circle cx="3.2" cy="11.5" r="1.4"/><path d="M6.8 3.2c2.1 0 3.6 1.8 3.6 4.8s-1.5 4.8-3.6 4.8-3.6-1.8-3.6-4.8 1.5-4.8 3.6-4.8zm0 1.4c-1.2 0-2 1.2-2 3.4s.8 3.4 2 3.4 2-1.2 2-3.4-.8-3.4-2-3.4z" transform="translate(3.2,0)"/></svg>',
    edtDate: '<svg viewBox="0 0 16 16" fill="#e5c07b"><path d="M4.5 1.5h1.4v1.5h4.2V1.5h1.4v1.5H13a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h1.5V1.5zM3.3 6.2v6.5h9.4V6.2H3.3zm1.5 1.5h2v2h-2v-2zm3.4 0h2v2h-2v-2z"/></svg>',
    edtTime: '<svg viewBox="0 0 16 16" fill="#f0a25a"><path d="M8 1.8a6.2 6.2 0 1 0 0 12.4A6.2 6.2 0 0 0 8 1.8zm0 1.3a4.9 4.9 0 1 1 0 9.8 4.9 4.9 0 0 1 0-9.8zM7.4 4.5h1.3v3.2l2.3 1.4-.7 1.1-2.9-1.8V4.5z"/></svg>',
    edtUtcDateTime: '<svg viewBox="0 0 16 16" fill="#dcdcaa"><path d="M2.5 3h9a1 1 0 0 1 1 1v2.2a4.3 4.3 0 0 0-1.3-.2V5.3H3.8v6.2h2.7c.1.5.3.9.5 1.3H2.5a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zm8.5 4.2a3.8 3.8 0 1 1 0 7.6 3.8 3.8 0 0 1 0-7.6zm-.6 1.5v2.4l1.8 1 .5-.9-1.3-.7V8.7h-1z"/></svg>',
    edtContainer: '<svg viewBox="0 0 16 16" fill="#f48771"><path d="M8 1.6L14 4.8v6.4L8 14.4 2 11.2V4.8L8 1.6zm0 1.5L3.6 5.4 8 7.7l4.4-2.3L8 3.1zM3.3 6.7v3.7L7.3 12.6V8.9L3.3 6.7zm9.4 0L8.7 8.9v3.7l4-2.2V6.7z"/></svg>',
    edtGuid: '<svg viewBox="0 0 16 16" fill="#75beff"><path d="M5.6 2.5C4.4 2.5 3.8 3.2 3.8 4.4v1.9c0 .7-.4 1.1-1.3 1.1v1.2c.9 0 1.3.4 1.3 1.1v1.9c0 1.2.6 1.9 1.8 1.9h.8v-1.2h-.6c-.5 0-.7-.3-.7-.9V9.6c0-.9-.4-1.4-1.1-1.6.7-.2 1.1-.7 1.1-1.6V4.6c0-.6.2-.9.7-.9h.6V2.5h-.8zm4.8 0h-.8v1.2h.6c.5 0 .7.3.7.9v1.8c0 .9.4 1.4 1.1 1.6-.7.2-1.1.7-1.1 1.6v1.8c0 .6-.2.9-.7.9h-.6v1.2h.8c1.2 0 1.8-.7 1.8-1.9V9.7c0-.7.4-1.1 1.3-1.1V7.4c-.9 0-1.3-.4-1.3-1.1V4.4c0-1.2-.6-1.9-1.8-1.9z"/></svg>',
    entity: '<svg viewBox="0 0 16 16" fill="#4fc1ff"><path d="M8 1.8c-3.4 0-6 1.1-6 2.5v7.4c0 1.4 2.6 2.5 6 2.5s6-1.1 6-2.5V4.3c0-1.4-2.6-2.5-6-2.5zm0 1.2c2.7 0 4.7.8 4.7 1.3S10.7 5.6 8 5.6 3.3 4.8 3.3 4.3 5.3 3 8 3zm0 9.9c-2.7 0-4.7-.8-4.7-1.3V9.3c1.1.7 2.8 1.1 4.7 1.1s3.6-.4 4.7-1.1v2.3c0 .5-2 1.3-4.7 1.3zm0-3.7c-2.7 0-4.7-.8-4.7-1.3V5.8c1.1.7 2.8 1.1 4.7 1.1s3.6-.4 4.7-1.1v2.1c0 .5-2 1.3-4.7 1.3z"/></svg>',
    query: '<svg viewBox="0 0 16 16" fill="#f0a25a"><path d="M1.8 2.5h12.4l-4.7 5.6v4.6l-3 1.5V8.1L1.8 2.5z"/></svg>',
    menu: '<svg viewBox="0 0 16 16" fill="#75beff"><path d="M2 3h12v1.6H2V3zm0 4.2h9v1.6H2V7.2zm0 4.2h7V13H2v-1.6zm9.5-1.2l3 2.3-3 2.3v-4.6z"/></svg>',
    security: '<svg viewBox="0 0 16 16" fill="#e5c07b"><path d="M8 1.5l5.5 2.1v4.1c0 3.3-2.3 5.8-5.5 6.8-3.2-1-5.5-3.5-5.5-6.8V3.6L8 1.5zm0 1.4L3.8 4.5v3.2c0 2.5 1.7 4.5 4.2 5.4 2.5-.9 4.2-2.9 4.2-5.4V4.5L8 2.9z"/></svg>',
    ruleset: '<svg viewBox="0 0 16 16" fill="#d7ba7d"><path d="M3 2h10a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1zm1.5 3.6l1.7 1.7 3.3-3.3.9.9-4.2 4.2-2.6-2.6.9-.9zM4.5 11h7v1.2h-7V11z"/></svg>',
    report: '<svg viewBox="0 0 16 16" fill="#f48771"><path d="M3 1.5h6.5L13 5v9.5H3v-13zm1.3 1.3v10.4h7.4V5.7H8.8V2.8H4.3zM5.6 9.5h1.3v2.4H5.6V9.5zm2-1.8h1.3v4.2H7.6V7.7zm2-1.2h1.3v5.4H9.6V6.5z"/></svg>',
    workflow: '<svg viewBox="0 0 16 16" fill="#b180d7"><path d="M2 2h4v3.5H2V2zm8 0h4v3.5h-4V2zM6 10.5h4V14H6v-3.5zM4 5.5v2h4v3M12 5.5v2H8" stroke="#b180d7" stroke-width="1.3" fill="none"/><rect x="2" y="2" width="4" height="3.5" rx="0.6" fill="#b180d7"/><rect x="10" y="2" width="4" height="3.5" rx="0.6" fill="#b180d7"/><rect x="6" y="10.5" width="4" height="3.5" rx="0.6" fill="#b180d7"/></svg>',
    map: '<svg viewBox="0 0 16 16" fill="#9cdcfe"><path d="M2 4.5h9l-2-2 .9-.9 3.6 3.6-3.6 3.6-.9-.9 2-2H2V4.5zm12 7H5l2 2-.9.9-3.6-3.6 3.6-3.6.9.9-2 2h9v1.4z"/></svg>',
    service: '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M9.7 2.2l1.1 1.1-1.6 1.6 1.9 1.9 1.6-1.6 1.1 1.1-1.6 1.6.6.6a3 3 0 0 1-4.2 4.2l-.7-.7-3.4 3.4-1.1-1.1 3.4-3.4-.7-.7a3 3 0 0 1 4.2-4.2l.6.6 1.6-1.6z"/></svg>',
    key: '<svg viewBox="0 0 16 16" fill="#cca700"><path d="M5.5 2a3.5 3.5 0 1 0 3.1 5.1L14 12.5V14h-2v-1.2h-1.2v-1.2H9.6L7.4 9.4A3.5 3.5 0 0 0 5.5 2zm0 2a1.5 1.5 0 1 1 0 3 1.5 1.5 0 0 1 0-3z"/></svg>',
    kpi: '<svg viewBox="0 0 16 16" fill="#38bdf8"><path d="M2 2h5.2v5.2H2V2zm6.8 0H14v5.2H8.8V2zM2 8.8h5.2V14H2V8.8zm6.8 0H14V14H8.8V8.8z"/></svg>',
    resource: '<svg viewBox="0 0 16 16" fill="#a0a0a0"><path d="M3 1.5h6.6L13 5v9.5H3v-13zm1.3 1.3v10.4h7.4V5.7H8.8V2.8H4.3z"/></svg>',
    folder: '<svg viewBox="0 0 16 16" fill="#dcb67a"><path d="M1.5 3h4.8l1.2 1.5h7v8.5h-13V3z"/></svg>',
    field: '<svg viewBox="0 0 16 16" fill="#9cdcfe"><path d="M3 4h10v2H3V4zm0 4h7v2H3V8zm0 4h5v2H3v-2z"/></svg>',
    method: '<svg viewBox="0 0 16 16" fill="#c586c0"><path d="M8 1.5L13.5 4.7v6.6L8 14.5 2.5 11.3V4.7L8 1.5zm0 1.4L4 5.2v5.6l4 2.3 4-2.3V5.2L8 2.9z"/></svg>',
    control: '<svg viewBox="0 0 16 16" fill="#75beff"><path d="M2 3h12v10H2V3zm1 1v8h10V4H3zm2 2h6v4H5V6z"/></svg>',
    label: '<svg viewBox="0 0 16 16" fill="#ce9178"><path d="M2 2h5.5L14 8.5 8.5 14 2 7.5V2zm3 2.5a1 1 0 1 0 0 2 1 1 0 0 0 0-2z"/></svg>',
    code: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M5.5 3L1.5 8l4 5 1-1-3.2-4L6.5 4l-1-1zm5 0l-1 1 3.2 4-3.2 4 1 1 4-5-4-5z"/></svg>',
    layout: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M2 2h12v12H2V2zm1 1v4h10V3H3zm0 5v5h4V8H3zm5 0v5h5V8H8z"/></svg>',
    external: '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M9 2h5v5h-1.5V4.6L7.3 9.8 6.2 8.7l5.2-5.2H9V2zM3 4h4v1.5H4.5v6h6V9H12v4H3V4z"/></svg>',
  };

  function iconForEdtType(edtType) {
    const k = String(edtType || "").toLowerCase();
    if (k === "string") return ICONS.edtString;
    if (k === "enum") return ICONS.edtEnum;
    if (k === "int64") return ICONS.edtInt64;
    if (k === "int") return ICONS.edtInt;
    if (k === "real") return ICONS.edtReal;
    if (k === "date") return ICONS.edtDate;
    if (k === "time") return ICONS.edtTime;
    if (k === "utcdatetime") return ICONS.edtUtcDateTime;
    if (k === "container") return ICONS.edtContainer;
    if (k === "guid") return ICONS.edtGuid;
    return ICONS.edt;
  }

  function iconForAxType(axType, edtType = "") {
    const t = String(axType || "").toLowerCase();
    if (t.includes("skill")) return '<svg viewBox="0 0 16 16" fill="#4ec9b0"><path d="M8 1l1.8 4.4L14.5 7l-4.7 1.6L8 13l-1.8-4.4L1.5 7l4.7-1.6L8 1z"/></svg>';
    if (t.includes("dataentity") || t.includes("aggregatedataentity")) return ICONS.entity;
    if (t.includes("table")) return ICONS.table;
    if (t.includes("view")) return ICONS.view;
    if (t.includes("form") || t.includes("part")) return ICONS.form;
    if (t.includes("enum")) return ICONS.enum;
    if (t.includes("edt")) return edtType ? iconForEdtType(edtType) : ICONS.edt;
    if (t.includes("query")) return ICONS.query;
    if (t.includes("menu")) return ICONS.menu;
    if (t.includes("security")) return ICONS.security;
    if (t.includes("rule")) return ICONS.ruleset;
    if (t.includes("report")) return ICONS.report;
    if (t.includes("workflow")) return ICONS.workflow;
    if (t.includes("map")) return ICONS.map;
    if (t.includes("service")) return ICONS.service;
    if (t.includes("configuration") || t.includes("license")) return ICONS.key;
    if (t.includes("tile") || t.includes("kpi") || t.includes("aggregate")) return ICONS.kpi;
    if (t.includes("label")) return ICONS.label;
    if (t.includes("class") || t.includes("macro")) return ICONS.class;
    return ICONS.resource;
  }

  function shortTypeBracket(axType) {
    const map = {
      AxTable: "Table",
      AxTableExtension: "Table Extension",
      AxForm: "Form",
      AxFormExtension: "Form Extension",
      AxDataEntityView: "Data Entity",
      AxDataEntityViewExtension: "Data Entity Extension",
      AxEnum: "Base Enum",
      AxEdt: "EDT",
      AxClass: "Class",
      AxLabelFile: "Label File",
    };
    return map[axType] || axType;
  }

  const XPP_TOKEN_RE = /(\/\/\/[^\n]*|\/\/[^\n]*)|(&quot;[^&\n]*?&quot;|&#39;[^&\n]*?&#39;)|(\[[A-Za-z0-9_(),\s"':.]+\])|\b(public|private|protected|final|static|void|boolean|int|str|real|container|class|extends|implements|return|if|else|for|while|select|firstonly|from|where|ttsbegin|ttscommit|next|new|true|false|const|this|super|throw|try|catch)\b|\b(CustTable|SalesTable|CustCustomerV3Entity|CustVendorBlocked|SysTestCase|NoYes|DirPartyType|CustAccount|CustGroupId|TaxGroup)\b/g;

  function highlightXpp(code) {
    return esc(code || "").replace(XPP_TOKEN_RE, (m, cmt, str, attr, kw, ty) => {
      if (cmt) return '<span class="cmt">' + cmt + "</span>";
      if (str) return '<span class="str">' + str + "</span>";
      if (attr) return '<span class="attr">' + attr + "</span>";
      if (kw) return '<span class="kw">' + kw + "</span>";
      if (ty) return '<span class="ty">' + ty + "</span>";
      return m;
    });
  }

  const CLASSIC_CATEGORY_ORDER = [
    "Code",
    "Data Model",
    "Data Types",
    "User Interface",
    "Security",
    "Reports",
    "Workflow",
    "Services",
    "Analytics",
    "Configuration",
    "Resources",
    "Labels",
    "Other",
  ];

  function categoryRank(cat) {
    const idx = CLASSIC_CATEGORY_ORDER.indexOf(cat);
    return idx === -1 ? CLASSIC_CATEGORY_ORDER.length : idx;
  }

  function buildRefClassicCategories(models) {
    const catMap = new Map();
    for (const rm of models) {
      for (const t of rm.types || []) {
        const catName = t.category || "Other";
        if (!catMap.has(catName)) catMap.set(catName, new Map());
        const typeMap = catMap.get(catName);
        if (!typeMap.has(t.axType)) {
          typeMap.set(t.axType, { axType: t.axType, label: t.label || t.axType, models: [] });
        }
        typeMap.get(t.axType).models.push({
          packageName: rm.packageName,
          modelName: rm.modelName,
        });
      }
    }
    const categories = [];
    for (const [name, typeMap] of catMap.entries()) {
      const types = Array.from(typeMap.values()).sort((a, b) => a.label.localeCompare(b.label));
      for (const t of types) {
        t.models.sort(
          (a, b) => a.modelName.localeCompare(b.modelName) || a.packageName.localeCompare(b.packageName)
        );
      }
      categories.push({ name, types });
    }
    categories.sort((a, b) => categoryRank(a.name) - categoryRank(b.name) || a.name.localeCompare(b.name));
    return categories;
  }

  let data = null;
  let refModels = [];
  let refClassicCategories = [];
  let refFolderCache = new Map(); // key "pkg/model/type" -> { elements, total, hasMore, loading }
  let refFilterHits = null;       // live debounced search hits for AOT filter
  let refFilterTimer = null;
  let activeRefElement = null;    // loaded standard element shown in 3-pane designer
  let selectedNodeKey = "root";
  let propFilter = "";
  let propSortAlpha = false;
  let showCodeMode = false;
  let showPreviewPane = true;
  let collapsedNodes = new Set(["aot:ref-root"]); // Standard Metadata root starts collapsed unless expanded or filtered
  let expandedRefModels = new Set();
  let expandedRefCategories = new Set();
  let expandedRefClassicTypes = new Set();
  let expandedRefFolders = new Set();
  let refResult = null;
  let refSearchResults = null;
  let findRefsResult = null;
  let editingMethodKey = null;
  let showErdPane = false;
  let dataQueryState = {
    source: "fno",
    entity: "CustomersV3",
    company: "usmf",
    select: "CustomerAccount,OrganizationName,CustomerGroupId,MYFCustomTier",
    filter: "",
    top: 25,
    result: null,
  };
  let lastUdeOp = null;
  let ppSubTab = "designer"; // designer | explorer | auth | fetchxml | alm
  let ppSelectedEntity = "";
  let ppLiveExplorer = null;
  let ppAuthEnvs = null;
  let ppFetchXmlState = {
    entitySet: "myf_samplevisits",
    fetchXml: "<fetch top='25'><entity name='myf_samplevisit'><attribute name='myf_name'/><attribute name='myf_customeraccount'/><attribute name='myf_observedtier'/><attribute name='myf_visitdate'/></entity></fetch>",
    result: null,
  };
  let ppLastAlmOp = null;
  let busy = false;

  const aotTreeEl = document.getElementById("aot-tree");
  const aotSidebarEl = document.getElementById("aot-sidebar");
  const ppSidebarEl = document.getElementById("pp-sidebar");
  let sidebarCollapsed = false;

  function syncContextualSidebar() {
    const tab = data?.state?.tab || "aot";
    // Shared UDE tabs (cockpit, data, build) use full-width layouts — never duplicate F&O AOT sidebar there!
    const fullWidthTabs = new Set(["cockpit", "data", "build"]);
    if (sidebarCollapsed || fullWidthTabs.has(tab)) {
      aotSidebarEl.classList.add("hidden");
      ppSidebarEl?.classList.add("hidden");
      return;
    }
    if (tab === "power_platform") {
      aotSidebarEl.classList.add("hidden");
      ppSidebarEl?.classList.remove("hidden");
    } else {
      ppSidebarEl?.classList.add("hidden");
      aotSidebarEl.classList.remove("hidden");
    }
  }
  const aotFilterEl = document.getElementById("aot-filter");
  const editorEl = document.getElementById("editor-area");
  const statusLeft = document.getElementById("status-left");
  const statusRight = document.getElementById("status-right");

  function setStatus(msg) {
    if (statusLeft) statusLeft.textContent = msg;
  }

  async function api(urlPath, opts) {
    const res = await fetch(urlPath, opts);
    if (!res.ok) throw new Error((await res.text()) || "HTTP " + res.status);
    return res.json();
  }

  let envCatalog = null;
  let envLoading = false;
  let envToastTimer = null;

  function showEnvToast(message, durationMs = 11000) {
    const toast = document.getElementById("env-toast");
    const msgEl = document.getElementById("env-toast-msg");
    if (!toast || !msgEl) return;
    msgEl.innerHTML = message;
    toast.classList.remove("hidden");
    clearTimeout(envToastTimer);
    if (durationMs > 0) {
      envToastTimer = setTimeout(() => toast.classList.add("hidden"), durationMs);
    }
  }

  function renderActiveEnvChrome() {
    const pill = document.getElementById("env-pill");
    const banner = document.getElementById("readonly-banner");
    const bannerText = document.getElementById("readonly-banner-text");
    const ae = data?.activeEnv || {};
    if (pill) {
      if (!ae.dataverseUrl) {
        pill.className = "tb-btn env-pill";
        pill.textContent = "🌐 No Env Configured ▾";
        pill.title = "Click to pick a Power Platform / UDE environment via pac env list";
      } else {
        const label = ae.envDisplayName || ae.dataverseHost || ae.dataverseUrl;
        const modeTag = ae.hasFno ? "F&O+PP" : "Dataverse";
        const typeTag = ae.badge || ae.envType || "Env";
        if (ae.isProtected) {
          pill.className = "tb-btn env-pill protected";
          pill.textContent = `🔒 ${label} [${typeTag} · Read-Only] ▾`;
        } else {
          pill.className = "tb-btn env-pill";
          pill.textContent = `🌐 ${label} [${typeTag} · ${modeTag}] ▾`;
        }
        pill.title =
          `Active Dataverse: ${ae.dataverseUrl}\n` +
          `F&O URL: ${ae.fnoBaseUrl || "(none — Dataverse only)"}\n` +
          (ae.isProtected ? `Read-Only Safety Lock: ${ae.protectionReason}\n` : "Writable environment\n") +
          "Click to switch active environment";
      }
    }
    if (banner && bannerText) {
      if (ae.isProtected) {
        const label = ae.envDisplayName || ae.dataverseHost || ae.dataverseUrl;
        bannerText.textContent = `${ae.protectionReason || "Protected environment"} (${label}). Live writes, ALM deployments, and UDE DB syncs are blocked.`;
        banner.classList.remove("hidden");
      } else {
        banner.classList.add("hidden");
      }
    }
  }

  function envBadgeClass(env) {
    if (env.type === "Production" || env.type === "Default") return "badge-fail";
    if (env.isProtected) return "badge-warn";
    if (env.type === "Sandbox") return "badge-teal";
    if (env.type === "Developer") return "badge-blue";
    if (env.type === "Trial") return "badge-purple";
    return "";
  }

  function renderEnvModal() {
    const subEl = document.getElementById("env-modal-sub");
    const listEl = document.getElementById("env-list");
    const searchEl = document.getElementById("env-search");
    if (!subEl || !listEl) return;

    const ae = envCatalog?.active || data?.activeEnv || {};
    subEl.innerHTML =
      `<span>Active: <strong>${esc(ae.envDisplayName || ae.dataverseHost || "(not configured)")}</strong></span>` +
      (ae.dataverseUrl ? `<span>Dataverse: <code>${esc(ae.dataverseUrl)}</code></span>` : "") +
      `<span>F&amp;O: ${ae.fnoBaseUrl ? `<code>${esc(ae.fnoHost || ae.fnoBaseUrl)}</code>` : '<span style="color:#8b8b8b">Dataverse-only</span>'}</span>` +
      (ae.isProtected ? `<span class="badge badge-fail">🔒 ${esc(ae.protectionReason || "Read-Only")}</span>` : `<span class="badge badge-ok">Writable</span>`);

    if (envLoading) {
      listEl.innerHTML = '<div style="padding:18px;color:#9cdcfe">Discovering environments via <code>pac env list</code>…</div>';
      return;
    }
    if (!envCatalog) {
      listEl.innerHTML = '<div style="padding:14px;color:#8b8b8b">Click <strong>↻ Refresh Environments</strong> to discover environments.</div>';
      return;
    }
    if (!envCatalog.ok && !envCatalog.environments?.length) {
      listEl.innerHTML = `<div style="padding:14px;color:#f14c4c">${esc(envCatalog.error || "Unable to list environments. Check `pac auth list`.")}</div>`;
      return;
    }

    const q = (searchEl?.value || "").trim().toLowerCase();
    const items = (envCatalog.environments || []).filter((e) =>
      !q ||
      (e.displayName || "").toLowerCase().includes(q) ||
      (e.url || "").toLowerCase().includes(q) ||
      (e.type || "").toLowerCase().includes(q) ||
      (e.badge || "").toLowerCase().includes(q) ||
      (e.region || "").toLowerCase().includes(q)
    );

    if (!items.length) {
      listEl.innerHTML = '<div style="padding:14px;color:#8b8b8b">No matching environments found.</div>';
      return;
    }

    listEl.innerHTML = items.map((e, idx) => {
      const cls = "env-row" + (e.isActive ? " active" : "") + (e.isProtected ? " protected" + (e.badge === "Protected Base" ? " base-lock" : "") : "");
      return (
        `<div class="${cls}">` +
          `<div class="env-row-main">` +
            `<div class="env-row-top">` +
              `<span class="env-row-name">${esc(e.displayName)}</span>` +
              `<span class="badge ${envBadgeClass(e)}">${esc(e.badge || e.type || "Env")}</span>` +
              (e.isProtected ? `<span class="badge badge-fail" title="${esc(e.protectionReason)}">🔒 Read-Only</span>` : "") +
              (e.region ? `<span class="badge">${esc(e.region)}</span>` : "") +
              (e.isActive ? `<span class="badge badge-ok">● Active</span>` : "") +
            `</div>` +
            `<div class="env-row-meta"><code>${esc(e.url)}</code>${e.id ? `<span>ID: <code>${esc(e.id)}</code></span>` : ""}</div>` +
            (e.isProtected && e.protectionReason ? `<div style="margin-top:3px;font-size:10.8px;color:#f4a261">Safety Lock: ${esc(e.protectionReason)}</div>` : "") +
          `</div>` +
          `<div class="env-row-actions">` +
            (e.isActive
              ? `<button class="tb-btn" type="button" disabled>Active</button>`
              : `<button class="tb-btn ${e.isProtected ? "" : "primary"}" type="button" style="${e.isProtected ? "border-color:#cca700;color:#ffe0bd" : ""}" data-switch-env-idx="${idx}">${e.isProtected ? "Switch (Read-Only)" : "Switch"}</button>`) +
          `</div>` +
        `</div>`
      );
    }).join("");

    listEl.querySelectorAll("[data-switch-env-idx]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const target = items[Number(btn.dataset.switchEnvIdx)];
        if (target) handleSwitchEnvironment(target, btn);
      });
    });
  }

  async function refreshEnvironmentList() {
    envLoading = true;
    renderEnvModal();
    try {
      envCatalog = await api("/api/environments");
      if (envCatalog.active && data) {
        data.activeEnv = envCatalog.active;
        renderActiveEnvChrome();
      }
    } catch (err) {
      envCatalog = { ok: false, active: data?.activeEnv || {}, environments: [], error: err?.message || String(err) };
    } finally {
      envLoading = false;
      renderEnvModal();
    }
  }

  function openEnvSwitcher() {
    const modal = document.getElementById("env-switcher-modal");
    if (!modal) return;
    modal.classList.remove("hidden");
    renderEnvModal();
    if (!envCatalog && !envLoading) {
      refreshEnvironmentList();
    }
  }

  function closeEnvSwitcher() {
    document.getElementById("env-switcher-modal")?.classList.add("hidden");
  }

  async function handleSwitchEnvironment(target, btnEl) {
    const lockNotice = target.isProtected
      ? `\n\nNOTE: Read-Only Safety Lock will activate (${target.protectionReason}). All live writes & deployments will be blocked.`
      : "";
    const msg =
      `Switch active environment to "${target.displayName}"?\n\n` +
      `URL:  ${target.url}\n` +
      `Type: ${target.badge || target.type}\n\n` +
      `This will update .env.local (DATAVERSE_URL, FNO_BASE_URL, ACTIVE_ENV_NAME, ACTIVE_ENV_TYPE) and run \`pac env select\`.` +
      lockNotice;
    if (!window.confirm(msg)) return;

    const origText = btnEl ? btnEl.textContent : "";
    if (btnEl) { btnEl.disabled = true; btnEl.textContent = "Switching…"; }
    setStatus(`Dynamics UDE Studio · Switching to ${target.displayName}…`);
    try {
      const res = await api("/api/environments/switch", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          environmentId: target.id || "",
          dataverseUrl: target.url,
          displayName: target.displayName,
          envType: target.type || "",
          confirm: true,
        }),
      });
      if (!res.ok) {
        setStatus("Switch environment failed: " + (res.error || "Unknown error"));
        if (btnEl && btnEl.isConnected) { btnEl.disabled = false; btnEl.textContent = origText; }
        return;
      }
      window.UdeStudioPP?.resetLiveCaches?.();
      dataQueryState.result = null;
      lastUdeOp = null;
      envCatalog = null;
      closeEnvSwitcher();
      await loadAll(true, true);
      window.UdeStudioPP?.refreshDoctorBadge?.(api, true);
      const fnoSummary = res.fnoBaseUrl ? `F&O linked (${res.fnoBaseUrl})` : "Dataverse-only (no F&O URL)";
      const lockSuffix = res.isProtected ? ` · 🔒 Read-Only (${res.protectionReason})` : "";
      setStatus(`Switched to ${res.displayName} · ${fnoSummary}${lockSuffix}`);
      showEnvToast(
        `<strong style="color:#fff">Switched to ${esc(res.displayName)}</strong> ` +
        `<span class="badge ${res.isProtected ? "badge-fail" : "badge-teal"}">${esc(res.isProtected ? "🔒 Read-Only" : res.envType)}</span>` +
        `<div style="margin-top:3px;color:#b5b5b5">${esc(fnoSummary)} · ${res.pacOk ? "PAC CLI synced" : "PAC CLI select note: " + esc(res.pacOutput || "check pac auth")}</div>` +
        `<div style="margin-top:4px;color:#9cdcfe">${esc(res.dvConnectHint || "Run `dv-connect` if you also want the local Dataverse MCP server pointed at this environment.")}</div>`
      );
    } catch (err) {
      setStatus("Switch environment failed: " + (err?.message || String(err)));
      if (btnEl && btnEl.isConnected) { btnEl.disabled = false; btnEl.textContent = origText; }
    }
  }

  async function loadAll(silent = false, force = false) {
    if (!silent) setStatus("F&O Studio · Scanning metadata…");
    data = await api(force ? "/api/snapshot?force=1" : "/api/snapshot");
    renderActiveEnvChrome();
    if (!refModels.length && data.aot.env.D365_REF_METADATA) {
      api("/api/ref-aot/models")
        .then((r) => {
          if (r.ok && Array.isArray(r.models)) {
            refModels = r.models;
            refClassicCategories = buildRefClassicCategories(refModels);
            renderAotSidebar();
          }
        })
        .catch(() => {});
    }
    document.getElementById("cnt-aot").textContent = String(data.aot.elements.length);
    document.getElementById("cnt-labels").textContent = String(data.aot.labels.length);
    const ppCount = data.powerPlatform.solutions.reduce(
      (n, s) => n + s.entities.length + s.apps.length + s.roles.length + s.envVars.length,
      0
    );
    document.getElementById("cnt-pp").textContent = String(ppCount);
    if (data.refResult) refResult = data.refResult;
    if (data.refSearchResults) refSearchResults = data.refSearchResults;
    if (data.findRefsResult) findRefsResult = data.findRefsResult;
    if (data.fetchXmlResult) ppFetchXmlState.result = data.fetchXmlResult;
    const bpBadge = document.getElementById("cnt-bp");
    if (bpBadge && data.debug) {
      const n = (data.debug.breakpoints || []).length;
      bpBadge.textContent = String(n);
      bpBadge.style.display = n > 0 || data.debug.status === "attached" || data.debug.status === "paused" ? "block" : "none";
      bpBadge.style.background = data.debug.status === "paused" ? "#cca700" : data.debug.status === "attached" ? "#4ec9b0" : "#e51400";
    }
    updateChrome();
    renderAotSidebar();
    renderMainArea();
    const caps = data.vscodeCaps || {};
    const syncOn = data.state.autoFollowChat !== false;
    statusRight.innerHTML =
      '<button id="btn-toggle-sync" style="background:rgba(255,255,255,0.16);border:none;color:#fff;padding:1px 7px;border-radius:2px;cursor:pointer;font-size:11px" title="Toggle automatic Chat ↔ Canvas file/selection sync">Chat Sync: ' +
      (syncOn ? "ON" : "OFF") +
      "</button>" +
      "<span>" +
      esc(
        (data.aot.env.D365_PACKAGE ? "Model: " + data.aot.env.D365_PACKAGE + "  ·  " : "") +
        (data.aot.env.D365_REF_METADATA ? "Ref Metadata: Connected" : "Ref Metadata: Unset")
      ) +
      "</span>";
    document.getElementById("btn-toggle-sync")?.addEventListener("click", () => {
      patchState({ autoFollowChat: !(data.state.autoFollowChat !== false) });
    });
    if (!silent) {
      setStatus("Dynamics UDE Studio · Ready (" + data.aot.models.length + " X++ models, " + data.aot.elements.length + " elements, " + data.powerPlatform.solutions.length + " Dataverse solution)");
    }
  }

  function updateChrome() {
    const cur = data?.state?.tab || "aot";
    document.querySelectorAll(".act-btn[data-tab]").forEach((b) => {
      if (b.dataset.tab === "power_platform") {
        b.setAttribute("aria-selected", "false");
      } else {
        b.setAttribute("aria-selected", (b.dataset.tab === cur || ((cur === "ref" || cur === "skills") && b.dataset.tab === "aot")) ? "true" : "false");
      }
    });
    if (cur === "power_platform" && window.UdeStudioPP) {
      window.UdeStudioPP.syncPpActivitySelection();
    }
    const vm = data?.state?.viewMode || "model";
    document.getElementById("btn-vm-model").setAttribute("aria-pressed", vm === "model" ? "true" : "false");
    document.getElementById("btn-vm-classic").setAttribute("aria-pressed", vm === "classic" ? "true" : "false");
    document.getElementById("btn-vm-project")?.setAttribute("aria-pressed", vm === "project" ? "true" : "false");
    if (aotFilterEl && aotFilterEl.value !== (data.state.aotFilter || "")) {
      aotFilterEl.value = data.state.aotFilter || "";
    }
  }

  async function patchState(patch) {
    data.state = await api("/api/state", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(patch),
    });
    updateChrome();
    renderAotSidebar();
    renderMainArea();
  }

  function getSelectedElement() {
    if (activeRefElement && data?.state?.selectedElementId === activeRefElement.id) {
      return activeRefElement;
    }
    if (!data?.aot?.elements?.length) return activeRefElement || null;
    return data.aot.elements.find((e) => e.id === data.state.selectedElementId) || data.aot.elements[0];
  }

  async function openReferenceElement(packageName, modelName, axType, name) {
    setStatus(`F&O Studio · Loading ${name} [${modelName}]…`);
    try {
      const qs = new URLSearchParams({ package: packageName, model: modelName, type: axType, name });
      const res = await api("/api/ref-element?" + qs.toString());
      if (!res.ok || !res.element) {
        setStatus("F&O Studio · " + (res.error || "Element not found"));
        return;
      }
      activeRefElement = res.element;
      selectedNodeKey = "root";
      showCodeMode = false;
      await patchState({
        tab: "aot",
        selectedElementId: res.element.id,
        selectedNodeKey: "root",
        activeRefElement: {
          id: res.element.id,
          packageName,
          modelName,
          axType,
          name: res.element.name,
        },
      });
      setStatus(`F&O Studio · Loaded ${res.element.name} (${res.element.modelName} · read-only)`);
    } catch (err) {
      setStatus("F&O Studio · Ref load error: " + err.message);
    }
  }

  async function ensureRefFolderLoaded(packageName, modelName, axType, offset = 0) {
    const key = `${packageName}/${modelName}/${axType}`;
    const existing = refFolderCache.get(key);
    if (existing && offset === 0 && !existing.loading) return;
    refFolderCache.set(key, {
      elements: existing?.elements || [],
      total: existing?.total || 0,
      hasMore: false,
      loading: true,
    });
    renderAotSidebar();
    try {
      const qs = new URLSearchParams({ package: packageName, model: modelName, type: axType, offset: String(offset), limit: "120" });
      const res = await api("/api/ref-aot/elements?" + qs.toString());
      const prev = offset > 0 ? (existing?.elements || []) : [];
      refFolderCache.set(key, {
        elements: prev.concat(res.elements || []),
        total: res.total || 0,
        hasMore: Boolean(res.hasMore),
        loading: false,
      });
    } catch {
      refFolderCache.set(key, { elements: [], total: 0, hasMore: false, loading: false });
    }
    renderAotSidebar();
  }

  function renderRefFolderItems(fKey, cached, selected, indentPx) {
    if (!cached || cached.loading) {
      return '<div style="padding:3px 0 3px ' + (indentPx + 4) + 'px;color:#8b8b8b;font-size:11px">Loading…</div>';
    }
    if (!cached.elements.length) {
      return '<div style="padding:3px 0 3px ' + (indentPx + 4) + 'px;color:#8b8b8b;font-size:11px">(empty)</div>';
    }
    let out = "";
    for (const rel of cached.elements) {
      const isSel = selected && selected.id === rel.id && data.state.tab === "aot";
      out +=
        '<button class="tree-row' + (isSel ? " selected" : "") + '" data-pick-ref="' + esc(rel.packageName) + "|" + esc(rel.modelName) + "|" + esc(rel.axType) + "|" + esc(rel.name) + '" style="padding-left:' + indentPx + 'px" title="' + esc(rel.name + (rel.edtType ? " (AxEdt" + rel.edtType + ")" : "")) + '">' +
          '<span class="ico">' + iconForAxType(rel.axType, rel.edtType) + "</span>" +
          '<span class="lbl">' + esc(rel.name) + "</span>" +
          (rel.edtType ? '<span class="meta">' + esc(rel.edtType) + "</span>" : "") +
        "</button>";
    }
    if (cached.hasMore) {
      out +=
        '<button class="tree-row" data-more-ref="' + esc(fKey) + '" data-offset="' + cached.elements.length + '" style="padding-left:' + indentPx + 'px;color:#3794ff">' +
          '<span class="lbl">Load more (' + cached.elements.length + " / " + cached.total + ")…</span>" +
        "</button>";
    }
    return out;
  }

  function renderAotSidebar() {
    if (!data) return;
    const flt = (data.state.aotFilter || "").trim().toLowerCase();
    const vm = data.state.viewMode || "model";
    const selected = getSelectedElement();
    const items = data.aot.elements.filter(
      (e) =>
        !flt ||
        e.name.toLowerCase().includes(flt) ||
        e.axType.toLowerCase().includes(flt) ||
        e.modelName.toLowerCase().includes(flt)
    );

    const groups = new Map();
    for (const el of items) {
      if (vm === "project") {
        const buckets = [];
        if (el.inActiveBranch) buckets.push(`Active Changes (${data.aot.gitBranch || "HEAD"})`);
        if (el.storyIds && el.storyIds.length) {
          for (const sid of el.storyIds) buckets.push(`Project · ${sid}`);
        } else if (!el.inActiveBranch) {
          buckets.push(`Shared · ${el.modelName}`);
        }
        for (const top of buckets) {
          const sub = el.typeLabel;
          if (!groups.has(top)) groups.set(top, new Map());
          const sm = groups.get(top);
          if (!sm.has(sub)) sm.set(sub, []);
          sm.get(sub).push(el);
        }
      } else {
        const top = vm === "model" ? el.modelName : el.category;
        const sub = el.typeLabel;
        if (!groups.has(top)) groups.set(top, new Map());
        const sm = groups.get(top);
        if (!sm.has(sub)) sm.set(sub, []);
        sm.get(sub).push(el);
      }
    }

    const sortedTopEntries = Array.from(groups.entries());
    if (vm === "classic") {
      sortedTopEntries.sort(([a], [b]) => categoryRank(a) - categoryRank(b) || a.localeCompare(b));
    } else if (vm === "project") {
      sortedTopEntries.sort(([a], [b]) => {
        const ra = a.startsWith("Active") ? 0 : a.startsWith("Project") ? 1 : 2;
        const rb = b.startsWith("Active") ? 0 : b.startsWith("Project") ? 1 : 2;
        return ra - rb || b.localeCompare(a);
      });
    }

    const wsHeading = vm === "project" ? "Logical Story Projects (No .rnrproj Needed)" : "Workspace Models";
    let html = '<div style="padding:4px 8px 2px;font-size:10px;font-weight:700;letter-spacing:0.06em;text-transform:uppercase;color:#8b8b8b">' + wsHeading + "</div>";
    for (const [top, sm] of sortedTopEntries) {
      const topKey = "aot:" + vm + ":" + top;
      const topClosed = collapsedNodes.has(topKey);
      const count = Array.from(sm.values()).reduce((a, b) => a + b.length, 0);
      html +=
        '<button class="tree-row" data-toggle="' + esc(topKey) + '" style="padding-left:6px;font-weight:600">' +
          '<span class="chev">' + (topClosed ? "▸" : "▾") + "</span>" +
          '<span class="ico">' + ICONS.folder + "</span>" +
          '<span class="lbl">' + esc(top) + '</span><span class="meta">' + count + "</span>" +
        "</button>";
      if (!topClosed) {
        const sortedSubEntries = Array.from(sm.entries()).sort(([a], [b]) => a.localeCompare(b));
        for (const [sub, els] of sortedSubEntries) {
          const subKey = "aot:" + vm + ":" + top + "/" + sub;
          const subClosed = collapsedNodes.has(subKey);
          const subAxType = els[0]?.axType || "";
          html +=
            '<button class="tree-row" data-toggle="' + esc(subKey) + '" style="padding-left:18px">' +
              '<span class="chev">' + (subClosed ? "▸" : "▾") + "</span>" +
              '<span class="ico">' + iconForAxType(subAxType) + "</span>" +
              '<span class="lbl">' + esc(sub) + '</span><span class="meta">' + els.length + "</span>" +
            "</button>";
          if (!subClosed) {
            for (const el of els) {
              const isSel = selected && selected.id === el.id && data.state.tab === "aot";
              const elEdtType = el.parsed?.edtType || "";
              html +=
                '<button class="tree-row' + (isSel ? " selected" : "") + '" data-pick-el="' + esc(el.id) + '" style="padding-left:34px" title="' + esc(el.relativePath + (elEdtType ? " (" + elEdtType + ")" : "")) + '">' +
                  '<span class="ico">' + iconForAxType(el.axType, elEdtType) + "</span>" +
                  '<span class="lbl">' + esc(el.name) + "</span>" +
                  (elEdtType ? '<span class="meta">' + esc(elEdtType) + "</span>" : "") +
                "</button>";
            }
          }
        }
      }
    }
    if (!groups.size) {
      html += '<div style="padding:6px 12px;color:#8b8b8b;font-size:11.5px">No matching workspace elements.</div>';
    }

    // Standard Reference Metadata (D365_REF_METADATA) — lazy-loaded or filtered!
    html += '<div style="padding:10px 8px 2px;font-size:10px;font-weight:700;letter-spacing:0.06em;text-transform:uppercase;color:#8b8b8b;border-top:1px solid #2b2b2b;margin-top:6px">Standard Metadata (Read-Only)</div>';
    if (!data.aot.env.D365_REF_METADATA) {
      html += '<div style="padding:6px 12px;color:#8b8b8b;font-size:11.5px">D365_REF_METADATA not configured in .env.local.</div>';
    } else if (flt.length >= 2) {
      if (!refFilterHits || refFilterHits.query !== flt) {
        html += '<div style="padding:6px 12px;color:#8b8b8b;font-size:11.5px">Searching standard metadata for "' + esc(flt) + '"…</div>';
      } else if (!refFilterHits.results.length) {
        html += '<div style="padding:6px 12px;color:#8b8b8b;font-size:11.5px">No standard elements match "' + esc(flt) + '".</div>';
      } else {
        for (const r of refFilterHits.results) {
          const rid = `ref:${r.packageName}/${r.modelName}/${r.axType}/${r.name}`;
          const isSel = selected && selected.id === rid && data.state.tab === "aot";
          html +=
            '<button class="tree-row' + (isSel ? " selected" : "") + '" data-pick-ref="' + esc(r.packageName) + "|" + esc(r.modelName) + "|" + esc(r.axType) + "|" + esc(r.name) + '" style="padding-left:10px" title="' + esc(r.relativePath) + '">' +
              '<span class="ico">' + iconForAxType(r.axType) + "</span>" +
              '<span class="lbl">' + esc(r.name) + '</span><span class="meta">' + esc(shortTypeBracket(r.axType)) + "</span>" +
            "</button>";
        }
      }
    } else if (vm === "classic") {
      if (refModels.length && !refClassicCategories.length) {
        refClassicCategories = buildRefClassicCategories(refModels);
      }
      const refRootClosed = collapsedNodes.has("aot:ref-root");
      html +=
        '<button class="tree-row" data-toggle="aot:ref-root" style="padding-left:6px;font-weight:600">' +
          '<span class="chev">' + (refRootClosed ? "▸" : "▾") + "</span>" +
          '<span class="ico">' + ICONS.entity + "</span>" +
          '<span class="lbl">Reference Categories</span><span class="meta">' + (refClassicCategories.length || "…") + "</span>" +
        "</button>";
      if (!refRootClosed) {
        for (const cat of refClassicCategories) {
          const cOpen = expandedRefCategories.has(cat.name);
          html +=
            '<button class="tree-row" data-toggle-ref-cat="' + esc(cat.name) + '" style="padding-left:18px">' +
              '<span class="chev">' + (cOpen ? "▾" : "▸") + "</span>" +
              '<span class="ico">' + ICONS.folder + "</span>" +
              '<span class="lbl">' + esc(cat.name) + '</span><span class="meta">' + cat.types.length + "</span>" +
            "</button>";
          if (cOpen) {
            for (const t of cat.types) {
              const tKey = `${cat.name}/${t.axType}`;
              const tOpen = expandedRefClassicTypes.has(tKey);
              html +=
                '<button class="tree-row" data-toggle-ref-ctype="' + esc(tKey) + '" style="padding-left:30px">' +
                  '<span class="chev">' + (tOpen ? "▾" : "▸") + "</span>" +
                  '<span class="ico">' + iconForAxType(t.axType) + "</span>" +
                  '<span class="lbl">' + esc(t.label) + '</span><span class="meta">' + t.models.length + "</span>" +
                "</button>";
              if (tOpen) {
                for (const rm of t.models) {
                  const fKey = `${rm.packageName}/${rm.modelName}/${t.axType}`;
                  const fOpen = expandedRefFolders.has(fKey);
                  const cached = refFolderCache.get(fKey);
                  const disp = rm.modelName === rm.packageName ? rm.modelName : `${rm.modelName} (${rm.packageName})`;
                  html +=
                    '<button class="tree-row" data-toggle-ref-folder="' + esc(fKey) + '" style="padding-left:42px">' +
                      '<span class="chev">' + (fOpen ? "▾" : "▸") + "</span>" +
                      '<span class="ico">' + ICONS.folder + "</span>" +
                      '<span class="lbl" title="' + esc(disp) + '">' + esc(disp) + '</span><span class="meta">' + (cached ? cached.total : "") + "</span>" +
                    "</button>";
                  if (fOpen) {
                    html += renderRefFolderItems(fKey, cached, selected, 56);
                  }
                }
              }
            }
          }
        }
      }
    } else {
      const refRootClosed = collapsedNodes.has("aot:ref-root");
      html +=
        '<button class="tree-row" data-toggle="aot:ref-root" style="padding-left:6px;font-weight:600">' +
          '<span class="chev">' + (refRootClosed ? "▸" : "▾") + "</span>" +
          '<span class="ico">' + ICONS.entity + "</span>" +
          '<span class="lbl">Reference Models</span><span class="meta">' + (refModels.length || "…") + "</span>" +
        "</button>";
      if (!refRootClosed) {
        for (const rm of refModels) {
          const mKey = `${rm.packageName}/${rm.modelName}`;
          const mOpen = expandedRefModels.has(mKey);
          const disp = rm.modelName === rm.packageName ? rm.modelName : `${rm.modelName} (${rm.packageName})`;
          html +=
            '<button class="tree-row" data-toggle-ref-model="' + esc(mKey) + '" style="padding-left:18px">' +
              '<span class="chev">' + (mOpen ? "▾" : "▸") + "</span>" +
              '<span class="ico">' + ICONS.folder + "</span>" +
              '<span class="lbl" title="' + esc(disp) + '">' + esc(disp) + '</span><span class="meta">' + rm.types.length + "</span>" +
            "</button>";
          if (mOpen) {
            for (const t of rm.types) {
              const fKey = `${rm.packageName}/${rm.modelName}/${t.axType}`;
              const fOpen = expandedRefFolders.has(fKey);
              const cached = refFolderCache.get(fKey);
              html +=
                '<button class="tree-row" data-toggle-ref-folder="' + esc(fKey) + '" style="padding-left:30px">' +
                  '<span class="chev">' + (fOpen ? "▾" : "▸") + "</span>" +
                  '<span class="ico">' + iconForAxType(t.axType) + "</span>" +
                  '<span class="lbl">' + esc(t.label) + '</span><span class="meta">' + (cached ? cached.total : "") + "</span>" +
                "</button>";
              if (fOpen) {
                html += renderRefFolderItems(fKey, cached, selected, 44);
              }
            }
          }
        }
      }
    }

    aotTreeEl.innerHTML = html;

    aotTreeEl.querySelectorAll("[data-toggle]").forEach((b) => {
      b.addEventListener("click", () => {
        const k = b.dataset.toggle;
        if (collapsedNodes.has(k)) collapsedNodes.delete(k);
        else collapsedNodes.add(k);
        renderAotSidebar();
      });
    });
    aotTreeEl.querySelectorAll("[data-toggle-ref-model]").forEach((b) => {
      b.addEventListener("click", () => {
        const k = b.dataset.toggleRefModel;
        if (expandedRefModels.has(k)) expandedRefModels.delete(k);
        else expandedRefModels.add(k);
        renderAotSidebar();
      });
    });
    aotTreeEl.querySelectorAll("[data-toggle-ref-cat]").forEach((b) => {
      b.addEventListener("click", () => {
        const k = b.dataset.toggleRefCat;
        if (expandedRefCategories.has(k)) expandedRefCategories.delete(k);
        else expandedRefCategories.add(k);
        renderAotSidebar();
      });
    });
    aotTreeEl.querySelectorAll("[data-toggle-ref-ctype]").forEach((b) => {
      b.addEventListener("click", () => {
        const k = b.dataset.toggleRefCtype;
        if (expandedRefClassicTypes.has(k)) expandedRefClassicTypes.delete(k);
        else expandedRefClassicTypes.add(k);
        renderAotSidebar();
      });
    });
    aotTreeEl.querySelectorAll("[data-toggle-ref-folder]").forEach((b) => {
      b.addEventListener("click", () => {
        const k = b.dataset.toggleRefFolder;
        if (expandedRefFolders.has(k)) {
          expandedRefFolders.delete(k);
          renderAotSidebar();
        } else {
          expandedRefFolders.add(k);
          const [pkg, mod, typ] = k.split("/");
          ensureRefFolderLoaded(pkg, mod, typ, 0);
        }
      });
    });
    aotTreeEl.querySelectorAll("[data-more-ref]").forEach((b) => {
      b.addEventListener("click", () => {
        const [pkg, mod, typ] = b.dataset.moreRef.split("/");
        ensureRefFolderLoaded(pkg, mod, typ, Number(b.dataset.offset || 0));
      });
    });
    aotTreeEl.querySelectorAll("[data-pick-el]").forEach((b) => {
      b.addEventListener("click", () => {
        activeRefElement = null;
        selectedNodeKey = "root";
        showCodeMode = false;
        patchState({ tab: "aot", selectedElementId: b.dataset.pickEl });
      });
    });
    aotTreeEl.querySelectorAll("[data-pick-ref]").forEach((b) => {
      b.addEventListener("click", () => {
        const [pkg, mod, typ, name] = b.dataset.pickRef.split("|");
        openReferenceElement(pkg, mod, typ, name);
      });
    });
  }

  /* Build authentic F&O Studio Element Structure Tree + Properties Map for ANY element */
  function buildDesignerModel(el) {
    const p = el.parsed || {};
    const labelMap = new Map((data.aot.labels || []).map((l) => [l.token, l.text]));
    const nodes = [];
    const propsByKey = new Map();

    const addNode = (key, depth, label, icon, kindTitle, props, expandable = false) => {
      nodes.push({ key, depth, label, icon, kindTitle, expandable });
      propsByKey.set(key, { kindTitle, props });
    };

    const rootTitle = shortTypeBracket(el.axType);
    addNode(
      "root",
      0,
      `${el.name} [${el.modelName}]`,
      iconForAxType(el.axType, p.edtType || ""),
      rootTitle,
      [
        { cat: "Identification", key: "Name", val: el.name, mod: true },
        { cat: "Identification", key: "ElementType", val: el.axType, mod: true },
        { cat: "Identification", key: "Model", val: el.modelName, mod: true },
        { cat: "Identification", key: "Package", val: el.packageName, mod: true },
        ...(p.targetElement ? [{ cat: "Extension", key: "ExtendsElement", val: p.targetElement, mod: true }] : []),
        ...(p.extensionOf ? [{ cat: "Extension", key: "ExtensionOf", val: p.extensionOf, mod: true }] : []),
        ...(p.virtualTableLogicalName ? [{ cat: "Dataverse", key: "VirtualTableLogicalName", val: p.virtualTableLogicalName, mod: true }] : []),
        ...(p.label ? [{ cat: "Appearance", key: "Label", val: p.label, resolved: p.labelText || labelMap.get(p.label) || "", mod: true }] : []),
        ...(p.help || p.helpText ? [{ cat: "Appearance", key: "HelpText", val: p.help || p.helpText, resolved: p.helpResolved || labelMap.get(p.help || p.helpText) || "", mod: true }] : []),
        ...(p.isExtensible !== undefined ? [{ cat: "Behavior", key: "IsExtensible", val: p.isExtensible ? "Yes" : "No", mod: true }] : []),
        ...(p.edtType ? [{ cat: "Data", key: "EdtType", val: p.edtType, mod: true }, { cat: "Data", key: "Extends", val: p.extends || p.enumType || "", mod: Boolean(p.extends || p.enumType) }, { cat: "Data", key: "StringSize", val: p.stringSize || "", mod: Boolean(p.stringSize) }] : []),
        ...(p.tableProps ? [
          { cat: "Data", key: "CacheLookup", val: p.tableProps.cacheLookup, mod: p.tableProps.cacheLookup !== "None" },
          { cat: "Data", key: "ClusteredIndex", val: p.tableProps.clusteredIndex, mod: Boolean(p.tableProps.clusteredIndex) },
          { cat: "Data", key: "PrimaryIndex", val: p.tableProps.primaryIndex, mod: Boolean(p.tableProps.primaryIndex) },
          { cat: "Data", key: "ReplacementKey", val: p.tableProps.replacementKey, mod: Boolean(p.tableProps.replacementKey) },
          { cat: "Data", key: "TableGroup", val: p.tableProps.tableGroup, mod: true },
          { cat: "Data", key: "TableType", val: p.tableProps.tableType, mod: false },
          { cat: "Appearance", key: "Label", val: p.tableProps.label, resolved: p.tableProps.labelText, mod: Boolean(p.tableProps.label) },
          { cat: "Appearance", key: "TitleField1", val: p.tableProps.titleField1, mod: Boolean(p.tableProps.titleField1) },
          { cat: "Appearance", key: "TitleField2", val: p.tableProps.titleField2, mod: Boolean(p.tableProps.titleField2) },
          { cat: "Behavior", key: "SaveDataPerCompany", val: p.tableProps.saveDataPerCompany, mod: false },
        ] : []),
        ...(p.kind === "form" ? [
          { cat: "Appearance", key: "Caption", val: p.caption, mod: Boolean(p.caption) },
          { cat: "Appearance", key: "Pattern", val: p.pattern, mod: Boolean(p.pattern) },
          { cat: "Data", key: "TitleDataSource", val: p.titleDataSource, mod: Boolean(p.titleDataSource) },
        ] : []),
        ...(p.kind === "data_entity" ? [
          { cat: "OData", key: "IsPublic", val: p.isPublic, mod: p.isPublic === "Yes" },
          { cat: "OData", key: "PublicEntityName", val: p.publicEntityName, mod: Boolean(p.publicEntityName) },
          { cat: "OData", key: "PublicCollectionName", val: p.publicCollectionName, mod: Boolean(p.publicCollectionName) },
          { cat: "Data Management", key: "DataManagementEnabled", val: p.dataManagementEnabled, mod: p.dataManagementEnabled === "Yes" },
          { cat: "Data Management", key: "StagingTable", val: p.stagingTable, mod: Boolean(p.stagingTable) },
          { cat: "Data", key: "PrimaryKey", val: p.primaryKey, mod: Boolean(p.primaryKey) },
        ] : []),
        { cat: "Metadata", key: "RelativePath", val: el.relativePath, mod: false },
        { cat: "Metadata", key: "Lines", val: String(el.lineCount), mod: false },
      ],
      true
    );

    if (p.kind === "table" || p.kind === "table_extension") {
      addNode("fields", 1, `Fields (${p.fields.length})`, ICONS.folder, "Fields Collection", [{ cat: "Summary", key: "Count", val: String(p.fields.length), mod: true }], true);
      for (const f of p.fields.slice(0, 120)) {
        addNode("field:" + f.name, 2, f.name, ICONS.field, `Table Field (${f.fieldType})`, [
          { cat: "Identification", key: "Name", val: f.name, mod: true },
          { cat: "Data", key: "FieldType", val: f.fieldType, mod: true },
          { cat: "Data", key: "ExtendedDataType", val: f.edt || "", mod: Boolean(f.edt) },
          { cat: "Data", key: "EnumType", val: f.enumType || "", mod: Boolean(f.enumType) },
          { cat: "Appearance", key: "Label", val: f.label || "", resolved: f.labelText || "", mod: Boolean(f.label) },
          { cat: "Appearance", key: "HelpText", val: f.helpText || "", resolved: f.helpResolved || "", mod: Boolean(f.helpText) },
          { cat: "Compliance", key: "AssetClassification", val: f.assetClassification || "", mod: Boolean(f.assetClassification) },
        ]);
      }
      addNode("fgroups", 1, `Field Groups (${p.fieldGroups.length + p.fieldGroupExtensions.length})`, ICONS.folder, "Field Groups", [
        { cat: "Summary", key: "NewGroups", val: String(p.fieldGroups.length), mod: true },
        { cat: "Summary", key: "ExtendedGroups", val: String(p.fieldGroupExtensions.length), mod: true },
      ], true);
      for (const fg of p.fieldGroups.slice(0, 80)) {
        addNode("fg:" + fg.name, 2, fg.name, ICONS.control, "Table Field Group", [
          { cat: "Identification", key: "Name", val: fg.name, mod: true },
          { cat: "Appearance", key: "Label", val: fg.label || "", resolved: fg.labelText || "", mod: Boolean(fg.label) },
          { cat: "Data", key: "Fields", val: fg.fields.join(", "), mod: true },
        ]);
      }
      for (const fge of p.fieldGroupExtensions) {
        addNode("fge:" + fge.name, 2, `${fge.name} [Extension]`, ICONS.control, "Field Group Extension", [
          { cat: "Identification", key: "ExtendedGroup", val: fge.name, mod: true },
          ...fge.fields.map((x) => ({
            cat: "Added Fields",
            key: x.dataField,
            val: `${x.positionType || "End"}${x.previousSibling ? " · " + x.previousSibling : ""}`,
            mod: true,
          })),
        ]);
      }
      const idxs = p.indexes || [];
      addNode("indexes", 1, `Indexes (${idxs.length})`, ICONS.folder, "Indexes", [{ cat: "Summary", key: "Count", val: String(idxs.length), mod: idxs.length > 0 }], idxs.length > 0);
      for (const ix of idxs.slice(0, 50)) {
        addNode("idx:" + ix.name, 2, ix.name, ICONS.field, "Table Index", [
          { cat: "Identification", key: "Name", val: ix.name, mod: true },
          { cat: "Data", key: "AllowDuplicates", val: ix.allowDuplicates, mod: ix.allowDuplicates === "No" },
          { cat: "Data", key: "AlternateKey", val: ix.alternateKey, mod: ix.alternateKey === "Yes" },
          { cat: "Data", key: "Fields", val: ix.fields.join(", "), mod: true },
        ]);
      }
      const rels = p.relations || [];
      addNode("relations", 1, `Relations (${rels.length})`, ICONS.folder, "Relations", [{ cat: "Summary", key: "Count", val: String(rels.length), mod: rels.length > 0 }], rels.length > 0);
      for (const rl of rels.slice(0, 60)) {
        addNode("rel:" + rl.name, 2, rl.name, ICONS.field, "Table Relation", [
          { cat: "Identification", key: "Name", val: rl.name, mod: true },
          { cat: "Data", key: "RelatedTable", val: rl.relatedTable, mod: true },
          { cat: "Data", key: "Cardinality", val: rl.cardinality || "", mod: Boolean(rl.cardinality) },
          { cat: "Data", key: "RelatedTableCardinality", val: rl.relatedTableCardinality || "", mod: Boolean(rl.relatedTableCardinality) },
        ]);
      }
      const tMethods = p.methods || [];
      if (tMethods.length > 0) {
        addNode("methods", 1, `Methods (${tMethods.length})`, ICONS.folder, "Table Methods", [{ cat: "Summary", key: "Count", val: String(tMethods.length), mod: true }], true);
        for (const m of tMethods.slice(0, 80)) {
          addNode("method:" + m.name, 2, m.name, ICONS.method, "Table Method", [
            { cat: "Identification", key: "Name", val: m.name, mod: true },
            { cat: "Signature", key: "Declaration", val: m.signature, mod: true },
          ]);
        }
      }
    } else if (p.kind === "form") {
      addNode("ds", 1, `Data Sources (${p.dataSources.length})`, ICONS.entity, "Form Data Sources", [{ cat: "Summary", key: "Count", val: String(p.dataSources.length), mod: true }], true);
      for (const ds of p.dataSources) {
        addNode("ds:" + ds.name, 2, `${ds.name} (${ds.table})`, ICONS.table, "Form Data Source", [
          { cat: "Identification", key: "Name", val: ds.name, mod: true },
          { cat: "Data", key: "Table", val: ds.table, mod: true },
          { cat: "Data", key: "JoinSource", val: ds.joinSource || "", mod: Boolean(ds.joinSource) },
          { cat: "Data", key: "LinkType", val: ds.linkType || "", mod: Boolean(ds.linkType) },
        ]);
      }
      addNode("design", 1, `Design (${p.controls.length} controls)`, ICONS.form, "Form Design", [
        { cat: "Appearance", key: "Caption", val: p.caption || "", mod: Boolean(p.caption) },
        { cat: "Appearance", key: "Pattern", val: p.pattern || "", mod: Boolean(p.pattern) },
      ], true);
      for (const c of p.controls.slice(0, 120)) {
        addNode("ctrl:" + c.name, 2, `${c.name} (${c.type})`, ICONS.control, `Form ${c.type} Control`, [
          { cat: "Identification", key: "Name", val: c.name, mod: true },
          { cat: "Identification", key: "ControlType", val: c.type, mod: true },
          { cat: "Appearance", key: "Caption", val: c.caption || "", mod: Boolean(c.caption) },
          { cat: "Data", key: "DataSource", val: c.dataSource || "", mod: Boolean(c.dataSource) },
          { cat: "Data", key: "DataField", val: c.dataField || "", mod: Boolean(c.dataField) },
          { cat: "Data", key: "DataGroup", val: c.dataGroup || "", mod: Boolean(c.dataGroup) },
        ]);
      }
      if (p.methods.length) {
        addNode("methods", 1, `Methods (${p.methods.length})`, ICONS.folder, "Form Methods", [{ cat: "Summary", key: "Count", val: String(p.methods.length), mod: true }], true);
        for (const m of p.methods) {
          addNode("method:" + m.name, 2, m.name, ICONS.method, "Form Method", [{ cat: "Identification", key: "Name", val: m.name, mod: true }]);
        }
      }
    } else if (p.kind === "data_entity") {
      addNode("fields", 1, `Fields (${p.fields.length})`, ICONS.folder, "Entity Fields", [{ cat: "Summary", key: "Count", val: String(p.fields.length), mod: true }], true);
      for (const f of p.fields.slice(0, 120)) {
        addNode("efield:" + f.name, 2, f.name, ICONS.field, `Entity Field (${f.mappingType})`, [
          { cat: "Identification", key: "Name", val: f.name, mod: true },
          { cat: "Data", key: "MappingType", val: f.mappingType, mod: true },
          { cat: "Data", key: "DataSource", val: f.dataSource, mod: Boolean(f.dataSource) },
          { cat: "Data", key: "DataField", val: f.dataField, mod: Boolean(f.dataField) },
          { cat: "Dataverse Virtual Table", key: "DataverseColumn", val: "mserp_" + f.name.toLowerCase(), mod: true },
        ]);
      }
    } else if (p.kind === "form_extension") {
      addNode("design", 1, `Design Extensions (${p.controls.length})`, ICONS.form, "Form Extension Controls", [
        { cat: "Identification", key: "TargetForm", val: p.targetElement, mod: true },
        { cat: "Summary", key: "ExtensionControls", val: String(p.controls.length), mod: true },
      ], true);
      for (const ec of p.controls) {
        const c = ec.control;
        addNode("ctrl:" + c.name, 2, `${c.name} (${c.type})`, ICONS.control, `Form ${c.type} Control`, [
          { cat: "Identification", key: "Name", val: c.name, mod: true },
          { cat: "Identification", key: "ControlType", val: c.type, mod: true },
          { cat: "Extension Anchor", key: "Parent", val: ec.parent, mod: true },
          { cat: "Extension Anchor", key: "PositionType", val: ec.positionType || "", mod: Boolean(ec.positionType) },
          { cat: "Extension Anchor", key: "PreviousSibling", val: ec.previousSibling || "", mod: Boolean(ec.previousSibling) },
          { cat: "Data", key: "DataSource", val: c.dataSource || "", mod: Boolean(c.dataSource) },
          { cat: "Data", key: "DataField", val: c.dataField || "", mod: Boolean(c.dataField) },
          { cat: "Data", key: "DataGroup", val: c.dataGroup || "", mod: Boolean(c.dataGroup) },
        ], c.children && c.children.length > 0);
        for (const ch of c.children || []) {
          addNode("ctrl:" + ch.name, 3, `${ch.name} (${ch.type})`, ICONS.field, `Form ${ch.type} Control`, [
            { cat: "Identification", key: "Name", val: ch.name, mod: true },
            { cat: "Identification", key: "ControlType", val: ch.type, mod: true },
            { cat: "Hierarchy", key: "ParentGroup", val: c.name, mod: true },
            { cat: "Hierarchy", key: "AnchorParent", val: ec.parent, mod: true },
            { cat: "Data", key: "DataSource", val: ch.dataSource || "", mod: Boolean(ch.dataSource) },
            { cat: "Data", key: "DataField", val: ch.dataField || "", mod: Boolean(ch.dataField) },
          ]);
        }
      }
    } else if (p.kind === "data_entity_extension") {
      addNode("fields", 1, `Fields (${p.fields.length})`, ICONS.folder, "Entity Mapped Fields", [{ cat: "Summary", key: "Count", val: String(p.fields.length), mod: true }], true);
      for (const f of p.fields) {
        addNode("efield:" + f.name, 2, f.name, ICONS.field, `Data Entity Field (${f.mappingType})`, [
          { cat: "Identification", key: "Name", val: f.name, mod: true },
          { cat: "Data", key: "MappingType", val: f.mappingType, mod: true },
          { cat: "Data", key: "DataSource", val: f.dataSource, mod: true },
          { cat: "Data", key: "DataField", val: f.dataField, mod: true },
          { cat: "Dataverse Virtual Table", key: "DataverseColumn", val: "mserp_" + f.name.toLowerCase(), mod: true },
        ]);
      }
    } else if (p.kind === "enum") {
      addNode("values", 1, `Enum Values (${p.values.length})`, ICONS.enum, "Enum Values", [{ cat: "Summary", key: "Count", val: String(p.values.length), mod: true }], true);
      for (const v of p.values) {
        addNode("val:" + v.name, 2, `${v.name} = ${v.value}`, ICONS.field, "Base Enum Value", [
          { cat: "Identification", key: "Name", val: v.name, mod: true },
          { cat: "Data", key: "Value", val: String(v.value), mod: true },
          { cat: "Appearance", key: "Label", val: v.label || "", resolved: v.labelText || "", mod: Boolean(v.label) },
        ]);
      }
    } else if (p.kind === "class") {
      addNode("decl", 1, "Declaration", ICONS.class, "Class Declaration", [
        { cat: "Identification", key: "ClassName", val: el.name, mod: true },
        { cat: "Extension", key: "ExtensionOf", val: p.extensionOf || "None", mod: Boolean(p.extensionOf) },
        { cat: "Testing", key: "IsSysTestCase", val: p.isSysTest ? "Yes" : "No", mod: p.isSysTest },
      ]);
      addNode("methods", 1, `Methods (${p.methods.length})`, ICONS.folder, "Methods", [{ cat: "Summary", key: "Count", val: String(p.methods.length), mod: true }], true);
      for (const m of p.methods) {
        addNode("method:" + m.name, 2, m.name, ICONS.method, "X++ Method", [
          { cat: "Identification", key: "Name", val: m.name, mod: true },
          { cat: "Signature", key: "Declaration", val: m.signature, mod: true },
          { cat: "Chain of Command", key: "CallsNext", val: m.callsNext ? "Yes" : "No", mod: m.callsNext },
          { cat: "Testing", key: "SysTestMethod", val: m.isTestMethod ? "Yes" : "No", mod: m.isTestMethod },
        ]);
      }
    }

    return { nodes, propsByKey };
  }

  async function sendToChat(prompt) {
    try {
      setStatus("Dynamics UDE Studio · Sending to Copilot Chat…");
      await api("/api/ask-chat", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ prompt }),
      });
      setStatus("Dynamics UDE Studio · Sent to Copilot Chat.");
    } catch (err) {
      setStatus("Ask Chat unavailable: " + err.message);
    }
  }

  function renderMainArea() {
    if (!data) return;
    syncContextualSidebar();
    const tab = data.state.tab || "aot";
    if (tab === "cockpit" && window.UdeStudioPP) {
      window.UdeStudioPP.renderCockpitTab({
        editorEl,
        data,
        api,
        setStatus,
        askChat: sendToChat,
        reloadAll: () => loadAll(true),
      });
    } else if (tab === "aot") renderDesigner();
    else if (tab === "ref") renderRefTab();
    else if (tab === "skills" && window.UdeStudioPP) {
      window.UdeStudioPP.renderErpSkillsTab({
        editorEl,
        data,
        api,
        setStatus,
        askChat: sendToChat,
        reloadAll: () => loadAll(true, true),
      });
    } else if (tab === "labels") renderLabelsTab();
    else if (tab === "data") renderDataTab();
    else if (tab === "debug") renderDebugTab();
    else if (tab === "power_platform") renderPowerPlatformTab();
    else if (tab === "build") renderBuildTab();
  }

  function renderDesigner() {
    const el = getSelectedElement();
    if (!el) {
      editorEl.innerHTML = '<div style="padding:20px;color:#8b8b8b">No custom X++ elements found under src/xpp/Metadata.</div>';
      return;
    }
    if (el.axType === "AxSkills" && window.UdeStudioPP) {
      window.UdeStudioPP.renderSkillElementDesigner({
        editorEl,
        data,
        api,
        setStatus,
        askChat: sendToChat,
        reloadAll: () => loadAll(true, true),
      }, el);
      return;
    }
    const { nodes, propsByKey } = buildDesignerModel(el);
    if (!propsByKey.has(selectedNodeKey)) selectedNodeKey = "root";
    const curProps = propsByKey.get(selectedNodeKey);

    const caps = data.vscodeCaps || {};
    const openLabel = caps.canOpenDesigner ? "Open in F&O Studio" : "Open in VS Code";
    const vscodeDeepLink = "vscode://file/" + el.filePath.replace(/\\/g, "/");
    const isForm = el.parsed?.kind === "form_extension" || el.parsed?.kind === "form";
    const supportsErd = ["table", "table_extension", "data_entity", "data_entity_extension"].includes(el.parsed?.kind);
    const canScaffoldExt = el.isReference && ["AxTable", "AxForm", "AxDataEntityView", "AxClass"].includes(el.axType);
    const canAiDesc = !el.isReference && ["AxDataEntityView", "AxDataEntityViewExtension", "AxForm", "AxFormExtension"].includes(el.axType);
    const aiBaseName = el.parsed?.targetElement || el.name.split(".")[0];
    const hasAiDesc = canAiDesc && (data.aot.aiProviders || []).some((p) => p.targetElement.toLowerCase() === aiBaseName.toLowerCase());

    // Build top tab bar (matching fostudio-table-designer.png & fostudio-form-designer.png)
    let html =
      '<div class="editor-tabbar">' +
        '<div class="editor-tabs">' +
          '<div class="ed-tab">' + iconForAxType(el.axType, el.parsed?.edtType || "") + "<span>" + esc(el.name) + " [" + esc(shortTypeBracket(el.axType)) + (el.parsed?.edtType ? " · " + esc(el.parsed.edtType) : "") + "]</span></div>" +
        "</div>" +
        '<div class="editor-toolbar">' +
          '<button class="tb-btn' + (showCodeMode ? " active" : "") + '" id="tb-code" title="Toggle X++ / XML Code View">' + ICONS.code + "<span>Code</span></button>" +
          (isForm
            ? '<button class="tb-btn' + (showPreviewPane && !showCodeMode ? " active" : "") + '" id="tb-layout" title="Toggle Light-Theme F&O Form Layout Preview">' + ICONS.layout + "<span>Layout</span></button>"
            : "") +
          (supportsErd
            ? '<button class="tb-btn' + (showErdPane && !showCodeMode ? " active" : "") + '" id="tb-erd" title="Toggle Visual Extension & Relationship Impact ERD">ERD</button>'
            : "") +
          '<button class="tb-btn" id="tb-refs" title="Find References & Chain of Command Implementations">Refs</button>' +
          (canScaffoldExt
            ? '<button class="tb-btn" id="tb-create-ext" title="Scaffold metadata extension in D365_CUSTOM_METADATA">+ Extension</button>' +
              '<button class="tb-btn" id="tb-create-coc" title="Scaffold Chain-of-Command _Extension class">+ CoC</button>' +
              '<button class="tb-btn" id="tb-create-test" title="Scaffold SysTest unit test class">+ SysTest</button>'
            : "") +
          (el.parsed?.targetElement && !el.isReference
            ? '<button class="tb-btn" id="tb-base" title="Inspect Standard Base Element (Bounded)">Base</button>'
            : "") +
          (canAiDesc
            ? (hasAiDesc
                ? '<span class="badge badge-ok" title="Has [McpAiDescriptionProviderAttribute]">AI Ready ✓</span>'
                : '<button class="tb-btn" id="tb-add-aidesc" style="border-color:#4ec9b0;color:#4ec9b0" title="Scaffold [McpAiDescriptionProviderAttribute] for Dynamics 365 ERP MCP">+ AI Desc</button>')
            : "") +
          '<button class="tb-btn" id="tb-ask-chat" style="border-color:#007acc;color:#75beff" title="Send selected element & node directly to Copilot Chat">Ask Chat</button>' +
          '<button class="tb-btn primary" id="tb-open-vsc" title="Open element in VS Code">' + ICONS.external + "<span>VS Code</span></button>" +
        "</div>" +
      "</div>" +
      '<div class="element-subhead">' +
        '<span class="el-name">' + esc(el.name) + " (" + esc(el.typeLabel) + ")</span>" +
        '<span class="el-badge">' + esc(el.modelName) + (el.isReference ? " · read-only" : " · extension-only") + "</span>" +
        '<span class="el-path">' + esc(el.relativePath) + "</span>" +
      "</div>";

    if (showCodeMode) {
      const codeBody =
        el.parsed?.kind === "class"
          ? highlightXpp(el.parsed.declaration + "\n\n" + el.parsed.methods.map((m) => m.source).join("\n\n"))
          : esc(el.rawXml);
      html += '<div class="code-scroll">' + codeBody + "</div>";
      editorEl.innerHTML = html;
      bindToolbar(el);
      return;
    }

    // Left Structure Tree
    let structHtml = "";
    for (const n of nodes) {
      const isSel = n.key === selectedNodeKey;
      structHtml +=
        '<button class="tree-row' + (isSel ? " selected" : "") + '" data-node="' + esc(n.key) + '" style="padding-left:' + (8 + n.depth * 16) + 'px">' +
          '<span class="chev">' + (n.expandable ? "▾" : "") + "</span>" +
          '<span class="ico">' + n.icon + "</span>" +
          '<span class="lbl">' + esc(n.label) + "</span>" +
        "</button>";
    }

    // Right Properties Grid (exact F&O Studio look: categorized headers, blue modified dots, blue @Label + italic resolved text)
    const pf = propFilter.toLowerCase();
    const filteredProps = (curProps.props || []).filter(
      (r) => !pf || r.key.toLowerCase().includes(pf) || String(r.val || "").toLowerCase().includes(pf) || String(r.resolved || "").toLowerCase().includes(pf)
    );
    let propsHtml = "";
    if (propSortAlpha) {
      const sorted = [...filteredProps].sort((a, b) => a.key.localeCompare(b.key));
      for (const r of sorted) propsHtml += renderPropRow(r);
    } else {
      const byCat = new Map();
      for (const r of filteredProps) {
        if (!byCat.has(r.cat)) byCat.set(r.cat, []);
        byCat.get(r.cat).push(r);
      }
      for (const [cat, list] of byCat.entries()) {
        propsHtml += '<div class="prop-cat">' + esc(cat) + "</div>";
        for (const r of list) propsHtml += renderPropRow(r);
      }
    }

    // Bottom Live Preview Pane (Impact ERD, White F&O Form Preview, Editable Dark+ X++ for classes/methods, Light Virtual Table bridge)
    let previewHtml = "";
    if (showErdPane && supportsErd) {
      previewHtml = renderImpactErdPane(el);
    } else if (showPreviewPane) {
      if (el.parsed?.kind === "form_extension") {
        previewHtml = renderFnoLightFormPreview(el);
      } else if (el.parsed?.kind === "form") {
        previewHtml = renderStandardFormLightPreview(el);
      } else if (el.parsed?.kind === "class") {
        const isDecl = selectedNodeKey === "decl";
        const mKey = selectedNodeKey.startsWith("method:") ? selectedNodeKey.slice(7) : null;
        const mObj = mKey ? el.parsed.methods.find((m) => m.name === mKey) : null;
        const canEdit = !el.isReference && (isDecl || Boolean(mObj));
        const activeKey = isDecl ? "__DECLARATION__" : mObj ? mObj.name : null;
        const snippet = isDecl
          ? el.parsed.declaration
          : mObj
          ? mObj.source
          : el.parsed.declaration + "\n\n" + el.parsed.methods.map((m) => m.source).join("\n\n");
        const isEditing = canEdit && editingMethodKey === activeKey;
        // Compute 1-based compiled .xpp line offset for clickable breakpoints
        let startLine = 1;
        if (mObj) {
          startLine = (el.parsed.declaration || "").split(/\r?\n/).length + 2;
          for (const prev of el.parsed.methods) {
            if (prev.name === mObj.name) break;
            startLine += (prev.source || "").split(/\r?\n/).length + 2;
          }
        }
        const bpSet = new Map((data.debug?.breakpoints || []).filter((b) => b.elementName === el.name && b.modelName === el.modelName).map((b) => [b.line, b]));
        const renderGutteredXpp = (code) =>
          String(code || "")
            .split(/\r?\n/)
            .map((ln, idx) => {
              const lineNo = startLine + idx;
              const bp = bpSet.get(lineNo);
              return (
                '<div class="code-line">' +
                  '<span class="bp-gutter" data-bp-line="' + lineNo + '" title="Click to toggle X++ breakpoint at line ' + lineNo + '">' +
                    (bp ? '<span class="bp-dot' + (bp.verified ? "" : " pending") + '"></span>' : "") +
                    "<span>" + lineNo + "</span>" +
                  "</span>" +
                  '<span class="code-text">' + highlightXpp(ln) + "</span>" +
                "</div>"
              );
            })
            .join("");
        previewHtml =
          '<div class="preview-pane code-dark">' +
            '<div class="xpp-editor-bar">' +
              "<span>" + esc(isDecl ? "Class Declaration" : mObj ? "Method: " + mObj.name : "Full Class Source") + ' <span style="color:#8b8b8b">(click line # to toggle breakpoint)</span></span>' +
              '<span style="display:flex;gap:6px">' +
                (canEdit && !isEditing ? '<button class="tb-btn primary" id="btn-edit-xpp">Edit X++</button>' : "") +
                (isEditing ? '<button class="tb-btn primary" id="btn-save-xpp">Save</button><button class="tb-btn" id="btn-save-compile-xpp" style="border-color:#007acc">Save &amp; Compile</button><button class="tb-btn" id="btn-cancel-xpp">Cancel</button>' : "") +
              "</span>" +
            "</div>" +
            (isEditing
              ? '<textarea class="xpp-textarea" id="xpp-edit-box" spellcheck="false">' + esc(snippet) + "</textarea>"
              : '<div class="code-scroll" style="white-space:normal">' + renderGutteredXpp(snippet) + "</div>") +
          "</div>";
      } else if (el.parsed?.kind === "table" && selectedNodeKey.startsWith("method:")) {
        const mObj = (el.parsed.methods || []).find((m) => m.name === selectedNodeKey.slice(7));
        if (mObj) previewHtml = '<div class="preview-pane code-dark"><div class="code-scroll">' + highlightXpp(mObj.source) + "</div></div>";
      } else if (el.parsed?.kind === "data_entity_extension" || el.parsed?.kind === "data_entity") {
        previewHtml = renderEntityLightPreview(el);
      }
    }

    html +=
      '<div class="designer-wrap">' +
        '<div class="designer-top">' +
          '<div class="struct-pane" aria-label="Element structure">' + structHtml + "</div>" +
          '<div class="prop-pane" aria-label="Properties inspector">' +
            '<div class="prop-head">' + esc(curProps.kindTitle) + "</div>" +
            '<div class="prop-filter-bar">' +
              '<input class="vsc-input" id="prop-filter" type="search" placeholder="Filter properties (Ctrl+F)" value="' + esc(propFilter) + '" />' +
              '<button class="icon-btn' + (!propSortAlpha ? " active" : "") + '" id="btn-prop-cat" title="Categorized">≡</button>' +
              '<button class="icon-btn' + (propSortAlpha ? " active" : "") + '" id="btn-prop-az" title="Alphabetical">A-Z</button>' +
            "</div>" +
            '<div class="prop-list">' + (propsHtml || '<div style="padding:12px;color:#8b8b8b">No matching properties.</div>') + "</div>" +
          "</div>" +
        "</div>" +
        previewHtml +
      "</div>";

    editorEl.innerHTML = html;
    bindToolbar(el);
    editorEl.querySelectorAll("[data-node]").forEach((b) => {
      b.addEventListener("click", () => {
        selectedNodeKey = b.dataset.node;
        api("/api/state", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ selectedNodeKey }),
        }).catch(() => {});
        renderDesigner();
      });
    });
    editorEl.querySelectorAll("[data-preview-ctrl]").forEach((f) => {
      f.addEventListener("click", () => {
        selectedNodeKey = "ctrl:" + f.dataset.previewCtrl;
        renderDesigner();
      });
    });
    editorEl.querySelectorAll("[data-label-jump]").forEach((a) => {
      a.addEventListener("click", (e) => {
        e.preventDefault();
        patchState({ tab: "labels", labelFilter: a.dataset.labelJump });
      });
    });
    const pfInput = document.getElementById("prop-filter");
    if (pfInput) {
      pfInput.addEventListener("input", (e) => {
        propFilter = e.target.value;
        renderDesigner();
        const n = document.getElementById("prop-filter");
        if (n) { n.focus(); n.setSelectionRange(n.value.length, n.value.length); }
      });
    }
    document.getElementById("btn-prop-cat")?.addEventListener("click", () => { propSortAlpha = false; renderDesigner(); });
    document.getElementById("btn-prop-az")?.addEventListener("click", () => { propSortAlpha = true; renderDesigner(); });
  }

  function renderPropRow(r) {
    const isLbl = typeof r.val === "string" && r.val.startsWith("@");
    const valHtml = isLbl
      ? '<a class="prop-label-tok" href="#" data-label-jump="' + esc(r.val.split(":")[1] || r.val) + '">' + esc(r.val) + "</a>" +
        (r.resolved ? '<span class="prop-label-res">' + esc(r.resolved) + "</span>" : "")
      : esc(r.val || "");
    return (
      '<div class="prop-row">' +
        '<div class="prop-key' + (r.mod ? " modified" : "") + '">' +
          (r.mod ? '<span class="mod-dot"></span>' : '<span class="mod-spacer"></span>') +
          "<span>" + esc(r.key) + "</span>" +
        "</div>" +
        '<div class="prop-val">' + valHtml + "</div>" +
      "</div>"
    );
  }

  /* Authentic WHITE D365 F&O Form Preview pane matching real F&O Studio (fostudio-form-designer.png) */
  function renderFnoLightFormPreview(el) {
    const p = el.parsed;
    // Resolve labels from TableExtension fields + custom AxEdt & AxEnum elements
    const edtLabelLookup = new Map();
    for (const other of data.aot.elements) {
      if (other.axType === "AxEdt" && other.parsed?.labelText) {
        edtLabelLookup.set(other.name, other.parsed.labelText);
      }
    }
    const fieldLabelLookup = new Map();
    for (const other of data.aot.elements) {
      if (other.axType === "AxTableExtension" && other.parsed?.fields) {
        for (const f of other.parsed.fields) {
          const resolved = f.labelText || (f.edt && edtLabelLookup.get(f.edt)) || f.name;
          fieldLabelLookup.set(f.name, { label: resolved, enumType: f.enumType });
        }
      }
    }
    const enumLookup = new Map();
    for (const other of data.aot.elements) {
      if (other.axType === "AxEnum" && other.parsed?.values) {
        enumLookup.set(other.name, other.parsed.values.map((v) => v.labelText || v.name));
      }
    }

    const fastTabMap = {
      UpperGroup: "General",
      TabGeneral: "General",
      TabCredit: "Credit and collections (Standard)",
      CredManCollectionsDetails: "Credit and collections (Credit Management)",
      TabPageSales: "Sales order defaults",
    };

    let tabsHtml = "";
    for (const ec of p.controls) {
      const c = ec.control;
      const tabTitle = fastTabMap[ec.parent] || ec.parent;
      const items = c.children && c.children.length ? c.children : [c];
      let fieldsHtml = "";
      if (c.children && c.children.length) {
        fieldsHtml += '<div class="fno-group-title">' + esc(c.dataGroup || c.name) + ' <span class="fno-tag">Custom Group · After ' + esc(ec.previousSibling || "end") + "</span></div>";
      }
      for (const item of items) {
        const meta = fieldLabelLookup.get(item.dataField) || { label: item.name, enumType: "" };
        const isSel = selectedNodeKey === "ctrl:" + item.name;
        let ctrlWidget = "";
        if (item.type === "ComboBox") {
          const vals = enumLookup.get(meta.enumType) || ["Unrated", "Bronze", "Silver", "Gold"];
          ctrlWidget = '<div class="fno-ctrl"><span>' + esc(vals[vals.length - 1] || vals[0]) + '</span><span style="color:#605e5c">▾</span></div>';
        } else if (item.type === "CheckBox") {
          ctrlWidget = '<div class="fno-chk"><span style="display:inline-block;width:30px;height:15px;border-radius:99px;background:#0078d4;position:relative"><span style="position:absolute;right:2px;top:2px;width:11px;height:11px;border-radius:50%;background:#fff"></span></span><span>Yes</span></div>';
        } else {
          ctrlWidget = '<div class="fno-ctrl"><span style="color:#605e5c">' + esc(item.dataSource + "." + item.dataField) + "</span></div>";
        }
        fieldsHtml +=
          '<div class="fno-field custom' + (isSel ? " selected" : "") + '" data-preview-ctrl="' + esc(item.name) + '">' +
            "<label>" + esc(meta.label) + '<span class="fno-tag">' + esc(el.modelName) + "</span></label>" +
            ctrlWidget +
          "</div>";
      }

      tabsHtml +=
        '<div class="fno-fasttab">' +
          '<div class="fno-fasttab-head"><span>▾ ' + esc(tabTitle) + '</span><span style="font-size:11px;color:#605e5c;font-weight:400">Anchor: ' + esc(ec.parent) + " · " + esc(ec.positionType) + " " + esc(ec.previousSibling) + "</span></div>" +
          '<div class="fno-fasttab-body">' + fieldsHtml + "</div>" +
        "</div>";
    }

    return (
      '<div class="preview-pane fno-light" aria-label="D365 F&O Form Layout Preview">' +
        '<div class="fno-actionpane">' +
          '<span class="ap-active">Customer</span><span>Sell</span><span>Invoice</span><span>Collect</span><span>Options</span>' +
          '<span style="margin-left:auto;color:#605e5c;font-size:11px">F&amp;O Form Preview · Click any control to inspect properties</span>' +
        "</div>" +
        '<div class="fno-canvas">' +
          '<div class="fno-form-title">' + esc(p.targetElement) + " — Live Extension Preview</div>" +
          tabsHtml +
        "</div>" +
      "</div>"
    );
  }

  function renderStandardFormLightPreview(el) {
    const p = el.parsed;
    const tabPages = p.controls.filter((c) => c.type === "TabPage").slice(0, 8);
    const dataFields = p.controls.filter((c) => c.dataField).slice(0, 14);
    const quickFilter = p.controls.find((c) => c.name.toLowerCase().includes("quickfilter"));
    return (
      '<div class="preview-pane fno-light" aria-label="Standard F&O Form Preview">' +
        '<div class="fno-actionpane">' +
          '<span class="ap-active">' + esc(el.name) + "</span>" +
          tabPages.slice(0, 4).map((t) => "<span>" + esc(t.name) + "</span>").join("") +
          '<span style="margin-left:auto;color:#605e5c;font-size:11px">' + esc(p.pattern || "Standard Form") + " · Read-Only Preview</span>" +
        "</div>" +
        '<div class="fno-canvas">' +
          '<div class="fno-form-title">' + esc(el.name) + (p.caption ? ' <span style="font-size:13px;color:#605e5c;font-weight:400">' + esc(p.caption) + "</span>" : "") + "</div>" +
          (quickFilter ? '<div style="border:1px dashed #c8c6c4;padding:5px 10px;color:#605e5c;margin-bottom:10px;font-size:12px">Custom ' + esc(quickFilter.name) + "</div>" : "") +
          (dataFields.length
            ? '<table style="width:100%;border-collapse:collapse;font-size:12px"><thead><tr style="border-bottom:2px solid #e1dfdd;color:#323130">' +
              dataFields.slice(0, 8).map((c) => '<th style="text-align:left;padding:6px 8px;white-space:nowrap">' + esc(c.dataField || c.name) + "</th>").join("") +
              '</tr></thead><tbody><tr style="border-bottom:1px solid #edebe9;color:#8a8886">' +
              dataFields.slice(0, 8).map((c) => '<td style="padding:6px 8px">' + esc(c.type) + "</td>").join("") +
              "</tr></tbody></table>"
            : '<div style="color:#605e5c">Data sources: ' + p.dataSources.map((d) => esc(d.table)).join(", ") + "</div>") +
        "</div>" +
      "</div>"
    );
  }

  function renderImpactErdPane(el) {
    const baseName = el.parsed?.targetElement || el.name.split(".")[0];
    const relatedCustom = (data.aot.elements || []).filter((c) => {
      const n = c.name.toLowerCase();
      const b = baseName.toLowerCase();
      return (
        n.startsWith(b + ".") ||
        n.startsWith(b + "_") ||
        (c.parsed?.extensionOf || "").toLowerCase().includes(b) ||
        (c.parsed?.fields || []).some((f) => (f.dataSource || "").toLowerCase() === b)
      );
    });
    const relTables = (el.parsed?.relations || []).slice(0, 5).map((r) => r.relatedTable).filter(Boolean);
    const vts = [];
    for (const sol of data.powerPlatform.solutions || []) {
      for (const e of sol.entities || []) {
        if (e.isVirtual) {
          vts.push({ logicalName: e.logicalName, solution: sol.uniqueName, apps: sol.apps.map((a) => a.displayName) });
        }
      }
    }
    const leftNodes = relTables.length ? relTables : ["CustGroup", "DirPartyTable"];
    const rightNodes = relatedCustom.slice(0, 5).map((c) => ({ label: c.name, sub: shortTypeBracket(c.axType) }));
    const h = Math.max(210, 60 + Math.max(leftNodes.length, rightNodes.length, vts.length) * 44);
    let svg = `<svg viewBox="0 0 860 ${h}" width="100%" style="max-width:860px;height:auto" xmlns="http://www.w3.org/2000/svg">`;
    svg += `<defs><marker id="erdArr" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 1 L8 5 L0 9 Z" fill="#3794ff"/></marker></defs>`;
    // Center node: Base F&O Table / Entity
    const cy = Math.round(h / 2) - 24;
    svg += `<rect x="285" y="${cy}" width="210" height="48" rx="6" fill="#04395e" stroke="#007acc" stroke-width="1.6"/>`;
    svg += `<text x="390" y="${cy + 21}" text-anchor="middle" fill="#ffffff" font-size="12.5" font-weight="700">${esc(baseName)}</text>`;
    svg += `<text x="390" y="${cy + 37}" text-anchor="middle" fill="#9cdcfe" font-size="10.2">Standard F&amp;O Base Element</text>`;

    // Left column: Table Relations
    leftNodes.forEach((rn, i) => {
      const y = 24 + i * 42;
      svg += `<line x1="210" y1="${y + 16}" x2="283" y2="${cy + 24}" stroke="#4ec9b0" stroke-width="1.2" stroke-dasharray="4 3"/>`;
      svg += `<rect x="20" y="${y}" width="190" height="32" rx="4" fill="#252526" stroke="#4ec9b0" stroke-width="1"/>`;
      svg += `<text x="115" y="${y + 20}" text-anchor="middle" fill="#d4d4d4" font-size="11">${esc(rn)} (Relation)</text>`;
    });

    // Right column: Custom Extensions & Virtual Table
    const rightItems = [
      ...rightNodes.map((r) => ({ title: r.label, sub: r.sub, stroke: "#3794ff" })),
      ...vts.map((v) => ({ title: v.logicalName, sub: `Virtual Table · ${v.apps.join(", ") || v.solution}`, stroke: "#c586c0" })),
    ].slice(0, 6);
    rightItems.forEach((item, i) => {
      const y = 18 + i * 42;
      svg += `<line x1="495" y1="${cy + 24}" x2="565" y2="${y + 17}" stroke="${item.stroke}" stroke-width="1.4" marker-end="url(#erdArr)"/>`;
      svg += `<rect x="568" y="${y}" width="272" height="34" rx="4" fill="#252526" stroke="${item.stroke}" stroke-width="1.1"/>`;
      svg += `<text x="580" y="${y + 15}" fill="#ffffff" font-size="11" font-weight="600">${esc(item.title.slice(0, 34))}</text>`;
      svg += `<text x="580" y="${y + 28}" fill="#9e9e9e" font-size="9.6">${esc(item.sub.slice(0, 42))}</text>`;
    });
    svg += "</svg>";

    return (
      '<div class="preview-pane code-dark">' +
        '<div class="xpp-editor-bar"><span>Extension &amp; Relationship Impact ERD — ' + esc(baseName) + '</span><span style="color:#8b8b8b">' + rightNodes.length + " custom extension(s) · " + vts.length + " Virtual Table(s)</span></div>" +
        '<div class="erd-wrap">' + svg + "</div>" +
      "</div>"
    );
  }

  function renderEntityLightPreview(el) {
    const p = el.parsed;
    return (
      '<div class="preview-pane fno-light">' +
        '<div class="fno-actionpane"><span class="ap-active">OData &amp; Dataverse Virtual Table Projection</span><span style="margin-left:auto;color:#605e5c">Zero Data Copy · Same UDE</span></div>' +
        '<div class="fno-canvas">' +
          '<div class="fno-form-title">' + esc(p.targetElement) + " ⇄ " + esc(p.virtualTableLogicalName) + "</div>" +
          '<table style="width:100%;border-collapse:collapse;font-size:12px">' +
            '<thead><tr style="border-bottom:2px solid #e1dfdd;color:#605e5c"><th style="text-align:left;padding:6px">F&amp;O Table Field</th><th style="text-align:left;padding:6px">Data Entity Field</th><th style="text-align:left;padding:6px">Dataverse Virtual Column</th></tr></thead>' +
            "<tbody>" +
            p.fields.map((f) =>
              '<tr style="border-bottom:1px solid #edebe9"><td style="padding:6px"><strong>' + esc(f.dataSource + "." + f.dataField) + '</strong></td><td style="padding:6px">' + esc(f.name) + '</td><td style="padding:6px;color:#0078d4;font-family:Consolas,monospace">mserp_' + esc(f.name.toLowerCase()) + "</td></tr>"
            ).join("") +
            "</tbody></table>" +
        "</div>" +
      "</div>"
    );
  }

  async function runFindReferences(symbol) {
    const clean = String(symbol || "").trim();
    if (!clean) return;
    setStatus("F&O Studio · Finding references & CoC implementations for " + clean + "…");
    findRefsResult = await api("/api/find-refs?symbol=" + encodeURIComponent(clean) + "&scope=both");
    data.state.tab = "ref";
    updateChrome();
    renderRefTab();
    setStatus(
      findRefsResult.ok
        ? `F&O Studio · Found ${findRefsResult.counts.coc} CoC, ${findRefsResult.counts.extensions} extension(s), ${findRefsResult.counts.references} ref(s) for ${clean}`
        : "Find Refs: " + findRefsResult.error
    );
  }

  function bindToolbar(el) {
    document.getElementById("tb-code")?.addEventListener("click", () => {
      showCodeMode = !showCodeMode;
      editingMethodKey = null;
      renderDesigner();
    });
    document.getElementById("tb-layout")?.addEventListener("click", () => {
      showErdPane = false;
      showPreviewPane = !showPreviewPane;
      renderDesigner();
    });
    document.getElementById("tb-erd")?.addEventListener("click", () => {
      showErdPane = !showErdPane;
      showCodeMode = false;
      renderDesigner();
    });
    document.getElementById("tb-refs")?.addEventListener("click", () => {
      const sym = selectedNodeKey.startsWith("method:")
        ? selectedNodeKey.slice(7)
        : selectedNodeKey.startsWith("field:")
        ? selectedNodeKey.slice(6)
        : el.parsed?.targetElement || el.name;
      runFindReferences(sym);
    });
    document.getElementById("tb-add-aidesc")?.addEventListener("click", async () => {
      const target = el.parsed?.targetElement || el.name.split(".")[0];
      const kind = el.axType.includes("Form") ? "Form" : "DataEntity";
      if (!window.confirm(`Scaffold [McpAiDescriptionProviderAttribute] extension class for ${kind} "${target}"?`)) return;
      const res = await api("/api/fno/ai-description/scaffold", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ targetElement: target, targetKind: kind, confirm: true }),
      });
      setStatus(res.ok ? res.message : "AI Desc error: " + res.error);
      if (res.ok) await loadAll(true, true);
    });
    document.getElementById("tb-create-coc")?.addEventListener("click", async () => {
      const mName = window.prompt(`Method to wrap with Chain of Command on "${el.name}":`, "validateWrite");
      if (!mName) return;
      if (!window.confirm(`Scaffold Chain-of-Command class for "${el.name}.${mName}" in D365_CUSTOM_METADATA?`)) return;
      const res = await api("/api/dx/extend-ref", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ refElement: el.name, refType: el.axType, kind: "coc_class", methodName: mName, confirm: true }),
      });
      setStatus(res.ok ? res.message : "Scaffold error: " + res.error);
      if (res.ok) { activeRefElement = null; await loadAll(true); }
    });
    document.getElementById("tb-create-test")?.addEventListener("click", async () => {
      if (!window.confirm(`Scaffold SysTest unit test class for "${el.name}"?`)) return;
      const res = await api("/api/dx/extend-ref", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ refElement: el.name, refType: el.axType, kind: "systest_class", confirm: true }),
      });
      setStatus(res.ok ? res.message : "Scaffold error: " + res.error);
      if (res.ok) { activeRefElement = null; await loadAll(true); }
    });
    document.getElementById("tb-create-ext")?.addEventListener("click", async () => {
      let kind = "table_extension";
      if (el.axType === "AxForm") kind = "form_extension";
      else if (el.axType === "AxDataEntityView") kind = "data_entity_extension";
      else if (el.axType === "AxClass") kind = "coc_class";
      else if (el.axType === "AxTable") {
        const wantCoc = window.confirm(
          `Create an AxTableExtension for "${el.name}"?\n\nClick OK for AxTableExtension (${el.name}.MYFExtension), or Cancel to create a Chain of Command class (${el.name}_MYF_Extension) instead.`
        );
        kind = wantCoc ? "table_extension" : "coc_table";
      }
      setStatus(`F&O Studio · Scaffolding ${kind} for ${el.name}…`);
      try {
        const res = await api("/api/create-extension", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ targetElement: el.name, extensionKind: kind }),
        });
        activeRefElement = null;
        selectedNodeKey = "root";
        await loadAll(true);
        setStatus(`F&O Studio · Created ${res.relativePath} cleanly!`);
      } catch (err) {
        setStatus("Create Extension: " + err.message);
      }
    });
    document.getElementById("tb-base")?.addEventListener("click", () => {
      runRefQuery({ element: el.parsed.targetElement, type: "", mode: "Outline", filter: "", methodName: "" });
    });
    document.getElementById("tb-ask-chat")?.addEventListener("click", async () => {
      const nodeHint = selectedNodeKey && selectedNodeKey !== "root" ? ` (selected node: ${selectedNodeKey})` : "";
      const defaultQuestion = `Explain ${el.name} [${el.axType}] in ${el.modelName}${nodeHint} and suggest safe extension-only options if applicable.`;
      const userPrompt = window.prompt(`Ask Copilot Chat about ${el.name}${nodeHint}:`, defaultQuestion);
      if (!userPrompt || !userPrompt.trim()) return;
      const fullPrompt = `[From F&O Studio Canvas: ${el.name} | ${el.axType} | ${el.modelName} | ${el.relativePath}${nodeHint}]\n\n${userPrompt.trim()}`;
      setStatus("F&O Studio · Sending context to Copilot Chat…");
      try {
        await api("/api/ask-chat", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ prompt: fullPrompt }),
        });
        setStatus("F&O Studio · Sent to Copilot Chat!");
      } catch (err) {
        setStatus("Ask Chat error: " + err.message);
      }
    });
    document.getElementById("btn-edit-xpp")?.addEventListener("click", () => {
      editingMethodKey = selectedNodeKey === "decl" ? "__DECLARATION__" : selectedNodeKey.slice(7);
      renderDesigner();
    });
    document.getElementById("btn-cancel-xpp")?.addEventListener("click", () => {
      editingMethodKey = null;
      renderDesigner();
    });
    const doSaveXpp = async (andCompile) => {
      const box = document.getElementById("xpp-edit-box");
      if (!box || !editingMethodKey) return;
      setStatus("F&O Studio · Saving X++ source atomically…");
      try {
        await api("/api/class/save-method", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ filePath: el.filePath, methodName: editingMethodKey, newSource: box.value }),
        });
        editingMethodKey = null;
        await loadAll(true);
        setStatus("F&O Studio · Saved " + el.name);
        if (andCompile) await triggerValidation("xpp");
      } catch (err) {
        setStatus("Save X++ failed: " + err.message);
      }
    };
    document.getElementById("btn-save-xpp")?.addEventListener("click", () => doSaveXpp(false));
    document.getElementById("btn-save-compile-xpp")?.addEventListener("click", () => doSaveXpp(true));
    editorEl.querySelectorAll("[data-bp-line]").forEach((g) => {
      g.addEventListener("click", async () => {
        const line = Number(g.dataset.bpLine);
        try {
          const res = await api("/api/debug/breakpoint", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ modelName: el.modelName, axType: el.axType, elementName: el.name, line }),
          });
          data.debug = res.debug;
          renderDesigner();
          setStatus(`F&O Studio · Toggled breakpoint on ${el.name}:${line}`);
        } catch (err) {
          setStatus("Breakpoint error: " + err.message);
        }
      });
    });
    document.getElementById("tb-open-vsc")?.addEventListener("click", async () => {
      const mode = el.parsed?.kind === "form_extension" && data.vscodeCaps?.canOpenFormDesigner
        ? "formDesigner"
        : data.vscodeCaps?.canOpenDesigner
        ? "designer"
        : "file";
      try {
        const res = await api("/api/open-vscode", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ filePath: el.filePath, mode }),
        });
        if (res.ok) {
          setStatus("Opened " + el.name + " via " + res.used);
        } else if (res.fallbackUrl) {
          window.open(res.fallbackUrl, "_blank");
          setStatus("Launched VS Code via vscode:// link");
        }
      } catch (err) {
        setStatus("Open in VS Code failed: " + err.message);
      }
    });
  }

  /* Secondary Tabs in clean VS Code Dark Modern chrome */
  async function runRefQuery(q) {
    setStatus("Running bounded Get-XppMetadataView.ps1 on " + q.element + " (" + q.mode + ")…");
    refResult = await api("/api/ref-view", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(q),
    });
    data.state.tab = "ref";
    data.state.refQuery = q;
    updateChrome();
    renderRefTab();
    setStatus(refResult.ok ? "Bounded reference view ready: " + q.element : "Error: " + refResult.error);
  }

  function renderRefTab() {
    const q = data.state.refQuery || { element: "CustTable", type: "", mode: "Outline", filter: "", methodName: "" };
    const quick = ["CustTable", "SalesTable", "CustCustomerV3Entity", "CustVendorBlocked"];
    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab">' + ICONS.entity + "<span>Reference Metadata [Bounded · 150-line cap]</span></div></div>" +
      '<div class="editor-toolbar">' + quick.map((n) => '<button class="tb-btn" data-quick="' + n + '">' + n + "</button>").join("") + "</div></div>" +
      '<div class="panel-scroll">' +
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Get-XppMetadataView.ps1 Inspector</span><span class="badge badge-teal">Read-Only</span></div><div class="vsc-sec-body">' +
          '<form id="ref-form" class="form-grid">' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Element</div><input class="vsc-input" id="rf-el" value="' + esc(q.element) + '" required /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Type</div><select class="vsc-input" id="rf-type">' +
              ["", "AxTable", "AxForm", "AxClass", "AxDataEntityView", "AxEnum", "AxEdt"].map((t) => '<option value="' + t + '"' + (q.type === t ? " selected" : "") + ">" + (t || "Auto") + "</option>").join("") +
            "</select></div>" +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Mode</div><select class="vsc-input" id="rf-mode">' +
              ["Outline", "Schema", "Methods", "Controls", "Extensions", "Method"].map((m) => '<option value="' + m + '"' + (q.mode === m ? " selected" : "") + ">" + m + "</option>").join("") +
            "</select></div>" +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Filter / Method</div><input class="vsc-input" id="rf-flt" value="' + esc(q.mode === "Method" ? (q.methodName || "") : (q.filter || "")) + '" placeholder="e.g. Blocked or validateWrite" /></div>' +
            '<button class="tb-btn primary" type="submit">Inspect</button>' +
          "</form>" +
          '<form id="ref-search-form" style="display:flex;gap:6px;margin-top:8px">' +
            '<input class="vsc-input" id="rf-search" placeholder="Search reference XML filenames via excluded rg (e.g. CustCustomerV3)…" />' +
            '<button class="tb-btn" type="submit" style="border-color:#4a4a4a">Search Files</button>' +
          "</form>" +
        "</div></div>" +
        (findRefsResult ? renderFindRefsSection(findRefsResult) : "") +
        (refResult
          ? '<div class="vsc-section"><div class="vsc-sec-head"><span>' + esc(refResult.element) + " · " + esc(refResult.mode) + '</span><span class="badge ' + (refResult.ok ? "badge-ok" : "badge-fail") + '">' + (refResult.ok ? "OK" : "ERROR") + '</span></div><div class="code-scroll fill-scroll">' + esc(refResult.ok ? refResult.output : refResult.error) + "</div></div>"
          : "") +
        (refSearchResults?.ok
          ? '<div class="vsc-section"><div class="vsc-sec-head"><span>Search Matches (' + refSearchResults.results.length + ')</span></div><div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Element</th><th>Type</th><th>Package / Model</th><th></th></tr></thead><tbody>' +
            refSearchResults.results.map((r) => "<tr><td><code>" + esc(r.name) + "</code></td><td>" + esc(r.axType) + "</td><td>" + esc(r.packageName + "/" + r.modelName) + '</td><td><button class="tb-btn" data-ref-pick="' + esc(r.name) + '" data-ref-type="' + esc(r.axType) + '">Outline</button></td></tr>').join("") +
            "</tbody></table></div></div>"
          : "") +
      "</div>";

    document.getElementById("ref-form").addEventListener("submit", (e) => {
      e.preventDefault();
      const mode = document.getElementById("rf-mode").value;
      const flt = document.getElementById("rf-flt").value.trim();
      runRefQuery({
        element: document.getElementById("rf-el").value.trim(),
        type: document.getElementById("rf-type").value,
        mode,
        filter: mode === "Method" ? "" : flt,
        methodName: mode === "Method" ? flt : "",
      });
    });
    document.getElementById("ref-search-form").addEventListener("submit", async (e) => {
      e.preventDefault();
      refSearchResults = await api("/api/ref-search?q=" + encodeURIComponent(document.getElementById("rf-search").value.trim()));
      renderRefTab();
    });
    editorEl.querySelectorAll("[data-quick]").forEach((b) => b.addEventListener("click", () => runRefQuery({ element: b.dataset.quick, type: "", mode: "Outline", filter: "", methodName: "" })));
    editorEl.querySelectorAll("[data-ref-pick]").forEach((b) => b.addEventListener("click", () => runRefQuery({ element: b.dataset.refPick, type: b.dataset.refType || "", mode: "Outline", filter: "", methodName: "" })));
    editorEl.querySelectorAll("[data-open-hit]").forEach((b) => {
      b.addEventListener("click", () => {
        const [src, pkg, mod, typ, name] = b.dataset.openHit.split("|");
        if (src === "Custom") {
          activeRefElement = null;
          selectedNodeKey = "root";
          patchState({ tab: "aot", selectedElementId: `${mod}/${typ}/${name}` });
        } else {
          openReferenceElement(pkg, mod, typ, name);
        }
      });
    });
  }

  function renderFindRefsSection(fr) {
    if (!fr.ok) return '<div class="vsc-section"><div class="vsc-sec-head"><span>Find References</span><span class="badge badge-fail">' + esc(fr.error) + "</span></div></div>";
    const mkRows = (title, list) =>
      !list.length
        ? ""
        : '<div style="margin-bottom:8px"><div style="font-size:11px;font-weight:700;color:#9e9e9e;margin-bottom:4px">' + esc(title) + " (" + list.length + ')</div>' +
          '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Scope</th><th>Element</th><th>Model</th><th>Line</th><th>Snippet</th></tr></thead><tbody>' +
          list.map((h) =>
            '<tr><td><span class="badge ' + (h.source === "Custom" ? "badge-teal" : "") + '">' + esc(h.source) + "</span></td>" +
            '<td><a href="#" class="prop-label-tok" data-open-hit="' + esc(`${h.source}|${h.packageName}|${h.modelName}|${h.axType}|${h.element}`) + '">' + esc(h.element) + "</a></td>" +
            "<td>" + esc(h.modelName) + "</td><td>" + h.line + '</td><td><code style="font-size:10.8px">' + esc(h.snippet) + "</code></td></tr>"
          ).join("") +
          "</tbody></table></div></div>";
    return (
      '<div class="vsc-section"><div class="vsc-sec-head"><span>Where-Used &amp; CoC References: <code>' + esc(fr.symbol) + '</code></span>' +
      '<span class="badge badge-blue">' + fr.counts.coc + " CoC · " + fr.counts.extensions + " Ext · " + fr.counts.references + ' Refs</span></div>' +
      '<div class="vsc-sec-body">' +
        mkRows("Chain of Command Implementations", fr.cocHits) +
        mkRows("Metadata Extensions", fr.extHits) +
        mkRows("Code & Schema References", fr.refHits.slice(0, 40)) +
        (!fr.cocHits.length && !fr.extHits.length && !fr.refHits.length ? '<div style="color:#8b8b8b">No references found.</div>' : "") +
      "</div></div>"
    );
  }

  function renderLabelsTab() {
    const flt = (data.state.labelFilter || "").toLowerCase();
    const rows = data.aot.labels.filter((l) => !flt || l.key.toLowerCase().includes(flt) || l.text.toLowerCase().includes(flt) || l.comment.toLowerCase().includes(flt));
    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab">' + ICONS.label + "<span>Label Editor [en-US]</span></div></div>" +
      '<div class="editor-toolbar"><input class="vsc-input" style="width:220px" id="lbl-filter" type="search" placeholder="Filter labels…" value="' + esc(data.state.labelFilter || "") + '" /></div></div>' +
      '<div class="panel-scroll">' +
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Add or Update Label (Atomic Save)</span><span class="badge badge-teal">Human UI</span></div><div class="vsc-sec-body">' +
          '<form id="lbl-edit-form" class="form-grid">' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Label Key</div><input class="vsc-input" id="le-key" placeholder="e.g. HandlingLevelLabel" required /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Text (en-US)</div><input class="vsc-input" id="le-text" placeholder="Special handling level" required /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Comment</div><input class="vsc-input" id="le-comment" placeholder="Optional description" /></div>' +
            '<button class="tb-btn primary" type="submit">Save Label</button>' +
          "</form>" +
        "</div></div>" +
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Labels (' + rows.length + " / " + data.aot.labels.length + ')</span><span style="font-size:11px;color:#8b8b8b">Click a row to edit</span></div>' +
        '<div class="tbl-wrap"><table class="vsc-tbl"><thead><tr><th>Label ID</th><th>Text</th><th>Comment</th><th>Used In</th></tr></thead><tbody>' +
        rows.map((l) =>
          '<tr data-edit-lbl="' + esc(l.key) + '" data-edit-txt="' + esc(l.text) + '" data-edit-cmt="' + esc(l.comment || "") + '" style="cursor:pointer"><td><code>' + esc(l.token) + "</code></td><td>" + esc(l.text) + '</td><td style="color:#8b8b8b">' + esc(l.comment || "—") + "</td><td>" +
          (l.usages.length ? l.usages.map((u) => '<a href="#" class="prop-label-tok" data-jump="' + esc(u.id) + '">' + esc(u.name) + "</a>").join(", ") : '<span style="color:#8b8b8b">unused</span>') +
          "</td></tr>"
        ).join("") +
        "</tbody></table></div></div></div>";

    document.getElementById("lbl-edit-form").addEventListener("submit", async (e) => {
      e.preventDefault();
      const key = document.getElementById("le-key").value.trim();
      const text = document.getElementById("le-text").value.trim();
      const comment = document.getElementById("le-comment").value.trim();
      setStatus("F&O Studio · Saving label " + key + "…");
      try {
        const res = await api("/api/labels/save", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ key, text, comment }),
        });
        await loadAll(true);
        setStatus(`F&O Studio · Label ${res.token} ${res.action}!`);
      } catch (err) {
        setStatus("Save Label failed: " + err.message);
      }
    });
    editorEl.querySelectorAll("tr[data-edit-lbl]").forEach((tr) => {
      tr.addEventListener("click", (e) => {
        if (e.target.closest("a")) return;
        document.getElementById("le-key").value = tr.dataset.editLbl;
        document.getElementById("le-text").value = tr.dataset.editTxt;
        document.getElementById("le-comment").value = tr.dataset.editCmt;
      });
    });
    const inp = document.getElementById("lbl-filter");
    inp.addEventListener("input", (e) => {
      data.state.labelFilter = e.target.value;
      renderLabelsTab();
      const n = document.getElementById("lbl-filter");
      if (n) { n.focus(); n.setSelectionRange(n.value.length, n.value.length); }
    });
    editorEl.querySelectorAll("[data-jump]").forEach((a) => {
      a.addEventListener("click", (e) => { e.preventDefault(); activeRefElement = null; selectedNodeKey = "root"; patchState({ tab: "aot", selectedElementId: a.dataset.jump }); });
    });
  }

  async function runLiveDataQuery() {
    setStatus(`F&O Studio · Querying live ${dataQueryState.source === "dataverse" ? "Dataverse" : "F&O OData"} (${dataQueryState.entity})…`);
    const res = await api("/api/data-query", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        source: dataQueryState.source,
        entity: dataQueryState.entity,
        company: dataQueryState.company,
        select: dataQueryState.select,
        filter: dataQueryState.filter,
        top: dataQueryState.top,
      }),
    });
    dataQueryState.result = res;
    renderDataTab();
    setStatus(res.ok ? `F&O Studio · Loaded ${res.count} live row(s) from ${res.entity}` : "Data query: " + res.error);
  }

  function renderDataTab() {
    const q = dataQueryState;
    const presets = [
      { label: "F&O CustomersV3", source: "fno", entity: "CustomersV3", company: "usmf", select: "CustomerAccount,OrganizationName,CustomerGroupId,MYFCustomTier", filter: "" },
      { label: "F&O CustGroups", source: "fno", entity: "CustomerGroups", company: "usmf", select: "CustomerGroupId,Description,PaymentTermId", filter: "" },
      { label: "DV Virtual Customers", source: "dataverse", entity: "mserp_custcustomerv3entities", company: "", select: "mserp_customeraccount,mserp_organizationname,mserp_dataareaid,mserp_myfcustomtier", filter: "mserp_dataareaid eq 'usmf'" },
      { label: "DV Custom Visits", source: "dataverse", entity: "myf_samplevisits", company: "", select: "myf_name,myf_customeraccount,myf_observedtier,myf_visitdate", filter: "" },
      { label: "DV Custom Audits", source: "dataverse", entity: "myf_sampleaudits", company: "", select: "myf_name,myf_customeraccount,myf_evidencestatus,myf_auditoutcome,myf_certificationexpiry", filter: "" },
    ];
    const r = q.result;
    let resHtml = "";
    if (r) {
      if (!r.ok) {
        resHtml = '<div class="vsc-section"><div class="vsc-sec-head"><span>Query Error</span><span class="badge badge-fail">FAILED</span></div><div class="vsc-sec-body" style="color:#f14c4c">' + esc(r.error) + "</div></div>";
      } else {
        resHtml =
          '<div class="vsc-section"><div class="vsc-sec-head"><span>Live Rows: <code>' + esc(r.entity) + '</code></span><span class="badge badge-ok">' + r.count + ' row(s)</span></div>' +
          '<div style="overflow-x:auto"><table class="vsc-tbl"><thead><tr>' +
          r.columns.map((c) => "<th>" + esc(c) + "</th>").join("") +
          "</tr></thead><tbody>" +
          r.rows.map((row) => "<tr>" + r.columns.map((c) => "<td>" + esc(row[c] ?? "") + "</td>").join("") + "</tr>").join("") +
          "</tbody></table></div></div>";
      }
    }

    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab">' + ICONS.table + "<span>Live UDE Data Browser [OData &amp; Dataverse]</span></div></div>" +
      '<div class="editor-toolbar">' + presets.map((p, i) => '<button class="tb-btn" data-preset="' + i + '">' + esc(p.label) + "</button>").join("") + "</div></div>" +
      '<div class="panel-scroll">' +
        '<div class="vsc-section"><div class="vsc-sec-head"><span>Query Live UDE via Entra ID (az login)</span><span class="badge badge-teal">Read-Only</span></div><div class="vsc-sec-body">' +
          '<form id="data-form" class="form-grid">' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Source</div><select class="vsc-input" id="dq-src"><option value="fno"' + (q.source === "fno" ? " selected" : "") + '>F&amp;O OData</option><option value="dataverse"' + (q.source === "dataverse" ? " selected" : "") + '>Dataverse</option></select></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Entity Set</div><input class="vsc-input" id="dq-ent" value="' + esc(q.entity) + '" required /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Company</div><input class="vsc-input" id="dq-cmp" value="' + esc(q.company) + '" placeholder="usmf" /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">$select</div><input class="vsc-input" id="dq-sel" value="' + esc(q.select) + '" /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">$filter</div><input class="vsc-input" id="dq-flt" value="' + esc(q.filter) + '" /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">$top</div><input class="vsc-input" id="dq-top" type="number" min="1" max="100" value="' + q.top + '" /></div>' +
            '<button class="tb-btn primary" type="submit">Query</button>' +
          "</form>" +
        "</div></div>" +
        resHtml +
      "</div>";

    document.getElementById("data-form").addEventListener("submit", (e) => {
      e.preventDefault();
      dataQueryState.source = document.getElementById("dq-src").value;
      dataQueryState.entity = document.getElementById("dq-ent").value.trim();
      dataQueryState.company = document.getElementById("dq-cmp").value.trim();
      dataQueryState.select = document.getElementById("dq-sel").value.trim();
      dataQueryState.filter = document.getElementById("dq-flt").value.trim();
      dataQueryState.top = Number(document.getElementById("dq-top").value) || 25;
      runLiveDataQuery();
    });
    editorEl.querySelectorAll("[data-preset]").forEach((b) => {
      b.addEventListener("click", () => {
        const pr = presets[Number(b.dataset.preset)];
        Object.assign(dataQueryState, pr);
        runLiveDataQuery();
      });
    });
  }

  function renderDebugTab() {
    const dbg = data.debug || { status: "disconnected", breakpoints: [], stackFrames: [], variables: [], threads: [], evalHistory: [], logs: [] };
    const pre = data.debugPrereqs || { ok: false, defaultModules: ["Dynamics.AX.MyFactory.dll"] };
    const isAttached = dbg.status === "attached" || dbg.status === "paused";
    const isPaused = dbg.status === "paused";
    const statusBadge =
      dbg.status === "verified"
        ? '<span class="badge badge-ok">UDE TUNNEL VERIFIED</span>'
        : dbg.status === "paused"
        ? '<span class="badge" style="background:rgba(204,167,0,0.25);color:#cca700">PAUSED AT BREAKPOINT</span>'
        : dbg.status === "attached"
        ? '<span class="badge badge-ok">ATTACHED TO UDE AOS</span>'
        : dbg.status === "connecting"
        ? '<span class="badge badge-blue">CONNECTING…</span>'
        : dbg.status === "error"
        ? '<span class="badge badge-fail">ERROR</span>'
        : '<span class="badge">READY</span>';

    const modsVal = (dbg.includedModules && dbg.includedModules.length ? dbg.includedModules : pre.defaultModules || []).join(", ");

    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab">' + ICONS.class + "<span>X++ Remote UDE Debugger [DebuggerProxy · vsdbg via VS Code]</span></div></div>" +
      '<div class="editor-toolbar">' +
        statusBadge +
        '<button class="tb-btn primary" id="dbg-verify"' + (!pre.ok || dbg.status === "connecting" ? " disabled" : "") + '>Test UDE Debug Tunnel</button>' +
      "</div></div>" +
      '<div class="panel-scroll">' +
        '<div class="vsc-section"><div class="vsc-sec-head"><span>UDE Remote Debugger Setup (Zero Third-Party X++ Extension)</span><span class="badge ' + (pre.ok ? "badge-ok" : "badge-fail") + '">' + esc(pre.hint || "") + '</span></div><div class="vsc-sec-body">' +
          '<div class="form-grid">' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">Included X++ Symbol Modules (configured in .vscode/launch.json)</div><input class="vsc-input" id="dbg-mods" value="' + esc(modsVal) + '" /></div>' +
            '<div><div style="font-size:11px;color:#9e9e9e;margin-bottom:2px">AOS Target</div><input class="vsc-input" id="dbg-aos" value="' + esc(dbg.aos || "aos1") + '" /></div>' +
          "</div>" +
          (dbg.error ? '<div style="margin-top:8px;color:#f14c4c">' + esc(dbg.error) + "</div>" : "") +
          '<div style="margin-top:8px;font-size:11.5px;color:#cccccc;line-height:1.55">' +
            '<strong>How live UDE X++ debugging runs cleanly with zero third-party X++ extensions:</strong><br>' +
            '1. Click <strong>Test UDE Debug Tunnel</strong> above to verify Entra ID auth &amp; <code>wss://&lt;UDE&gt;/___sidecar/aos1/remote-debugger/connect</code> via Microsoft&#39;s <code>DebuggerProxy.exe</code>.<br>' +
            '2. Press <strong>F5</strong> in VS Code and select <strong>Attach to UDE AOS (X++ via DebuggerProxy)</strong> (<code>.vscode/launch.json</code> + <code>scripts/Start-UdeDebugProxy.ps1</code>) — VS Code&#39;s licensed <code>ms-dotnettools.csharp</code> (<code>vsdbg</code>) completes the official handshake automatically.' +
          "</div>" +
        "</div></div>" +

        '<div class="vsc-section"><div class="vsc-sec-head"><span>Tracked X++ Breakpoints &amp; PDB Source Paths (' + dbg.breakpoints.length + ')</span></div>' +
          (dbg.breakpoints.length
            ? '<table class="vsc-tbl"><thead><tr><th>Element</th><th>Line</th><th>Compiled PDB Source Path</th><th></th></tr></thead><tbody>' +
              dbg.breakpoints.map((b) =>
                "<tr><td><code>" + esc(b.elementName) + "</code></td><td>" + b.line + '</td><td><code>' + esc(b.xppPath) + '</code></td><td><button class="tb-btn" data-rm-bp="' + esc(`${b.modelName}|${b.axType}|${b.elementName}|${b.line}`) + '">×</button></td></tr>'
              ).join("") +
              "</tbody></table>"
            : '<div class="vsc-sec-body" style="color:#8b8b8b">Click any line number in an X++ Class view to bookmark breakpoint lines and inspect their exact PDB source paths.</div>') +
        "</div>" +

        '<div class="vsc-section"><div class="vsc-sec-head"><span>DebuggerProxy &amp; DAP Tunnel Console (' + dbg.logs.length + ')</span></div>' +
          '<div class="code-scroll" style="max-height:240px">' + esc(dbg.logs.join("\n") || "Click 'Test UDE Debug Tunnel' to verify live cloud UDE AOS connectivity.") + "</div>" +
        "</div>" +
      "</div>";

    document.getElementById("dbg-verify")?.addEventListener("click", async () => {
      const aos = document.getElementById("dbg-aos").value.trim() || "aos1";
      setStatus("F&O Studio · Testing live UDE remote-debugger WebSocket tunnel…");
      try {
        const res = await api("/api/debug/verify", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ aos }),
        });
        data.debug = res.debug;
        renderDebugTab();
        setStatus("F&O Studio · Live UDE remote-debugger tunnel VERIFIED!");
      } catch (err) {
        setStatus("Tunnel check failed: " + err.message);
        await loadAll(true);
      }
    });
    editorEl.querySelectorAll("[data-rm-bp]").forEach((b) => {
      b.addEventListener("click", async () => {
        const [modelName, axType, elementName, line] = b.dataset.rmBp.split("|");
        const res = await api("/api/debug/breakpoint", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ modelName, axType, elementName, line: Number(line) }) });
        data.debug = res.debug;
        renderDebugTab();
      });
    });
  }

  function renderPowerPlatformErdSvg(sol) {
    const vts = sol.entities.filter((e) => e.isVirtual);
    const natives = sol.entities.filter((e) => !e.isVirtual);
    const app = sol.apps[0];
    const role = sol.roles[0];
    const ev = sol.envVars[0];
    const rows = Math.max(natives.length, vts.length, 2);
    const h = Math.max(195, 56 + rows * 58);
    let svg = `<svg viewBox="0 0 860 ${h}" width="100%" style="max-width:860px;height:auto" xmlns="http://www.w3.org/2000/svg">`;
    svg += `<defs><marker id="ppArr" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 1 L8 5 L0 9 Z" fill="#c586c0"/></marker></defs>`;
    // Left: Model-Driven App + Security Role + Env Var
    svg += `<rect x="18" y="24" width="215" height="52" rx="6" fill="#04395e" stroke="#3794ff" stroke-width="1.4"/>`;
    svg += `<text x="125" y="45" text-anchor="middle" fill="#fff" font-size="12" font-weight="700">${esc(app ? app.displayName : sol.uniqueName)}</text>`;
    svg += `<text x="125" y="62" text-anchor="middle" fill="#9cdcfe" font-size="10">Model-Driven App · ${esc(sol.prefix)}_</text>`;
    if (role) {
      svg += `<rect x="18" y="92" width="215" height="36" rx="4" fill="#252526" stroke="#73c991" stroke-width="1.1"/>`;
      svg += `<text x="125" y="114" text-anchor="middle" fill="#73c991" font-size="10">Role: ${esc(role.name.slice(0, 34))}</text>`;
    }
    if (ev) {
      svg += `<rect x="18" y="138" width="215" height="34" rx="4" fill="#252526" stroke="#cca700" stroke-width="1"/>`;
      svg += `<text x="125" y="159" text-anchor="middle" fill="#dcdcaa" font-size="10">EnvVar: ${esc(ev.schemaName)} = ${esc(ev.defaultValue)}</text>`;
    }
    // Center: Custom Dataverse Tables
    natives.forEach((ent, i) => {
      const y = 38 + i * 64;
      svg += `<line x1="233" y1="54" x2="296" y2="${y + 24}" stroke="#c586c0" stroke-width="1.4" marker-end="url(#ppArr)"/>`;
      svg += `<rect x="300" y="${y}" width="235" height="50" rx="5" fill="#252526" stroke="#c586c0" stroke-width="1.3"/>`;
      svg += `<text x="312" y="${y + 20}" fill="#fff" font-size="11.5" font-weight="600">${esc(ent.displayName)}</text>`;
      svg += `<text x="312" y="${y + 37}" fill="#9e9e9e" font-size="9.8">${esc(ent.logicalName)} · ${ent.attributes.length} cols · ${ent.viewCount} views</text>`;
    });
    // Right: F&O Virtual Table(s) — arc cleanly over center cards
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

  function renderPowerPlatformTab() {
    if (window.UdeStudioPP) {
      window.UdeStudioPP.renderPowerPlatformStudio({
        editorEl,
        data,
        api,
        setStatus,
        askChat: sendToChat,
        reloadAll: () => loadAll(true),
        iconHtml: ICONS.entity,
      });
    }
  }

  function renderBuildTab() {
    const lv = data.state.lastValidation || {};
    const sec = (title, run, target) => {
      const badge = !run ? '<span class="badge">Not Run</span>' : run.ok ? '<span class="badge badge-ok">PASSED</span>' : '<span class="badge badge-fail">FAILED</span>';
      const rows = run?.rows?.length
        ? '<table class="vsc-tbl"><thead><tr><th>Tool</th><th>Target</th><th>Exit</th><th>Details</th><th>Status</th></tr></thead><tbody>' +
          run.rows.map((r) => "<tr><td><strong>" + esc(r.tool) + "</strong></td><td><code>" + esc(r.target) + "</code></td><td>" + r.exitCode + "</td><td>" + esc(r.details) + '</td><td><span class="badge ' + (r.status === "Pass" ? "badge-ok" : "badge-fail") + '">' + esc(r.status) + "</span></td></tr>").join("") +
          "</tbody></table>"
        : "";
      const diags = run?.diagnostics?.length
        ? '<div style="margin-top:8px"><div style="font-weight:600;color:#fff;margin-bottom:4px">Diagnostics (' + run.diagnostics.length + ')</div>' +
          '<table class="vsc-tbl"><thead><tr><th>Severity</th><th>Element</th><th>Line</th><th>Message</th><th></th></tr></thead><tbody>' +
          run.diagnostics.map((d, idx) =>
            '<tr><td><span class="badge ' + (d.severity === "error" ? "badge-fail" : "badge-blue") + '">' + esc(d.severity.toUpperCase()) + "</span></td><td><code>" + esc(d.element || d.code) + "</code></td><td>" + d.line + "</td><td>" + esc(d.message) + '</td><td><button class="tb-btn primary" data-fix-diag="' + idx + '">Fix in Chat</button></td></tr>'
          ).join("") + "</tbody></table></div>"
        : "";
      return (
        '<div class="vsc-section"><div class="vsc-sec-head"><span>' + esc(title) + '</span><span style="display:flex;gap:6px;align-items:center">' + badge +
        '<button class="tb-btn primary" data-run="' + target + '"' + (busy ? " disabled" : "") + ">" + (run ? "Re-run" : "Run") + "</button></span></div>" +
        '<div class="vsc-sec-body">' +
          (run ? '<div style="font-size:11px;color:#8b8b8b;margin-bottom:6px">Finished ' + esc(run.finishedAt) + " · " + (run.durationMs / 1000).toFixed(1) + "s</div>" + rows + diags +
          '<details style="margin-top:8px"><summary style="cursor:pointer;color:#9e9e9e">Console Output</summary><div class="code-scroll" style="max-height:280px;margin-top:6px">' + esc(run.output) + "</div></details>"
          : '<div style="color:#8b8b8b">Click Run to execute local validation.</div>') +
        "</div></div>"
      );
    };

    const isProtected = Boolean(data?.activeEnv?.isProtected);
    const lockReason = data?.activeEnv?.protectionReason || "Protected environment";
    const lockTitle = isProtected ? ` title="${esc("Blocked by Read-Only Safety Lock: " + lockReason)}"` : "";

    editorEl.innerHTML =
      '<div class="editor-tabbar"><div class="editor-tabs"><div class="ed-tab">' + ICONS.code + "<span>Build, Quality Gates &amp; Human-Gated UDE Deploy</span></div></div></div>" +
      '<div class="panel-scroll">' +
        sec("X++ Compiler & Best-Practice Gates (Invoke-XppBuildValidate.ps1)", lv.xpp, "xpp") +
        sec("Power Platform Hygiene & Pack (Invoke-PowerPlatformValidateDeploy.ps1)", lv.powerPlatform, "power_platform") +
        '<div class="vsc-section"><div class="vsc-sec-head"><span>UDE Deploy, DB Sync &amp; Virtual Table Refresh (Human-Confirmed Only)</span><span class="badge ' + (isProtected ? "badge-fail" : "badge-blue") + '">' + (isProtected ? "🔒 Read-Only Locked" : "pac package · Entra ID") + '</span></div><div class="vsc-sec-body">' +
          (isProtected ? '<div style="margin-bottom:8px;color:#f4a261;font-size:11.8px">🔒 Read-Only Safety Lock active (' + esc(lockReason) + '). Local compile remains available; UDE deploy, DB sync, and Virtual Table refresh are disabled.</div>' : "") +
          '<div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">' +
            '<button class="tb-btn primary" data-ude="compile"' + (busy ? " disabled" : "") + '>1. pac package compile</button>' +
            '<button class="tb-btn" style="border-color:#007acc" data-ude="deploy"' + (busy || isProtected ? " disabled" : "") + lockTitle + '>2. Deploy to UDE (--db-sync None)</button>' +
            '<button class="tb-btn" style="border-color:#cca700" data-ude="dbsync"' + (busy || isProtected ? " disabled" : "") + lockTitle + '>3. Full DB Sync</button>' +
            '<button class="tb-btn" style="border-color:#4ec9b0" data-ude="refresh_vt"' + (busy || isProtected ? " disabled" : "") + lockTitle + '>4. Refresh Virtual Table (CustCustomerV3Entity)</button>' +
          "</div>" +
          (lastUdeOp
            ? '<div style="margin-top:10px"><span class="badge ' + (lastUdeOp.ok ? "badge-ok" : "badge-fail") + '">' + esc(lastUdeOp.operation) + ": " + (lastUdeOp.ok ? "OK" : "FAILED") + " (" + ((lastUdeOp.durationMs || 0) / 1000).toFixed(1) + 's)</span>' +
              '<div class="code-scroll" style="max-height:240px;margin-top:6px">' + esc(lastUdeOp.output || lastUdeOp.error || "") + "</div></div>"
            : '<div style="margin-top:8px;color:#8b8b8b;font-size:11.5px">These cloud actions require explicit human confirmation and are never exposed as autonomous agent tools.</div>') +
        "</div></div>" +
      "</div>";

    editorEl.querySelectorAll("[data-run]").forEach((b) => b.addEventListener("click", () => triggerValidation(b.dataset.run)));
    editorEl.querySelectorAll("[data-fix-diag]").forEach((b) => b.addEventListener("click", () => {
      const d = lv.xpp?.diagnostics?.[Number(b.dataset.fixDiag)];
      if (d) sendToChat(`Fix this X++ ${d.severity} in ${d.element || d.file} (line ${d.line}, ${d.code}): ${d.message}`);
    }));
    editorEl.querySelectorAll("[data-ude]").forEach((b) => {
      b.addEventListener("click", async () => {
        const op = b.dataset.ude;
        const ok = window.confirm(`Confirm UDE operation "${op}" against your active .env.local Sandbox UDE?`);
        if (!ok) return;
        busy = true;
        setStatus(`F&O Studio · Running human-confirmed UDE operation: ${op}…`);
        renderBuildTab();
        try {
          lastUdeOp = await api("/api/ude-deploy", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ operation: op, confirm: true }),
          });
          setStatus(`F&O Studio · UDE operation ${op} succeeded`);
        } catch (err) {
          lastUdeOp = { ok: false, operation: op, error: err.message };
          setStatus(`F&O Studio · UDE operation ${op} failed`);
        } finally {
          busy = false;
          renderBuildTab();
        }
      });
    });
  }

  async function triggerValidation(target) {
    if (busy) return;
    busy = true;
    setStatus(target === "xpp" ? "F&O Studio · Running LabelC, xppc & xppbp -all…" : "F&O Studio · Running Power Platform hygiene & pack…");
    renderMainArea();
    try {
      await api("/api/validate", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ target }),
      });
      await loadAll(true);
      setStatus("F&O Studio · Validation finished (" + target + ")");
    } catch (err) {
      setStatus("F&O Studio · Validation error: " + err.message);
    } finally {
      busy = false;
      renderMainArea();
    }
  }

  /* Bind persistent shell controls */
  document.getElementById("doctor-pill")?.addEventListener("click", () => patchState({ tab: "cockpit" }));
  document.getElementById("env-pill")?.addEventListener("click", () => openEnvSwitcher());
  document.getElementById("btn-banner-switch-env")?.addEventListener("click", () => openEnvSwitcher());
  document.getElementById("btn-env-close")?.addEventListener("click", () => closeEnvSwitcher());
  document.getElementById("btn-env-refresh")?.addEventListener("click", () => refreshEnvironmentList());
  document.getElementById("env-search")?.addEventListener("input", () => renderEnvModal());
  document.getElementById("env-switcher-modal")?.addEventListener("click", (e) => {
    if (e.target.id === "env-switcher-modal") closeEnvSwitcher();
  });
  document.getElementById("btn-env-toast-close")?.addEventListener("click", () => {
    document.getElementById("env-toast")?.classList.add("hidden");
  });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") closeEnvSwitcher();
  });
  document.getElementById("btn-open-ref")?.addEventListener("click", () => patchState({ tab: "ref" }));
  document.getElementById("btn-open-skills")?.addEventListener("click", () => patchState({ tab: "skills" }));
  document.querySelectorAll(".act-btn[data-tab]").forEach((b) => {
    b.addEventListener("click", () => {
      if (b.dataset.tab === "power_platform" && b.dataset.ppJump && window.UdeStudioPP) {
        window.UdeStudioPP.setPpSubTab(b.dataset.ppJump);
        if (data?.state?.tab === "power_platform") {
          renderPowerPlatformTab();
          return;
        }
      }
      patchState({ tab: b.dataset.tab });
    });
  });
  document.getElementById("btn-toggle-side").addEventListener("click", () => {
    sidebarCollapsed = !sidebarCollapsed;
    syncContextualSidebar();
  });
  document.getElementById("btn-pp-refresh")?.addEventListener("click", () => loadAll(false, true));
  document.getElementById("btn-vm-model").addEventListener("click", () => patchState({ viewMode: "model" }));
  document.getElementById("btn-vm-classic").addEventListener("click", () => patchState({ viewMode: "classic" }));
  document.getElementById("btn-vm-project")?.addEventListener("click", () => patchState({ viewMode: "project" }));
  document.getElementById("btn-refresh").addEventListener("click", () => loadAll(false, true));
  let aotRenderTimer = null;
  aotFilterEl.addEventListener("input", (e) => {
    const val = e.target.value;
    data.state.aotFilter = val;
    const clean = val.trim().toLowerCase();
    clearTimeout(refFilterTimer);
    clearTimeout(aotRenderTimer);
    if (clean.length >= 2 && data.aot.env.D365_REF_METADATA) {
      refFilterTimer = setTimeout(async () => {
        try {
          const res = await api("/api/ref-search?q=" + encodeURIComponent(clean));
          refFilterHits = { query: clean, results: res.ok ? res.results : [] };
          renderAotSidebar();
        } catch {
          refFilterHits = { query: clean, results: [] };
          renderAotSidebar();
        }
      }, 240);
    } else {
      refFilterHits = null;
    }
    aotRenderTimer = setTimeout(() => renderAotSidebar(), 55);
  });

  const es = new EventSource("/events");
  es.addEventListener("update", () => loadAll(true).catch(() => {}));

  loadAll(false)
    .then(() => window.UdeStudioPP?.refreshDoctorBadge(api))
    .catch((err) => {
      editorEl.innerHTML = '<div style="padding:20px;color:#f14c4c">Failed to load Dynamics UDE Studio: ' + esc(err.message) + "</div>";
      setStatus("Dynamics UDE Studio · Error: " + err.message);
    });
})();
