/* Dashboard dùng chung: ADMIN thấy toàn công ty; USER chỉ thấy đơn vị của mình.
   Quy tắc đọc bảng total cho 1 đơn vị + 1 chỉ tiêu: cộng các dòng "tất cả hàng hóa" (item NULL) của kênh gốc
   (trừ MEMO) hoặc không kênh; cột period/ytd/py/plan tách riêng nên số kế hoạch (không kênh) và thực tế (có kênh) không lẫn nhau.
   Chỉ tiêu calc_mode = 'EXPR' (vd LN sau chi phí) do backend tính từ formula_expr. */
const { sql, run, httpError } = require('./db');
const { evaluate } = require('./expr');

const FIELDS = ['period', 'ytd', 'py', 'plan'];
const COL = { period: 'period_value', ytd: 'ytd_value', py: 'py_ytd_value', plan: 'plan_value' };

async function loadValues(periodId) {
  const [tot, meas] = await Promise.all([
    run(`SELECT t.org_unit_id, m.code AS measure, t.period_value, t.ytd_value, t.py_ytd_value, t.plan_value
         FROM dbo.total t JOIN dbo.measure m ON m.id = t.measure_id LEFT JOIN dbo.item c ON c.id = t.channel_id
         WHERE t.period_id = @p AND t.item_id IS NULL AND (t.channel_id IS NULL OR (c.parent_id IS NULL AND c.code <> N'MEMO'))`, { p: [sql.Int, periodId] }),
    run(`SELECT code, formula_expr FROM dbo.measure WHERE calc_mode = 'EXPR'`),
  ]);
  const base = new Map();   // unit -> code -> {period,ytd,py,plan}
  for (const r of tot.recordset) {
    if (!base.has(r.org_unit_id)) base.set(r.org_unit_id, {});
    const u = base.get(r.org_unit_id);
    const c = (u[r.measure] ||= { period: null, ytd: null, py: null, plan: null });
    for (const f of FIELDS) if (r[COL[f]] != null) c[f] = (c[f] || 0) + Number(r[COL[f]]);
  }
  const exprs = Object.fromEntries(meas.recordset.map((m) => [m.code, m.formula_expr]));
  const memo = new Map();
  function get(unit, code, field, depth = 0) {
    if (depth > 10) throw new Error('Công thức tham chiếu vòng: ' + code);
    const k = unit + '|' + code + '|' + field;
    if (memo.has(k)) return memo.get(k);
    let v;
    if (exprs[code]) { try { v = evaluate(exprs[code], (c) => get(unit, c, field, depth + 1)); } catch (e) { v = null; } }
    else { const c = base.get(unit) && base.get(unit)[code]; v = c ? c[field] : null; }
    memo.set(k, v); return v;
  }
  return (unit, code, field) => get(unit, code, field);
}
const ratio = (a, b) => (a == null || !b ? null : a / b);
const diff = (a, b) => (a == null && b == null ? null : (a || 0) - (b || 0));


async function buildDashboard(periodId, user, reqUnitId) {
  if (!periodId) throw httpError(400, 'Chọn kỳ (tuần)');
  const admin = user.role === 'ADMIN';
  const [period, allUnits, val] = await Promise.all([
    run('SELECT id, code, name, start_date, end_date FROM dbo.period WHERE id = @p', { p: [sql.Int, periodId] }),
    run('SELECT id, parent_id, code, name, unit_type, is_reporting, sort_order FROM dbo.org_unit WHERE is_active = 1 ORDER BY sort_order, id'),
    loadValues(periodId),
  ]);
  if (!period.recordset[0]) throw httpError(404, 'Không có kỳ này');
  const g = val;
  const units = { recordset: admin ? allUnits.recordset : allUnits.recordset.filter((u) => u.id === user.orgUnitId).map((u) => ({ ...u, parent_id: null })) };
  const summary = [], profit = [];
  for (const u of units.recordset) {
    const s = {
      unitId: u.id,
      usdWeek: g(u.id, 'VALUE_USD', 'period'), usdYtd: g(u.id, 'VALUE_USD', 'ytd'), usdPlan: g(u.id, 'VALUE_USD', 'plan'), usdPy: g(u.id, 'VALUE_USD', 'py'),
      revWeek: g(u.id, 'REVENUE_BVND', 'period'), revYtd: g(u.id, 'REVENUE_BVND', 'ytd'), revPlan: g(u.id, 'REVENUE_BVND', 'plan'), revPy: g(u.id, 'REVENUE_BVND', 'py'),
    };
    s.usdPct = ratio(s.usdYtd, s.usdPlan); s.usdDiff = diff(s.usdYtd, s.usdPy);
    s.revPct = ratio(s.revYtd, s.revPlan); s.revDiff = diff(s.revYtd, s.revPy);
    summary.push(s);
    const p = {
      unitId: u.id,
      pakdQtyWeek: g(u.id, 'PAKD_QTY', 'period'), pakdQtyYtd: g(u.id, 'PAKD_QTY', 'ytd'),
      pakdProfitWeek: g(u.id, 'PAKD_PROFIT', 'period'), pakdProfitYtd: g(u.id, 'PAKD_PROFIT', 'ytd'),
      profitWeek: g(u.id, 'PROFIT_MVND', 'period'), profitYtd: g(u.id, 'PROFIT_MVND', 'ytd'),
      costWeek: ['COST_MGMT', 'COST_DEPR', 'COST_LOAN', 'COST_OTHER'].reduce((a, c) => a + (g(u.id, c, 'period') || 0), 0),
      costYtd: ['COST_MGMT', 'COST_DEPR', 'COST_LOAN', 'COST_OTHER'].reduce((a, c) => a + (g(u.id, c, 'ytd') || 0), 0),
      netWeek: g(u.id, 'NET_PROFIT', 'period'), netYtd: g(u.id, 'NET_PROFIT', 'ytd'), netPy: g(u.id, 'NET_PROFIT', 'py'), planProfit: g(u.id, 'PROFIT_MVND', 'plan'),
    };
    p.netPct = ratio(p.netYtd, p.planProfit); p.netDiff = diff(p.netYtd, p.netPy);
    profit.push(p);
  }

  // bảng hàng hóa (tấn): mặt hàng gốc x kênh gốc cho 1 đơn vị (mặc định toàn công ty)
  const rootUnit = units.recordset.find((u) => u.parent_id == null);
  const unitId = admin ? (Number(reqUnitId) || (rootUnit && rootUnit.id)) : user.orgUnitId;
  const [nextPlan, com, status] = await Promise.all([
    run(
      `WITH next_period AS (
         SELECT n.id FROM dbo.period p
         JOIN dbo.period n ON n.period_type = 'WEEK' AND n.start_date = DATEADD(DAY, 7, p.start_date)
         WHERE p.id = @p
       ),
       source AS (
         SELECT t.org_unit_id, e.measure_id, SUM(e.num_value) AS value
         FROM dbo.entry e
         JOIN dbo.task t ON t.id = e.task_id AND t.status IN ('SUBMITTED','COMPLETED')
         JOIN next_period np ON np.id = e.period_id
         WHERE t.period_id = @p AND e.value_kind = 'NEXT_PLAN'
         GROUP BY t.org_unit_id, e.measure_id
       ),
       org_tree AS (
         SELECT id AS ancestor_id, id AS descendant_id FROM dbo.org_unit
         UNION ALL
         SELECT tree.ancestor_id, u.id FROM org_tree tree JOIN dbo.org_unit u ON u.parent_id = tree.descendant_id
       )
       SELECT tree.ancestor_id AS org_unit_id, m.code AS measure_code, m.name AS measure_name, SUM(source.value) AS value
       FROM source
       JOIN org_tree tree ON tree.descendant_id = source.org_unit_id
       JOIN dbo.org_unit u ON u.id = tree.ancestor_id
       JOIN dbo.measure m ON m.id = source.measure_id
       WHERE (@all = 1 OR tree.ancestor_id = @u)
       GROUP BY tree.ancestor_id, u.sort_order, m.code, m.name, m.sort_order
       ORDER BY u.sort_order, m.sort_order
       OPTION (MAXRECURSION 100)`,
      { p: [sql.Int, periodId], all: [sql.Bit, admin], u: [sql.Int, user.orgUnitId] }),
    run(
    `SELECT i.code AS item_code, i.name AS item_name, c.code AS channel_code, c.name AS channel_name, m.code AS measure_code, m.name AS measure_name,
            t.period_value, t.ytd_value, t.plan_value
     FROM dbo.total t JOIN dbo.measure m ON m.id = t.measure_id JOIN dbo.item i ON i.id = t.item_id AND i.parent_id IS NULL
     LEFT JOIN dbo.item c ON c.id = t.channel_id
     WHERE t.period_id = @p AND t.org_unit_id = @u AND (t.channel_id IS NULL OR c.parent_id IS NULL)
       AND m.code IN (N'QTY', N'PROD_QTY', N'ISSUE_QTY', N'RAW_IN_QTY', N'RAW_TO_PROD_QTY')
     ORDER BY m.sort_order, i.sort_order, c.sort_order`, { p: [sql.Int, periodId], u: [sql.Int, unitId] }),
    run(
    `SELECT t.id, u.id AS unit_id, u.code AS unit_code, u.name AS unit_name, t.status, t.due_at, t.submitted_at,
            CASE WHEN t.status IN ('SUBMITTED','COMPLETED') THEN 0 WHEN t.due_at IS NOT NULL AND SYSUTCDATETIME() > t.due_at THEN 1 ELSE 0 END AS is_overdue
     FROM dbo.task t JOIN dbo.org_unit u ON u.id = t.org_unit_id JOIN dbo.form_template f ON f.id = t.template_id
     WHERE t.period_id = @p AND f.period_type = 'WEEK' AND (@all = 1 OR t.org_unit_id = @u) ORDER BY u.sort_order`, { p: [sql.Int, periodId], all: [sql.Bit, admin], u: [sql.Int, user.orgUnitId] })
  ]);

  return { period: period.recordset[0], units: units.recordset, summary, profit, nextPlan: nextPlan.recordset, commodity: com.recordset, commodityUnitId: unitId, status: status.recordset };
}

module.exports = { buildDashboard };
