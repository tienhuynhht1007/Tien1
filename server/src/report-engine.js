/* Bộ dựng dashboard theo ĐỊNH NGHĨA (report_def / report_block / report_col) — không còn mã chỉ tiêu viết cứng.
   computeReport(def, data, scope) là hàm thuần (không đụng DB) để test; loadReport() nạp dữ liệu rồi gọi nó.

   Quy ước đọc bảng total (giống dash.js cũ để số khớp):
     - "tất cả hàng hóa"  = dòng item NULL
     - "tất cả loại hình" = cộng dòng channel NULL + các kênh gốc, TRỪ kênh MEMO (dòng "trong đó" chỉ để ghi nhớ)
     - cột có channel_id  = đúng kênh đó (đã gồm kênh con)
   Chỉ tiêu calc_mode = 'EXPR' (vd LN sau chi phí) tính từ measure.formula_expr tại đúng đơn vị/hàng/kênh/kỳ đang đọc. */
const { evaluate } = require('./expr');
const db = () => require('./db');   // nạp muộn: computeReport chạy/test được khi chưa cài mssql

const BASIS_FIELD = { PERIOD: 'period', YTD: 'ytd', PY: 'py', PLAN: 'plan' };
const TOTAL_COL = { period: 'period_value', ytd: 'ytd_value', py: 'py_ytd_value', plan: 'plan_value' };
const FIELDS = ['period', 'ytd', 'py', 'plan'];

/* ---------- chỉ mục số liệu ---------- */
function buildIndex(totals, items) {
  const itemById = new Map(items.map((i) => [i.id, i]));
  const exact = new Map();    // unit|item|channel|measure -> {period,ytd,py,plan}   (đúng 1 dòng total)
  const rolled = new Map();   // unit|item|measure         -> tổng các kênh (channel NULL + kênh gốc không MEMO)
  const add = (map, key, r) => {
    const c = map.get(key) || { period: null, ytd: null, py: null, plan: null };
    for (const f of FIELDS) { const v = r[TOTAL_COL[f]]; if (v != null) c[f] = (c[f] || 0) + Number(v); }
    map.set(key, c);
  };
  for (const r of totals) {
    const it = r.item_id || 0, ch = r.channel_id || 0;
    add(exact, `${r.org_unit_id}|${it}|${ch}|${r.measure_id}`, r);
    const chItem = ch ? itemById.get(ch) : null;
    const isDefaultChannel = ch === 0 || (chItem && chItem.parent_id == null && chItem.code !== 'MEMO');
    if (isDefaultChannel) add(rolled, `${r.org_unit_id}|${it}|${r.measure_id}`, r);
  }
  return { exact, rolled };
}

/* ---------- đọc 1 giá trị (có xử lý chỉ tiêu EXPR) ---------- */
function makeReader(index, measures) {
  const byId = new Map(measures.map((m) => [m.id, m]));
  const byCode = new Map(measures.map((m) => [m.code, m]));
  const memo = new Map();
  function read(unit, item, channel, measure, field, depth = 0) {
    if (depth > 10) throw new Error('Công thức chỉ tiêu tham chiếu vòng: ' + measure.code);
    const k = `${unit}|${item}|${channel}|${measure.id}|${field}`;
    if (memo.has(k)) return memo.get(k);
    let v = null;
    if (measure.calc_mode === 'EXPR' && measure.formula_expr) {
      try {
        v = evaluate(measure.formula_expr, (code) => {
          const m = byCode.get(code);
          return m ? read(unit, item, channel, m, field, depth + 1) : null;
        });
      } catch (e) { v = null; }
    } else {
      const c = channel ? index.exact.get(`${unit}|${item}|${channel}|${measure.id}`)
                        : index.rolled.get(`${unit}|${item}|${measure.id}`);
      v = c ? c[field] : null;
    }
    memo.set(k, v);
    return v;
  }
  return { read, byId };
}

/* ---------- dựng danh sách dòng ---------- */
function childrenMap(rows) {
  const m = new Map();
  for (const r of rows) { const k = r.parent_id == null ? 0 : r.parent_id; if (!m.has(k)) m.set(k, []); m.get(k).push(r); }
  for (const list of m.values()) list.sort((a, b) => (a.sort_order - b.sort_order) || (a.id - b.id));
  return m;
}
function walk(map, rootIds, maxDepth, visit, depth = 0) {
  for (const id of rootIds) {
    const node = map.__byId.get(id);
    if (!node) continue;
    visit(node, depth);
    if (depth + 1 < maxDepth) walk(map, (map.get(id) || []).map((x) => x.id), maxDepth, visit, depth + 1);
  }
}

function unitRows(block, units, scopeUnitId) {
  const active = units.filter((u) => u.is_active !== false && u.is_active !== 0);
  const map = childrenMap(active); map.__byId = new Map(active.map((u) => [u.id, u]));
  const company = active.find((u) => u.parent_id == null);
  let rootId = block.root_unit_id || (company && company.id);
  if (scopeUnitId) {   // USER chỉ thấy đơn vị của mình và các đơn vị con
    const inside = (id, anc) => { for (let c = map.__byId.get(id), n = 0; c && n < 100; c = map.__byId.get(c.parent_id), n++) if (c.id === anc) return true; return false; };
    if (!rootId || !inside(rootId, scopeUnitId)) rootId = scopeUnitId;
  }
  if (!rootId) return [];
  const out = [];
  walk(map, [rootId], block.max_depth || 9, (u, depth) => out.push({ key: u.id, unitId: u.id, itemId: 0, label: u.name, depth, isReporting: !!u.is_reporting, isRoot: u.id === rootId }));
  return out;
}
function itemRows(block, items) {
  const active = items.filter((i) => i.kind === 'COMMODITY' && i.is_active !== false && i.is_active !== 0);
  const map = childrenMap(active); map.__byId = new Map(active.map((i) => [i.id, i]));
  const roots = block.root_item_id ? [block.root_item_id] : (map.get(0) || []).map((i) => i.id);
  const out = [];
  walk(map, roots, block.max_depth || 9, (i, depth) => out.push({ key: i.id, unitId: null, itemId: i.id, label: i.name, depth, isReporting: true, isRoot: false }));
  return out;
}

/* ---------- tính 1 khối ---------- */
function computeBlock(block, ctx) {
  const { reader, units, items, overrides, scopeUnitId, companyId, measuresById } = ctx;
  const cols = [...block.cols].sort((a, b) => (a.sort_order - b.sort_order) || (a.id - b.id));
  const colByKey = new Map(cols.map((c) => [c.col_key, c]));
  const isUnitBlock = block.row_source === 'UNIT';
  let rows = isUnitBlock ? unitRows(block, units, scopeUnitId) : itemRows(block, items);
  const fixedUnit = scopeUnitId || block.fixed_unit_id || companyId;   // USER luôn bị khóa vào đơn vị mình

  // đè dòng: đổi tên / ẩn / xếp lại
  const ovr = new Map(overrides.filter((o) => o.block_id === block.id).map((o) => [isUnitBlock ? o.org_unit_id : o.item_id, o]));
  rows = rows.filter((r) => !(ovr.get(r.key) && ovr.get(r.key).is_hidden)).map((r) => (ovr.get(r.key) && ovr.get(r.key).label ? { ...r, label: ovr.get(r.key).label } : r));
  if (!block.include_groups && isUnitBlock) rows = rows.filter((r) => r.isReporting || r.isRoot);

  const calcRow = (row) => {
    const unit = isUnitBlock ? row.unitId : fixedUnit;
    const item = isUnitBlock ? 0 : row.itemId;
    const vals = {}; const done = new Set();
    const get = (key, depth = 0) => {
      if (done.has(key)) return vals[key];
      if (depth > 10) throw new Error('Công thức cột tham chiếu vòng: ' + key);
      const c = colByKey.get(key);
      let v = null;
      if (!c) v = null;
      else if (c.col_type === 'MEASURE') {
        const m = measuresById.get(c.measure_id);
        v = m ? reader.read(unit, c.item_id || item, c.channel_id || 0, m, BASIS_FIELD[c.basis]) : null;
      } else {
        try { v = evaluate(c.formula, (k) => get(k, depth + 1)); } catch (e) { v = null; }
      }
      vals[key] = v; done.add(key); return v;
    };
    for (const c of cols) get(c.col_key);
    return vals;
  };

  let result = rows.map((r) => ({ ...r, values: calcRow(r) }));
  const measureKeys = cols.filter((c) => c.col_type === 'MEASURE').map((c) => c.col_key);
  const empty = (r) => measureKeys.every((k) => r.values[k] == null || r.values[k] === 0);
  if (block.hide_empty) result = result.filter((r) => r.isRoot || !empty(r));

  let total = null;
  if (isUnitBlock) {
    const rootIdx = result.findIndex((r) => r.isRoot);
    if (rootIdx >= 0) {
      total = { ...result[rootIdx], depth: 0, isTotal: true, label: block.total_label || result[rootIdx].label };
      result = result.filter((_, i) => i !== rootIdx).map((r) => ({ ...r, depth: Math.max(0, r.depth - 1) }));
    }
  } else if (block.show_total) {
    // dòng cộng của khối hàng hóa = cộng các dòng gốc (không cộng dòng con để khỏi đếm trùng)
    const topDepth = result.length ? Math.min(...result.map((r) => r.depth)) : 0;
    const top = result.filter((r) => r.depth === topDepth);
    const vals = {};
    for (const c of cols) {
      if (c.col_type !== 'MEASURE') continue;
      const m = measuresById.get(c.measure_id);
      if (m && m.value_nature === 'RATIO') { vals[c.col_key] = null; continue; }
      const xs = top.map((r) => r.values[c.col_key]).filter((v) => v != null);
      vals[c.col_key] = xs.length ? xs.reduce((a, b) => a + b, 0) : null;
    }
    total = { key: 'total', unitId: null, itemId: 0, label: block.total_label || 'Cộng', depth: 0, isTotal: true, values: vals };
    // cột EXPR của dòng cộng tính lại từ số đã cộng
    const ev = (key, d = 0) => { const c = colByKey.get(key); if (!c) return null; if (c.col_type === 'MEASURE') return vals[key] ?? null;
      if (d > 10) return null; try { return evaluate(c.formula, (k) => ev(k, d + 1)); } catch (e) { return null; } };
    for (const c of cols) if (c.col_type === 'EXPR') vals[c.col_key] = ev(c.col_key);
  }
  if (!block.show_total) total = null;

  return {
    code: block.code, title: block.title, rowSource: block.row_source,
    columns: cols.map((c) => ({ key: c.col_key, header: c.header, group: c.group_header || null, fmt: c.fmt, decimals: c.decimals, isKpi: !!c.is_kpi })),
    rows: result.map((r) => ({ key: r.key, unitId: r.unitId, itemId: r.itemId, label: r.label, depth: r.depth, values: r.values })),
    total: total ? { label: total.label, values: total.values } : null,
  };
}

function computeReport(def, data, scope = {}) {
  const { units, items, measures, totals, overrides = [] } = data;
  const index = buildIndex(totals, items);
  const reader = makeReader(index, measures);
  const measuresById = new Map(measures.map((m) => [m.id, m]));
  const company = units.find((u) => u.parent_id == null);
  const ctx = { reader, units, items, overrides, scopeUnitId: scope.unitId || null, companyId: company && company.id, measuresById };
  const blocks = [...def.blocks].sort((a, b) => (a.sort_order - b.sort_order) || (a.id - b.id)).map((b) => computeBlock(b, ctx));
  // thẻ KPI: các cột is_kpi của khối UNIT đầu tiên, giá trị dòng tổng
  const kpis = [];
  for (const b of blocks) {
    if (b.rowSource !== 'UNIT' || !b.total) continue;
    for (const c of b.columns.filter((x) => x.isKpi)) kpis.push({ block: b.code, key: c.key, header: c.header, group: c.group, fmt: c.fmt, decimals: c.decimals, value: b.total.values[c.key] ?? null });
  }
  return { report: { code: def.code, name: def.name, description: def.description }, kpis, blocks };
}

/* ---------- nạp từ DB ---------- */
async function loadDefinition(code) {
  const { sql, run, httpError } = db();
  const d = (await run(`SELECT id, code, name, description FROM dbo.report_def WHERE code = @c AND is_active = 1`, { c: [sql.NVarChar(40), code] })).recordset[0];
  if (!d) throw httpError(404, 'Không tìm thấy báo cáo');
  const [blocks, cols] = await Promise.all([
    run(`SELECT * FROM dbo.report_block WHERE report_id = @r ORDER BY sort_order, id`, { r: [sql.Int, d.id] }),
    run(`SELECT c.* FROM dbo.report_col c JOIN dbo.report_block b ON b.id = c.block_id WHERE b.report_id = @r ORDER BY c.sort_order, c.id`, { r: [sql.Int, d.id] }),
  ]);
  d.blocks = blocks.recordset.map((b) => ({ ...b, cols: cols.recordset.filter((c) => c.block_id === b.id) }));
  return d;
}
async function loadReport(code, periodId, user) {
  const { sql, run, httpError } = db();
  if (!periodId) throw httpError(400, 'Chọn kỳ (tuần)');
  const def = await loadDefinition(code);
  const [period, units, items, measures, totals, overrides] = await Promise.all([
    run(`SELECT id, code, name, period_type, start_date, end_date FROM dbo.period WHERE id = @p`, { p: [sql.Int, periodId] }),
    run(`SELECT id, parent_id, code, name, unit_type, is_reporting, sort_order, is_active FROM dbo.org_unit WHERE is_active = 1`),
    run(`SELECT id, parent_id, kind, code, name, sort_order, is_active FROM dbo.item`),
    run(`SELECT id, code, name, uom_code, value_nature, calc_mode, formula_expr, decimals FROM dbo.measure WHERE is_active = 1`),
    run(`SELECT org_unit_id, item_id, channel_id, measure_id, period_value, ytd_value, py_ytd_value, plan_value FROM dbo.total WHERE period_id = @p`, { p: [sql.Int, periodId] }),
    run(`SELECT o.* FROM dbo.report_row_override o JOIN dbo.report_block b ON b.id = o.block_id WHERE b.report_id = @r`, { r: [sql.Int, def.id] }),
  ]);
  if (!period.recordset[0]) throw httpError(404, 'Không có kỳ này');
  const scope = user.role === 'ADMIN' ? {} : { unitId: user.orgUnitId };
  const out = computeReport(def, { units: units.recordset, items: items.recordset, measures: measures.recordset, totals: totals.recordset, overrides: overrides.recordset }, scope);
  out.period = period.recordset[0];
  return out;
}

module.exports = { computeReport, loadReport, loadDefinition };
