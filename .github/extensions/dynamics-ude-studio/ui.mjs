export function renderStudioHtml() {
    return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Dynamics UDE Studio</title>
<style>
  /* Authentic VS Code Dark Modern + F&O Studio palette */
  :root {
    --vsc-bg: #1e1e1e;
    --vsc-side: #252526;
    --vsc-actbar: #181818;
    --vsc-header: #252526;
    --vsc-tab-bg: #1e1e1e;
    --vsc-tab-inactive: #2d2d2d;
    --vsc-border: #333333;
    --vsc-border-subtle: #2b2b2b;
    --vsc-hover: #2a2d2e;
    --vsc-sel-bg: #04395e;
    --vsc-sel-border: #007acc;
    --vsc-input-bg: #3c3c3c;
    --vsc-input-border: #4a4a4a;
    --vsc-text: #cccccc;
    --vsc-text-bright: #ffffff;
    --vsc-muted: #8b8b8b;
    --vsc-link: #3794ff;
    --vsc-blue: #007acc;
    --vsc-green: #4ec9b0;
    --vsc-ok: #73c991;
    --vsc-warn: #cca700;
    --vsc-err: #f14c4c;
    --vsc-purple: #c586c0;
    --mono: Consolas, "Cascadia Code", "Courier New", monospace;
    --sans: "Segoe UI", -apple-system, BlinkMacSystemFont, sans-serif;
  }

  * { box-sizing: border-box; scrollbar-width: thin; scrollbar-color: #464646 #1e1e1e; }
  ::-webkit-scrollbar { width: 10px; height: 10px; }
  ::-webkit-scrollbar-track { background: #1e1e1e; }
  ::-webkit-scrollbar-thumb { background: #424242; border: 2px solid #1e1e1e; border-radius: 6px; }
  ::-webkit-scrollbar-thumb:hover { background: #5c5c5c; }
  ::-webkit-scrollbar-corner { background: #1e1e1e; }
  html, body {
    margin: 0; padding: 0; width: 100%; height: 100%;
    background: var(--vsc-bg); color: var(--vsc-text);
    font-family: var(--sans); font-size: 12.5px; line-height: 1.4;
    overflow: hidden;
  }
  button, input, select { font-family: inherit; font-size: 12px; color: var(--vsc-text); }
  button:focus-visible, input:focus-visible, select:focus-visible {
    outline: 1px solid var(--vsc-blue); outline-offset: -1px;
  }

  .workbench { display: flex; flex-direction: column; width: 100%; height: 100%; overflow: hidden; }
  .wb-body { flex: 1; min-height: 0; width: 100%; display: flex; overflow: hidden; }

  /* Far-left VS Code Activity Bar */
  .actbar {
    width: 42px; flex-shrink: 0;
    background: var(--vsc-actbar);
    border-right: 1px solid var(--vsc-border);
    display: flex; flex-direction: column; align-items: center;
    padding: 4px 0; gap: 2px;
  }
  .act-btn {
    width: 42px; height: 38px;
    background: transparent; border: none; border-left: 2px solid transparent;
    color: var(--vsc-muted); cursor: pointer;
    display: grid; place-items: center; position: relative;
  }
  .act-btn:hover { color: var(--vsc-text-bright); }
  .act-btn[aria-selected="true"] {
    color: var(--vsc-text-bright);
    border-left-color: var(--vsc-blue);
  }
  .act-btn.pp-act[aria-selected="true"] {
    border-left-color: #4ec9b0;
    color: #4ec9b0;
  }
  .act-btn.pp-act .act-badge { background: #2c8f7a; }
  .act-sep {
    width: 26px; margin: 5px 0 2px; border-top: 1px solid #303030;
    padding-top: 3px; text-align: center;
    font-size: 8.5px; font-weight: 700; letter-spacing: 0.06em;
    color: #6f7680; user-select: none;
  }
  .act-sep.fno { color: #569cd6; }
  .act-sep.pp { color: #4ec9b0; }
  .act-btn svg { width: 18px; height: 18px; }
  .act-badge {
    position: absolute; right: 5px; bottom: 5px;
    background: var(--vsc-blue); color: #fff;
    font-size: 9px; font-weight: 700; line-height: 1;
    padding: 1.5px 4px; border-radius: 9px; min-width: 14px; text-align: center;
  }
  .act-spacer { flex: 1; }

  /* Left Application Explorer (AOT) Sidebar */
  .aot-side {
    width: clamp(220px, 22vw, 265px); min-width: 215px; max-width: 320px; flex-shrink: 0;
    background: var(--vsc-side);
    border-right: 1px solid var(--vsc-border);
    display: flex; flex-direction: column; min-height: 0; overflow: hidden;
  }
  .aot-side.hidden { display: none; }
  .side-titlebar {
    height: 32px; padding: 0 8px; gap: 4px; overflow: hidden; flex-shrink: 0;
    display: flex; align-items: center; justify-content: space-between;
    font-size: 11px; font-weight: 600; letter-spacing: 0.04em; text-transform: uppercase;
    color: #bbbbbb; border-bottom: 1px solid var(--vsc-border-subtle);
  }
  .side-titlebar > span {
    overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; flex: 1;
  }
  .side-tools { display: flex; gap: 1px; flex-shrink: 0; }
  .side-tools .icon-btn { height: 22px; min-width: 20px; padding: 0 4px; font-size: 11px; }
  .icon-btn {
    background: transparent; border: 1px solid transparent; border-radius: 4px;
    color: var(--vsc-text); cursor: pointer;
    height: 24px; min-width: 24px; padding: 0 6px;
    display: inline-flex; align-items: center; justify-content: center; gap: 4px;
    white-space: nowrap; flex-shrink: 0;
  }
  .icon-btn:hover { background: var(--vsc-hover); }
  .icon-btn[aria-pressed="true"], .icon-btn.active {
    background: rgba(0, 122, 204, 0.25); border-color: var(--vsc-blue); color: #fff;
  }
  .icon-btn svg { width: 15px; height: 15px; flex-shrink: 0; }
  .side-filter {
    padding: 6px 8px; border-bottom: 1px solid var(--vsc-border-subtle);
    display: flex; gap: 4px;
  }
  .vsc-input {
    width: 100%; background: var(--vsc-input-bg); border: 1px solid var(--vsc-input-border);
    border-radius: 2px; padding: 3px 7px; color: var(--vsc-text-bright); height: 24px;
  }
  .vsc-input::placeholder { color: #8c8c8c; }
  .vsc-tree { flex: 1; overflow-y: auto; padding: 4px 0 12px; user-select: none; }
  .tree-row {
    width: 100%; border: 1px solid transparent; background: transparent;
    color: var(--vsc-text); cursor: pointer; text-align: left;
    height: 22px; padding: 0 8px; font-size: 12.2px;
    display: flex; align-items: center; gap: 5px; white-space: nowrap;
    content-visibility: auto; contain-intrinsic-size: 22px;
  }
  .tree-row:hover { background: var(--vsc-hover); }
  .tree-row.selected {
    background: var(--vsc-sel-bg); border-color: var(--vsc-sel-border); color: var(--vsc-text-bright);
  }
  .tree-row .chev { width: 14px; text-align: center; color: var(--vsc-muted); font-size: 10px; flex-shrink: 0; }
  .tree-row .ico { width: 15px; height: 15px; display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0; }
  .tree-row .ico svg { width: 14px; height: 14px; }
  .tree-row .lbl { overflow: hidden; text-overflow: ellipsis; flex: 1; }
  .tree-row .meta { color: var(--vsc-muted); font-size: 11px; margin-left: auto; }

  /* Center-Right Editor / Designer Area (CSS Container Query root) */
  .editor-area {
    flex: 1; min-width: 0; min-height: 0;
    display: flex; flex-direction: column; background: var(--vsc-bg);
    container-type: inline-size; container-name: editor;
  }

  /* Authentic F&O Studio Tab Bar */
  .editor-tabbar {
    height: 34px; width: 100%; background: var(--vsc-side);
    border-bottom: 1px solid var(--vsc-border);
    display: flex; align-items: stretch; justify-content: space-between; gap: 6px;
    overflow: hidden; flex-shrink: 0;
  }
  .editor-tabs { display: flex; align-items: stretch; min-width: 0; flex: 1 1 0; overflow: hidden; }
  .ed-tab {
    display: inline-flex; align-items: center; gap: 6px;
    padding: 0 10px; background: var(--vsc-tab-bg);
    border-right: 1px solid var(--vsc-border);
    border-top: 1px solid var(--vsc-blue);
    color: var(--vsc-text-bright); font-size: 12px; font-weight: 400;
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis; min-width: 0; max-width: 100%;
  }
  .ed-tab svg { width: 14px; height: 14px; flex-shrink: 0; }
  .ed-tab span { overflow: hidden; text-overflow: ellipsis; min-width: 0; }
  .editor-toolbar {
    display: flex; align-items: center; gap: 4px; padding: 0 8px 0 2px;
    flex-shrink: 0; max-width: 60%; overflow-x: auto; scrollbar-width: none;
  }
  .editor-toolbar::-webkit-scrollbar { display: none; }
  .tb-btn {
    background: transparent; border: 1px solid transparent; border-radius: 3px;
    color: var(--vsc-text); cursor: pointer; height: 24px; padding: 0 6px;
    display: inline-flex; align-items: center; gap: 4px; font-size: 11.2px;
    text-decoration: none; white-space: nowrap;
  }
  .tb-btn:hover { background: var(--vsc-hover); color: #fff; }
  .tb-btn.active { background: rgba(0,122,204,0.28); border-color: var(--vsc-blue); color: #fff; }
  .tb-btn.primary { background: var(--vsc-blue); color: #fff; }
  .tb-btn.primary:hover { background: #118ad8; }
  .tb-btn svg { width: 14px; height: 14px; flex-shrink: 0; }

  /* Authentic F&O Studio Sub-header: CustGroup (Tables) [Foundation · read-only] */
  .element-subhead {
    height: 28px; padding: 0 10px;
    background: var(--vsc-bg);
    border-bottom: 1px solid var(--vsc-border);
    display: flex; align-items: center; gap: 8px; flex-shrink: 0; overflow: hidden;
  }
  .element-subhead .el-name { font-weight: 600; color: var(--vsc-text-bright); font-size: 12px; white-space: nowrap; flex-shrink: 0; }
  .element-subhead .el-badge {
    font-size: 10.8px; color: #b5b5b5; background: #2d2d2d; border: 1px solid #3c3c3c;
    border-radius: 3px; padding: 1px 6px; white-space: nowrap; flex-shrink: 0;
  }
  .element-subhead .el-path {
    margin-left: auto; font-family: var(--mono); font-size: 10.8px; color: var(--vsc-muted);
    overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0;
  }

  /* Authentic 2-pane Designer Split (Element Tree left + Properties Grid right) */
  .designer-wrap { flex: 1; min-height: 0; display: flex; flex-direction: column; overflow: hidden; }
  .designer-top { flex: 1; min-height: 180px; display: flex; overflow: hidden; }
  .struct-pane {
    width: 44%; min-width: 210px;
    border-right: 1px solid var(--vsc-border);
    background: var(--vsc-bg);
    overflow-y: auto; padding: 4px 0;
  }
  .prop-pane {
    flex: 1; min-width: 260px;
    background: var(--vsc-bg);
    display: flex; flex-direction: column; min-height: 0;
  }
  .prop-head {
    padding: 6px 10px 4px; font-weight: 600; color: var(--vsc-text-bright);
    font-size: 12.2px; border-bottom: 1px solid var(--vsc-border-subtle);
  }
  .prop-filter-bar {
    padding: 5px 10px; display: flex; gap: 6px; align-items: center;
    border-bottom: 1px solid var(--vsc-border);
  }
  .prop-list { flex: 1; overflow-y: auto; }
  .prop-cat {
    padding: 4px 10px; font-weight: 600; color: var(--vsc-text-bright);
    background: #252526; border-bottom: 1px solid var(--vsc-border-subtle);
    font-size: 11.8px;
  }
  .prop-row {
    display: grid; grid-template-columns: 44% 56%;
    border-bottom: 1px solid #262626;
    padding: 3px 10px; font-size: 12px; align-items: start;
  }
  .prop-row:hover { background: var(--vsc-hover); }
  .prop-key {
    color: #9e9e9e; padding-right: 8px;
    display: flex; align-items: center; gap: 5px; word-break: break-word;
  }
  .prop-key.modified { color: var(--vsc-text-bright); font-weight: 600; }
  .mod-dot {
    width: 5px; height: 5px; border-radius: 50%; background: var(--vsc-link);
    flex-shrink: 0;
  }
  .mod-spacer { width: 5px; flex-shrink: 0; }
  .prop-val { color: var(--vsc-text); word-break: break-word; }
  .prop-label-tok { color: var(--vsc-link); cursor: pointer; text-decoration: none; }
  .prop-label-tok:hover { text-decoration: underline; }
  .prop-label-res { display: block; color: var(--vsc-muted); font-style: italic; font-size: 11.2px; }

  /* Bottom Live F&O Form Preview (WHITE / LIGHT THEME just like real F&O Studio!) */
  .preview-pane {
    height: 46%; min-height: 200px;
    border-top: 2px solid var(--vsc-border);
    display: flex; flex-direction: column; overflow: hidden;
  }
  .preview-pane.fno-light { background: #ffffff; color: #201f1e; }
  .preview-pane.code-dark { background: #1e1e1e; color: #d4d4d4; }
  .fno-actionpane {
    background: #f3f2f1; border-bottom: 1px solid #e1dfdd;
    padding: 5px 14px; display: flex; align-items: center; gap: 16px;
    font-size: 12px; color: #323130; flex-shrink: 0;
  }
  .fno-actionpane .ap-active { font-weight: 600; border-bottom: 2px solid #0078d4; padding-bottom: 2px; color: #0078d4; }
  .fno-canvas { flex: 1; overflow-y: auto; padding: 12px 18px 18px; }
  .fno-form-title { font-size: 20px; font-weight: 600; color: #201f1e; margin: 0 0 10px; }
  .fno-fasttab {
    border: 1px solid #edebe9; border-radius: 2px; margin-bottom: 10px; background: #fff;
  }
  .fno-fasttab-head {
    background: #faf9f8; border-bottom: 1px solid #edebe9;
    padding: 6px 12px; font-weight: 600; font-size: 12.5px; color: #323130;
    display: flex; justify-content: space-between; align-items: center; gap: 12px; flex-wrap: wrap;
  }
  .fno-fasttab-body {
    padding: 10px 14px; display: grid;
    grid-template-columns: repeat(auto-fill, minmax(220px, 1fr)); gap: 12px;
  }
  .fno-group-title {
    font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.04em;
    color: #605e5c; margin-bottom: 6px; grid-column: 1 / -1;
  }
  .fno-field {
    padding: 6px 8px; border: 1px solid transparent; border-radius: 2px; cursor: pointer;
  }
  .fno-field:hover { background: #f3f9fd; border-color: #c7e0f4; }
  .fno-field.selected { background: #eff6fc; border-color: #0078d4; }
  .fno-field.custom { border-left: 3px solid #0078d4; }
  .fno-field label { display: block; font-size: 11.5px; color: #605e5c; margin-bottom: 3px; cursor: pointer; }
  .fno-field .fno-ctrl {
    width: 100%; height: 26px; border: 1px solid #8a8886; border-radius: 2px;
    background: #ffffff; color: #201f1e; padding: 2px 7px; font-size: 12px;
    display: flex; align-items: center; justify-content: space-between;
  }
  .fno-field .fno-chk {
    display: inline-flex; align-items: center; gap: 7px; font-size: 12px; color: #201f1e; margin-top: 2px;
  }
  .fno-tag {
    font-size: 10px; font-weight: 600; color: #0078d4; background: #deecf9;
    padding: 1px 5px; border-radius: 2px; margin-left: 5px;
  }

  /* Dark+ Code / XML / Output pane */
  .code-scroll {
    flex: 1; overflow: auto; padding: 10px 14px;
    font-family: var(--mono); font-size: 12px; line-height: 1.5; white-space: pre;
    background: #1e1e1e; color: #d4d4d4;
  }
  .xpp-editor-bar {
    background: #252526; border-bottom: 1px solid var(--vsc-border);
    padding: 4px 10px; display: flex; align-items: center; justify-content: space-between; gap: 8px;
    font-size: 11.5px; color: #cccccc;
  }
  .xpp-textarea {
    flex: 1; width: 100%; border: none; resize: none; padding: 10px 14px;
    background: #1e1e1e; color: #d4d4d4; font-family: var(--mono); font-size: 12px; line-height: 1.5;
  }
  .erd-wrap {
    flex: 1; overflow: auto; background: #1e1e1e; padding: 10px 14px;
    display: flex; align-items: flex-start; justify-content: center;
  }
  .erd-wrap svg { max-width: 100%; height: auto; }
  .code-line { display: flex; align-items: flex-start; line-height: 1.5; }
  .code-line:hover { background: rgba(255,255,255,0.035); }
  .bp-gutter {
    width: 44px; flex-shrink: 0; text-align: right; padding-right: 10px;
    color: #6e7681; cursor: pointer; user-select: none;
    display: inline-flex; align-items: center; justify-content: flex-end; gap: 4px;
  }
  .bp-gutter:hover { color: #cccccc; }
  .bp-dot {
    width: 8px; height: 8px; border-radius: 50%; background: #e51400; display: inline-block;
  }
  .bp-dot.pending { background: transparent; border: 1.5px solid #e51400; }
  .code-text { flex: 1; white-space: pre; }
  .kw { color: #569cd6; }
  .ty { color: #4ec9b0; }
  .str { color: #ce9178; }
  .cmt { color: #6a9955; }
  .attr { color: #dcdcaa; }

  /* Full-view secondary tabs (Ref, Labels, Power Platform, Build) in native VS Code style */
  .panel-scroll {
    flex: 1; min-height: 0; overflow-y: auto; overflow-x: hidden;
    padding: 12px 14px; contain: layout style;
  }
  .panel-fill {
    flex: 1; min-height: 0; overflow: hidden;
    padding: 12px 14px; display: flex; flex-direction: column;
  }
  .card-fill {
    flex: 1; min-height: 0; margin-bottom: 0 !important;
    display: flex; flex-direction: column;
  }
  .card-body-fill {
    flex: 1; min-height: 0; display: flex; flex-direction: column; overflow: hidden;
  }
  .grid-master-fill {
    flex: 1; min-height: 220px; overflow: hidden;
    display: grid; grid-template-columns: minmax(220px, 290px) minmax(0, 1fr); gap: 12px;
  }
  .grid-master-fill > * { min-width: 0; min-height: 0; display: flex; flex-direction: column; overflow: hidden; }
  .master-list-scroll {
    flex: 1; min-height: 0; overflow-y: auto; overflow-x: hidden;
    border: 1px solid #3c3c3c; background: #1e1e1e; border-radius: 3px;
  }
  .master-detail-scroll {
    flex: 1; min-height: 0; overflow-y: auto; overflow-x: hidden;
    padding-right: 4px;
  }
  table.list-tbl { width: 100%; table-layout: fixed; border-collapse: collapse; font-size: 12px; }
  table.list-tbl th, table.list-tbl td {
    text-align: left; padding: 6px 8px; border-bottom: 1px solid var(--vsc-border-subtle);
    vertical-align: middle; overflow: hidden;
  }
  table.list-tbl th { color: #9e9e9e; font-weight: 600; background: #252526; font-size: 11.2px; position: sticky; top: 0; z-index: 1; }
  table.list-tbl tr:hover td { background: var(--vsc-hover); }
  table.list-tbl tr.selected td { background: var(--vsc-sel-bg); }
  .list-title { display: block; font-weight: 600; color: #ffffff; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .list-sub { display: block; font-family: var(--mono); font-size: 10.8px; color: #9cdcfe; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; margin-top: 1px; }
  .vsc-section {
    border: 1px solid var(--vsc-border); background: var(--vsc-side);
    margin-bottom: 12px; min-width: 0;
  }
  .vsc-sec-head {
    padding: 6px 10px; background: #2d2d2d; border-bottom: 1px solid var(--vsc-border);
    display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;
    font-weight: 600; color: var(--vsc-text-bright); font-size: 12px;
  }
  .vsc-sec-body { padding: 10px; min-width: 0; }
  .tbl-wrap { width: 100%; max-width: 100%; overflow-x: auto; }
  table.vsc-tbl { width: 100%; border-collapse: collapse; font-size: 12px; }
  table.vsc-tbl tbody tr { content-visibility: auto; contain-intrinsic-size: 28px; }
  table.vsc-tbl th, table.vsc-tbl td {
    text-align: left; padding: 5px 8px; border-bottom: 1px solid var(--vsc-border-subtle);
    vertical-align: top;
  }

  /* Container-Query Responsive Grids & Dynamic Viewport Scroll Heights */
  .grid-2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; }
  .grid-3 { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 10px; }
  .grid-master { display: grid; grid-template-columns: minmax(210px, 275px) minmax(0, 1fr); gap: 12px; }
  .form-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 8px; align-items: end; }
  .grid-2 > *, .grid-3 > *, .grid-master > *, .form-grid > * { min-width: 0; }
  .fill-scroll { max-height: clamp(260px, 56vh, 760px); overflow: auto; }
  .split-code { max-height: clamp(240px, 48vh, 660px); overflow: auto; }
  .skill-split-pane { height: clamp(280px, 52vh, 700px); }

  @container editor (max-width: 880px) {
    .grid-3 { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  }
  @container editor (max-width: 720px) {
    .grid-2 { grid-template-columns: minmax(0, 1fr); }
    .grid-master { grid-template-columns: minmax(0, 1fr); }
    .panel-fill { overflow-y: auto; }
    .card-body-fill { overflow: visible; }
    .grid-master-fill { grid-template-columns: minmax(0, 1fr); overflow: visible; }
    .master-list-scroll { max-height: 240px; }
    .master-detail-scroll { overflow: visible; }
  }
  @container editor (max-width: 600px) {
    .grid-3 { grid-template-columns: minmax(0, 1fr); }
    .designer-top { flex-direction: column; }
    .struct-pane { width: 100%; min-width: 0; max-height: 44%; border-right: none; border-bottom: 1px solid var(--vsc-border); }
    .prop-pane { min-width: 0; }
  }
  table.vsc-tbl th { color: #9e9e9e; font-weight: 600; background: #252526; font-size: 11.2px; }
  table.vsc-tbl tr:hover td { background: var(--vsc-hover); }
  code { font-family: var(--mono); font-size: 11.5px; color: #9cdcfe; }
  .badge {
    display: inline-block; font-size: 10.5px; font-weight: 600; padding: 1px 6px; border-radius: 2px;
    background: #333333; color: #d4d4d4;
  }
  .badge-ok { background: rgba(115,201,145,0.18); color: var(--vsc-ok); }
  .badge-fail { background: rgba(241,76,76,0.2); color: var(--vsc-err); }
  .badge-blue { background: rgba(55,148,255,0.2); color: var(--vsc-link); }
  .badge-teal { background: rgba(78,201,176,0.18); color: var(--vsc-green); }
  .badge-purple { background: rgba(197,134,192,0.18); color: var(--vsc-purple); }
  .badge-warn { background: rgba(204,167,0,0.2); color: var(--vsc-warn); }

  /* Contextual Power Platform Explorer Sidebar & Polished Studio Cards */
  .pp-side {
    width: clamp(220px, 22vw, 265px); min-width: 215px; max-width: 320px; flex-shrink: 0;
    background: var(--vsc-side);
    border-right: 1px solid var(--vsc-border);
    display: flex; flex-direction: column; min-height: 0; overflow: hidden;
  }
  .pp-side.hidden { display: none; }
  .pp-sec-label {
    padding: 9px 10px 4px; font-size: 10px; font-weight: 700;
    letter-spacing: 0.06em; text-transform: uppercase; color: #8c8c8c;
  }
  .pp-nav-row {
    width: 100%; border: 1px solid transparent; border-left: 2px solid transparent;
    background: transparent; color: var(--vsc-text); cursor: pointer; text-align: left;
    height: 26px; padding: 0 10px; font-size: 12.2px;
    display: flex; align-items: center; gap: 7px; white-space: nowrap;
    content-visibility: auto; contain-intrinsic-size: 26px;
  }
  .pp-nav-row:hover { background: var(--vsc-hover); color: #fff; }
  .pp-nav-row.active {
    background: rgba(78, 201, 176, 0.14);
    border-left-color: #4ec9b0;
    color: #ffffff; font-weight: 600;
  }
  .pp-nav-row .pp-ico { width: 15px; height: 15px; display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0; }
  .pp-nav-row .pp-ico svg { width: 14px; height: 14px; }
  .pp-nav-row .pp-lbl { flex: 1; overflow: hidden; text-overflow: ellipsis; }
  .pp-nav-row .pp-cnt { font-size: 10.5px; color: #8b8b8b; }
  .pp-ed-tab { border-top-color: #4ec9b0 !important; }
  .pp-kpi-grid {
    display: grid; grid-template-columns: repeat(auto-fit, minmax(125px, 1fr));
    gap: 8px; margin-bottom: 12px;
  }
  .pp-kpi {
    background: #252526; border: 1px solid #333333; border-left: 3px solid #4ec9b0;
    border-radius: 4px; padding: 8px 10px;
  }
  .pp-kpi.purple { border-left-color: #c586c0; }
  .pp-kpi.blue { border-left-color: #3794ff; }
  .pp-kpi.gold { border-left-color: #cca700; }
  .pp-kpi .k-val { font-size: 17px; font-weight: 700; color: #ffffff; line-height: 1.2; }
  .pp-kpi .k-lbl { font-size: 10.5px; color: #9e9e9e; margin-top: 2px; text-transform: uppercase; letter-spacing: 0.03em; }
  .pp-card {
    border: 1px solid #333333; border-radius: 5px; background: #252526;
    margin-bottom: 12px; overflow: hidden; min-width: 0;
  }
  .pp-card-head {
    padding: 8px 12px; background: #2b2b2d; border-bottom: 1px solid #333333;
    display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;
    font-weight: 600; color: #ffffff; font-size: 12.2px;
  }
  .pp-card-body { padding: 12px; min-width: 0; }
  .pp-hero-sub { font-size: 11.5px; color: #9e9e9e; margin-bottom: 10px; }

  /* Morning Doctor Visual Dashboard & VS Code Native Git Graph (Full-Height Responsive Flex) */
  .cockpit-shell {
    flex: 1; min-height: 0; display: flex; flex-direction: column;
    padding: 12px 14px; gap: 10px; overflow: hidden;
  }
  .doc-hero {
    flex-shrink: 0;
    display: flex; flex-direction: column; gap: 10px;
    padding: 12px 16px; border-radius: 6px;
    background: linear-gradient(135deg, #23272e 0%, #1e2329 100%);
    border: 1px solid #343a44;
    min-width: 0;
  }
  .doc-hero-top {
    display: flex; align-items: center; gap: 16px;
    min-width: 0; width: 100%;
  }
  .doc-hero-status {
    flex: 1 1 280px; min-width: 0;
    display: flex; flex-direction: column; gap: 6px;
  }
  .doc-hero-title-row {
    display: flex; align-items: center; gap: 8px; flex-wrap: wrap;
    line-height: 1.3;
  }
  .doc-hero-title {
    font-size: 15px; font-weight: 700; color: #ffffff;
    letter-spacing: -0.01em;
  }
  .doc-hero-meta {
    display: flex; align-items: center; gap: 6px 10px; flex-wrap: wrap;
    font-size: 12px; color: #9e9e9e;
  }
  .doc-hero-pill {
    display: inline-flex; align-items: center; gap: 5px;
    white-space: nowrap;
    padding: 2px 8px; border-radius: 4px;
    background: rgba(255, 255, 255, 0.04);
    border: 1px solid #30363f;
    color: #b4b4b4;
  }
  .doc-hero-pill code { color: #9cdcfe; font-size: 11.5px; }
  .doc-hero-outgoing {
    color: #75beff;
    border-color: rgba(117, 190, 255, 0.28);
    background: rgba(55, 148, 255, 0.1);
  }
  .doc-hero-toast {
    display: inline-flex; align-items: center; gap: 6px; align-self: flex-start;
    max-width: 100%;
    padding: 3px 9px; border-radius: 4px;
    background: rgba(115, 201, 145, 0.12);
    border: 1px solid rgba(115, 201, 145, 0.3);
    color: #73c991; font-size: 11.5px; font-weight: 500;
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
  }
  .doc-hero-actions {
    display: flex; align-items: center; flex-wrap: wrap; gap: 8px;
    width: 100%; min-width: 0;
    padding-top: 10px;
    border-top: 1px solid rgba(255, 255, 255, 0.08);
  }
  .doc-hero-actions .tb-btn {
    height: 26px; padding: 0 10px; font-size: 11.5px; font-weight: 500;
    background: rgba(255, 255, 255, 0.05);
    border: 1px solid #3c424d;
    color: #e2e2e2;
  }
  .doc-hero-actions .tb-btn:hover {
    background: rgba(255, 255, 255, 0.11);
    border-color: #525b6a;
    color: #ffffff;
  }
  .doc-hero-actions .tb-btn.primary {
    background: var(--vsc-blue);
    border-color: #1f8ad2;
    color: #ffffff;
  }
  .doc-hero-actions .tb-btn.primary:hover {
    background: #118ad8;
    border-color: #3794ff;
  }
  .doc-grid {
    flex-shrink: 0;
    display: grid; grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 8px;
  }
  @media (min-width: 1380px) {
    .doc-grid { grid-template-columns: repeat(6, minmax(0, 1fr)); }
  }
  @media (max-width: 780px) {
    .doc-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  }
  @media (max-height: 680px) {
    .cockpit-shell { overflow-y: auto; }
    .cockpit-lower { min-height: 320px; }
  }
  .cockpit-lower {
    flex: 1; min-height: 200px;
    display: grid; grid-template-columns: minmax(0, 1.65fr) minmax(260px, 1fr);
    gap: 12px; overflow: hidden;
  }
  @media (max-width: 760px) {
    .cockpit-lower { grid-template-columns: 1fr; overflow-y: auto; }
  }
  .cockpit-pane {
    height: 100%; min-height: 0; margin-bottom: 0 !important;
    display: flex; flex-direction: column;
  }
  .cockpit-pane-scroll {
    flex: 1; min-height: 0; overflow-y: auto;
  }
  .doc-card {
    background: #252526; border: 1px solid #333333; border-radius: 5px;
    border-top: 2px solid #73c991; padding: 9px 11px;
    display: flex; flex-direction: column; gap: 4px;
    transition: border-color 0.15s ease, background 0.15s ease;
  }
  .doc-card:hover { background: #2a2d2e; }
  .doc-card.warn { border-top-color: #cca700; }
  .doc-card.fail { border-top-color: #f14c4c; }
  .doc-card-top { display: flex; align-items: center; justify-content: space-between; gap: 6px; }
  .doc-card-title { display: flex; align-items: center; gap: 6px; font-weight: 600; color: #ffffff; font-size: 12px; min-width: 0; }
  .doc-card-title span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .doc-dot { width: 7px; height: 7px; border-radius: 50%; flex-shrink: 0; }
  .doc-card-detail { font-size: 11.2px; color: #b4b4b4; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .doc-card-foot { display: flex; align-items: center; justify-content: space-between; gap: 6px; margin-top: auto; padding-top: 3px; }

  .gg-wrap { background: #1e1e1e; font-size: 12px; user-select: none; }
  .gg-outgoing-bar {
    position: sticky; top: 0; z-index: 2;
    display: flex; align-items: center; gap: 8px; padding: 5px 10px;
    background: #1d2838; border-bottom: 1px solid #2b3a50;
    color: #9cdcfe; font-size: 11.5px;
  }
  .gg-row {
    display: flex; align-items: center; height: 24px; padding-right: 10px;
    cursor: pointer; border-bottom: 1px solid transparent;
    content-visibility: auto; contain-intrinsic-size: 24px;
  }
  .gg-row:hover { background: #2a2d2e; }
  .gg-row.selected { background: #04395e; }
  .gg-load-more {
    width: 100%; padding: 7px 12px; background: #252526; border: none; border-top: 1px solid #333333;
    color: #3794ff; font-size: 11.5px; font-weight: 600; cursor: pointer; text-align: center;
  }
  .gg-load-more:hover { background: #2a2d2e; color: #75beff; }
  .gg-svg-col { flex-shrink: 0; display: flex; align-items: center; }
  .gg-main {
    flex: 1; min-width: 0; display: flex; align-items: center; gap: 8px;
    padding-left: 4px; overflow: hidden;
  }
  .gg-msg { color: #e2e2e2; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .gg-row.is-head .gg-msg { font-weight: 600; color: #ffffff; }
  .gg-author { color: #7f848e; font-size: 11px; white-space: nowrap; flex-shrink: 0; }
  .gg-refs { display: flex; align-items: center; gap: 4px; margin-left: auto; flex-shrink: 0; }
  .gg-pill {
    display: inline-flex; align-items: center; gap: 3px;
    font-size: 10.5px; font-weight: 600; padding: 1px 7px; border-radius: 10px;
    white-space: nowrap;
  }
  .gg-pill.head { background: #1f6feb; color: #ffffff; border: 1px solid #58a6ff; }
  .gg-pill.remote { background: #6f42c1; color: #ffffff; border: 1px solid #b180d7; }
  .gg-pill.branch { background: #2d4f4a; color: #4ec9b0; border: 1px solid #4ec9b0; }
  .gg-pill.tag { background: #4a3f1f; color: #cca700; border: 1px solid #cca700; }
  .gg-detail {
    background: #252526; border-top: 1px solid #333333; border-bottom: 1px solid #333333;
    padding: 8px 14px; font-size: 11.5px;
  }

  /* Authentic VS Code Blue Status Bar */
  .vsc-statusbar {
    height: 22px; padding: 0 10px; flex-shrink: 0;
    background: #007acc; color: #ffffff; overflow: hidden;
    font-size: 11.5px; display: flex; align-items: center; justify-content: space-between; gap: 12px;
  }
  .vsc-statusbar .sb-group { display: flex; align-items: center; gap: 8px; min-width: 0; overflow: hidden; }
  #status-left, #status-right { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  button:disabled { opacity: 0.45; cursor: not-allowed !important; }

  /* Environment Switcher Status Pill & Read-Only Safety Lock Banner */
  .env-pill {
    height: 18px; padding: 0 7px; font-size: 11px; border: 1px solid rgba(255,255,255,0.22);
    border-radius: 3px; background: rgba(255,255,255,0.14); color: #ffffff;
    max-width: 310px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
  }
  .env-pill:hover { background: rgba(255,255,255,0.26); color: #ffffff; }
  .env-pill.protected {
    background: #9e2a2b; border-color: #f4a261; color: #fff4e6; font-weight: 600;
  }
  .env-pill.protected:hover { background: #b53233; color: #ffffff; }
  .readonly-banner {
    flex-shrink: 0; display: flex; align-items: center; justify-content: space-between; gap: 10px;
    padding: 4px 12px; font-size: 11.8px;
    background: linear-gradient(90deg, #3c1c1c 0%, #3a2a14 100%);
    border-bottom: 1px solid #a84832; color: #ffe0bd;
  }
  .readonly-banner.hidden { display: none; }
  .readonly-banner .ro-msg { display: flex; align-items: center; gap: 8px; min-width: 0; overflow: hidden; }
  .readonly-banner .ro-msg span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }

  /* Environment Switcher Modal (VS Code Dark Modern) */
  .env-modal-backdrop {
    position: fixed; inset: 0; z-index: 1200;
    background: rgba(0, 0, 0, 0.58);
    display: flex; align-items: center; justify-content: center; padding: 18px;
  }
  .env-modal-backdrop.hidden { display: none; }
  .env-modal {
    width: min(680px, 94vw); max-height: min(560px, 86vh);
    background: #252526; border: 1px solid #454545; border-radius: 6px;
    box-shadow: 0 14px 40px rgba(0, 0, 0, 0.65);
    display: flex; flex-direction: column; overflow: hidden;
  }
  .env-modal-head {
    padding: 10px 14px; background: #2d2d30; border-bottom: 1px solid #3c3c3c;
    display: flex; align-items: center; justify-content: space-between; gap: 8px;
  }
  .env-modal-title { font-weight: 600; color: #ffffff; font-size: 13px; display: flex; align-items: center; gap: 7px; }
  .env-modal-sub {
    padding: 8px 14px; background: #1f1f21; border-bottom: 1px solid #333333;
    font-size: 11.5px; color: #b5b5b5; display: flex; flex-wrap: wrap; gap: 8px 14px; align-items: center;
  }
  .env-modal-bar {
    padding: 8px 14px; border-bottom: 1px solid #333333; display: flex; gap: 8px; align-items: center;
  }
  .env-modal-list {
    flex: 1; min-height: 160px; overflow-y: auto; padding: 8px 14px 12px;
    display: flex; flex-direction: column; gap: 6px;
  }
  .env-row {
    display: flex; align-items: center; justify-content: space-between; gap: 12px;
    padding: 9px 11px; border: 1px solid #333333; border-left: 3px solid #3c3c3c;
    border-radius: 4px; background: #1e1e1e;
  }
  .env-row:hover { background: #2a2d2e; border-color: #464646; }
  .env-row.active { border-left-color: #4ec9b0; background: #1b2827; }
  .env-row.protected { border-left-color: #f14c4c; }
  .env-row.protected.base-lock { border-left-color: #cca700; }
  .env-row-main { min-width: 0; flex: 1; }
  .env-row-top { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
  .env-row-name { font-weight: 600; color: #ffffff; font-size: 12.5px; }
  .env-row-meta {
    margin-top: 3px; font-size: 11px; color: #9e9e9e;
    display: flex; align-items: center; gap: 8px; flex-wrap: wrap;
  }
  .env-row-actions { flex-shrink: 0; display: flex; align-items: center; gap: 6px; }

  /* Floating Toast for dv-connect Sync Hint */
  .env-toast {
    position: fixed; right: 14px; bottom: 30px; z-index: 1300;
    max-width: min(460px, 90vw); padding: 9px 12px;
    background: #252526; border: 1px solid #007acc; border-left: 3px solid #4ec9b0;
    border-radius: 4px; box-shadow: 0 8px 24px rgba(0, 0, 0, 0.55);
    color: #e2e2e2; font-size: 11.8px; display: flex; align-items: flex-start; gap: 10px;
  }
  .env-toast.hidden { display: none; }
</style>
</head>
<body>
<div class="workbench">
  <div id="readonly-banner" class="readonly-banner hidden" role="alert">
    <div class="ro-msg">
      <span class="badge badge-fail" style="flex-shrink:0">🔒 READ-ONLY SAFETY LOCK</span>
      <span id="readonly-banner-text">Protected environment — writes and deployments are blocked.</span>
    </div>
    <button id="btn-banner-switch-env" class="tb-btn" style="border-color:#f4a261;color:#ffe0bd;height:20px;font-size:11px">Switch Environment</button>
  </div>
  <div class="wb-body">
    <!-- Far-Left Balanced Activity Bar: 3 Shared UDE · 3 F&O (Blue) · 3 Power Platform (Teal) -->
    <nav class="actbar" role="tablist" aria-label="Dynamics UDE Studio views">
      <div class="act-sep" style="border-top:none;margin-top:0;padding-top:1px">UDE</div>
      <button class="act-btn" role="tab" data-tab="cockpit" aria-selected="false" title="Workflow Cockpit · Morning Doctor &amp; Git Graph">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M8 1.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13zm0 1.2a5.3 5.3 0 1 1 0 10.6A5.3 5.3 0 0 1 8 2.7zm2.9 2.4L7.2 7.2 5.1 10.9l3.7-2.1 2.1-3.7z"/></svg>
      </button>
      <button class="act-btn" role="tab" data-tab="data" aria-selected="false" title="Unified Live Data Browser (F&amp;O OData + Dataverse)">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M2 2h12v12H2V2zm1.3 3v2h3.7V5H3.3zm4.8 0v2h4.6V5H8.1zM3.3 8v2h3.7V8H3.3zm4.8 0v2h4.6V8H8.1zm-4.8 3v1.7h3.7V11H3.3zm4.8 0v1.7h4.6V11H8.1z"/></svg>
      </button>
      <button class="act-btn" role="tab" data-tab="build" aria-selected="false" title="Build, Quality Gates &amp; UDE Deploy">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M13.4 4.3L6.5 11.2 2.6 7.3 4 5.9l2.5 2.5 5.5-5.5 1.4 1.4z"/></svg>
      </button>

      <div class="act-sep fno">F&amp;O</div>
      <button class="act-btn" role="tab" data-tab="aot" aria-selected="true" title="F&amp;O Application Explorer (AOT &amp; Reference Metadata)">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M1.5 2h5l1 1.5h7v10h-13V2zm1 1v9.5h11v-8H7l-1-1.5H2.5z"/></svg>
        <span class="act-badge" id="cnt-aot">0</span>
      </button>
      <button class="act-btn" role="tab" data-tab="labels" aria-selected="false" title="F&amp;O Label Explorer &amp; Editor">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M2 2h5.6l6.4 6.4-5.6 5.6L2 7.6V2zm3 2.5a1 1 0 1 0 0 2 1 1 0 0 0 0-2z"/></svg>
        <span class="act-badge" id="cnt-labels">0</span>
      </button>
      <button class="act-btn" role="tab" data-tab="debug" aria-selected="false" title="X++ UDE Remote Debugger (DAP)">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M8 2a2.5 2.5 0 0 1 2.4 1.8h1.8v1.2h-1.5v1.3h2.1v1.2h-2.1v1.3h1.5V10h-1.8A3 3 0 0 1 5.6 10H3.8V8.8h1.5V7.5H3.2V6.3h2.1V5H3.8V3.8h1.8A2.5 2.5 0 0 1 8 2zm-1.4 3v4a1.4 1.4 0 1 0 2.8 0V5H6.6z"/></svg>
        <span class="act-badge" id="cnt-bp" style="display:none;background:#e51400">0</span>
      </button>

      <div class="act-sep pp">PP</div>
      <button class="act-btn pp-act" role="tab" data-tab="power_platform" data-pp-group="design" data-pp-jump="designer" aria-selected="false" title="Power Platform Solutions, MDA Designer &amp; Metadata Browser">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M8 1.5L14.5 5v6L8 14.5 1.5 11V5L8 1.5zm0 1.3L2.8 5.6 8 8.4l5.2-2.8L8 2.8zm-4.5 4v3.4L7.4 13V9.6L3.5 6.8zm9 0L8.6 9.6V13l3.9-2.8V6.8z"/></svg>
        <span class="act-badge" id="cnt-pp">0</span>
      </button>
      <button class="act-btn pp-act" role="tab" data-tab="power_platform" data-pp-group="query" data-pp-jump="query" aria-selected="false" title="Dataverse FetchXML, SQL 4 CDS, Request Studio &amp; Codegen">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M2 3h12v1.6H2V3zm0 4h8v1.6H2V7zm0 4h5v1.6H2V11zm9.2-2.2l3.3 2.7-3.3 2.7V8.8z"/></svg>
      </button>
      <button class="act-btn pp-act" role="tab" data-tab="power_platform" data-pp-group="ops" data-pp-jump="explorer" aria-selected="false" title="Power Platform Live Explorer, Traces, Layers, EnvVars &amp; Security">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M8 1.5L13.5 3.8v4.1c0 3.4-2.3 5.8-5.5 6.8-3.2-1-5.5-3.4-5.5-6.8V3.8L8 1.5zm0 1.4L3.8 4.7v3.2c0 2.6 1.7 4.5 4.2 5.4 2.5-.9 4.2-2.8 4.2-5.4V4.7L8 2.9z"/></svg>
      </button>

      <div class="act-spacer"></div>
      <button class="act-btn" id="btn-toggle-side" title="Toggle Explorer Sidebar">
        <svg viewBox="0 0 16 16" fill="currentColor"><path d="M2 2h12v12H2V2zm1 1v10h3V3H3zm4 0v10h6V3H7z"/></svg>
      </button>
    </nav>

    <!-- Collapsible Application Explorer (AOT) Sidebar -->
    <aside class="aot-side" id="aot-sidebar" aria-label="Application Explorer">
      <div class="side-titlebar">
        <span>Application Explorer</span>
        <div class="side-tools">
          <button class="icon-btn" id="btn-vm-model" title="Model View (by X++ Package/Model)" aria-pressed="true">M</button>
          <button class="icon-btn" id="btn-vm-classic" title="Classic View (by Element Category)" aria-pressed="false">C</button>
          <button class="icon-btn" id="btn-vm-project" title="Project / Story View (by Story ID &amp; Active Branch)" aria-pressed="false">P</button>
          <button class="icon-btn" id="btn-open-ref" title="Bounded Reference Metadata Query (Get-XppMetadataView.ps1)"><svg viewBox="0 0 16 16" fill="currentColor" style="width:13px;height:13px"><path d="M11.7 10.3l3.6 3.6-1.4 1.4-3.6-3.6a5.5 5.5 0 1 1 1.4-1.4zM6.5 10.5a4 4 0 1 0 0-8 4 4 0 0 0 0 8z"/></svg></button>
          <button class="icon-btn" id="btn-open-skills" title="ERP Business Skills (AxSkills) &amp; AI Descriptions"><svg viewBox="0 0 16 16" fill="#4ec9b0" style="width:13px;height:13px"><path d="M8 1l1.8 4.4L14.5 7l-4.7 1.6L8 13l-1.8-4.4L1.5 7l4.7-1.6L8 1z"/></svg></button>
          <button class="icon-btn" id="btn-refresh" title="Refresh Metadata">↻</button>
        </div>
      </div>
      <div class="side-filter">
        <input class="vsc-input" id="aot-filter" type="search" placeholder="Filter Application Explorer…" aria-label="Filter Application Explorer" />
      </div>
      <div class="vsc-tree" id="aot-tree"></div>
    </aside>

    <!-- Contextual Power Platform Explorer Sidebar (replaces F&O AOT when on Power Platform tab) -->
    <aside class="pp-side hidden" id="pp-sidebar" aria-label="Power Platform Explorer">
      <div class="side-titlebar">
        <span>Power Platform Explorer</span>
        <div class="side-tools">
          <button class="icon-btn" id="btn-pp-refresh" title="Refresh Solution Metadata">↻</button>
        </div>
      </div>
      <div class="side-filter">
        <input class="vsc-input" id="pp-side-filter" type="search" placeholder="Filter tools &amp; components…" aria-label="Filter Power Platform Explorer" />
      </div>
      <div class="vsc-tree" id="pp-side-tree"></div>
    </aside>

    <!-- Main Designer / Workspace Area -->
    <section class="editor-area" id="editor-area">
      <div style="padding:20px;color:#8b8b8b">Loading Dynamics UDE Studio metadata…</div>
    </section>
  </div>

  <!-- Authentic VS Code Blue Status Bar -->
  <footer class="vsc-statusbar" role="status" aria-live="polite">
    <div class="sb-group">
      <button id="doctor-pill" class="tb-btn" style="height:18px;padding:0 6px;font-size:11px;border:none;background:rgba(255,255,255,0.14);color:#fff" title="Open Workflow Cockpit &amp; Morning Doctor">● Doctor</button>
      <button id="env-pill" class="tb-btn env-pill" title="Switch Active Power Platform / UDE Environment">🌐 Environment ▾</button>
      <span id="status-left">Dynamics UDE Studio · Loading…</span>
    </div>
    <div class="sb-group">
      <span id="status-right"></span>
    </div>
  </footer>
</div>

<!-- Environment Switcher Modal -->
<div id="env-switcher-modal" class="env-modal-backdrop hidden" role="dialog" aria-modal="true" aria-labelledby="env-modal-title">
  <div class="env-modal">
    <div class="env-modal-head">
      <div class="env-modal-title" id="env-modal-title">🌐 Active Environment Switcher</div>
      <div style="display:flex;gap:6px;align-items:center">
        <button id="btn-env-refresh" class="tb-btn primary" type="button">↻ Refresh Environments</button>
        <button id="btn-env-close" class="icon-btn" type="button" title="Close (Esc)">✕</button>
      </div>
    </div>
    <div id="env-modal-sub" class="env-modal-sub">Loading active environment…</div>
    <div class="env-modal-bar">
      <input id="env-search" class="vsc-input" type="search" placeholder="Filter by environment name, URL, type, or region…" aria-label="Filter environments" />
    </div>
    <div id="env-list" class="env-modal-list">
      <div style="padding:14px;color:#8b8b8b">Click <strong>Refresh Environments</strong> to query <code>pac env list</code>.</div>
    </div>
  </div>
</div>

<div id="env-toast" class="env-toast hidden" role="status" aria-live="polite">
  <div id="env-toast-msg" style="flex:1;line-height:1.45"></div>
  <button id="btn-env-toast-close" class="icon-btn" type="button" title="Dismiss" style="height:20px;min-width:20px">✕</button>
</div>

<script src="/pp-client.js"></script>
<script src="/client.js"></script>
</body>
</html>`;
}
