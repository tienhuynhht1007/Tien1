/* Kiểm tra bộ dựng dashboard bằng dữ liệu giả (không cần SQL Server): npm run test:report */
const assert = require('assert');
const { computeReport } = require('../src/report-engine');

const units = [
  { id: 1, parent_id: null, code: 'VDU', name: 'Toàn công ty', is_reporting: 0, sort_order: 0, is_active: 1 },
  { id: 2, parent_id: 1, code: 'KTTH', name: 'Phòng KTTH', is_reporting: 0, sort_order: 5, is_active: 1 },
  { id: 3, parent_id: 1, code: 'VP', name: 'Văn phòng', is_reporting: 0, sort_order: 10, is_active: 1 },
  { id: 4, parent_id: 3, code: 'XNK', name: 'P. XNK', is_reporting: 1, sort_order: 11, is_active: 1 },
  { id: 5, parent_id: 3, code: 'BC', name: 'CN Bình Chuẩn', is_reporting: 1, sort_order: 13, is_active: 1 },
  { id: 6, parent_id: 1, code: 'BMT', name: 'CN BMT', is_reporting: 1, sort_order: 24, is_active: 1 },
];
const items = [
  { id: 10, parent_id: null, kind: 'COMMODITY', code: 'COFFEE', name: 'Cà phê', sort_order: 1, is_active: 1 },
  { id: 11, parent_id: null, kind: 'COMMODITY', code: 'RICE', name: 'Gạo', sort_order: 2, is_active: 1 },
  { id: 12, parent_id: 11, kind: 'COMMODITY', code: 'RICE_ST25', name: 'Gạo ST25', sort_order: 1, is_active: 1 },
  { id: 20, parent_id: null, kind: 'CHANNEL', code: 'EXPORT', name: 'Xuất khẩu', sort_order: 1, is_active: 1 },
  { id: 21, parent_id: null, kind: 'CHANNEL', code: 'DOMESTIC', name: 'Nội địa', sort_order: 2, is_active: 1 },
  { id: 22, parent_id: null, kind: 'CHANNEL', code: 'MEMO', name: 'Ghi nhớ', sort_order: 9, is_active: 1 },
];
const measures = [
  { id: 1, code: 'VALUE_USD', calc_mode: 'INPUT', value_nature: 'FLOW' },
  { id: 2, code: 'PROFIT_MVND', calc_mode: 'INPUT', value_nature: 'FLOW' },
  { id: 3, code: 'COST_MGMT', calc_mode: 'INPUT', value_nature: 'FLOW' },
  { id: 4, code: 'NET_PROFIT', calc_mode: 'EXPR', formula_expr: 'PROFIT_MVND - COST_MGMT', value_nature: 'FLOW' },
  { id: 5, code: 'QTY', calc_mode: 'INPUT', value_nature: 'FLOW' },
];
const T = (u, it, ch, m, period, ytd, py = null, plan = null) => ({ org_unit_id: u, item_id: it, channel_id: ch, measure_id: m, period_value: period, ytd_value: ytd, py_ytd_value: py, plan_value: plan });
const totals = [
  // kim ngạch: dòng tổng hợp (item NULL, kênh gốc) cho từng đơn vị + cha cộng dồn
  T(4, null, 20, 1, 100, 1000, 800, null), T(5, null, 20, 1, 50, 400, 500, null), T(6, null, 20, 1, 20, 100, 0, null),
  T(3, null, 20, 1, 150, 1400, 1300, null), T(1, null, 20, 1, 170, 1500, 1300, null),
  T(1, null, null, 1, null, null, null, 3000), T(3, null, null, 1, null, null, null, 2000), T(4, null, null, 1, null, null, null, 1500),
  T(4, null, 22, 1, 999, 9999, null, null),                      // kênh MEMO: KHÔNG được cộng
  // lợi nhuận + chi phí (EXPR)
  T(4, null, null, 2, 50, 500, 400, null), T(4, null, null, 3, 10, 100, 100, null),
  T(1, null, null, 2, 50, 500, 400, 700), T(1, null, null, 3, 10, 100, 100, null),
  // hàng hóa theo kênh (đơn vị gốc)
  T(1, 10, 20, 5, 30, 300), T(1, 10, 21, 5, 5, 50), T(1, 11, 20, 5, 7, 70), T(1, 12, 20, 5, 7, 70),
  T(1, 10, null, 5, null, null, null, 1000),
];
const col = (id, key, o) => ({ id, block_id: 1, col_key: key, header: key, group_header: null, fmt: 'NUMBER', decimals: 0, is_kpi: 0, sort_order: id, ...o });
const def = {
  code: 'T', name: 'Test', blocks: [
    { id: 1, code: 'B1', title: 'b1', sort_order: 1, row_source: 'UNIT', root_unit_id: null, fixed_unit_id: null, max_depth: 9, include_groups: 1, hide_empty: 1, show_total: 1, total_label: 'Toàn Cty',
      cols: [
        col(1, 'kn_week', { col_type: 'MEASURE', measure_id: 1, basis: 'PERIOD', is_kpi: 1 }),
        col(2, 'kn_ytd', { col_type: 'MEASURE', measure_id: 1, basis: 'YTD' }),
        col(3, 'kn_plan', { col_type: 'MEASURE', measure_id: 1, basis: 'PLAN' }),
        col(4, 'kn_pct', { col_type: 'EXPR', formula: 'kn_ytd / kn_plan', fmt: 'PERCENT' }),
        col(5, 'net', { col_type: 'MEASURE', measure_id: 4, basis: 'YTD' }),
      ] },
    { id: 2, code: 'B3', title: 'b3', sort_order: 3, row_source: 'ITEM', root_item_id: null, fixed_unit_id: null, max_depth: 2, include_groups: 1, hide_empty: 1, show_total: 1, total_label: 'Cộng',
      cols: [
        { ...col(10, 'xk', { col_type: 'MEASURE', measure_id: 5, basis: 'PERIOD', channel_id: 20 }), block_id: 2 },
        { ...col(11, 'all', { col_type: 'MEASURE', measure_id: 5, basis: 'PERIOD' }), block_id: 2 },
        { ...col(12, 'ytd', { col_type: 'MEASURE', measure_id: 5, basis: 'YTD' }), block_id: 2 },
        { ...col(13, 'plan', { col_type: 'MEASURE', measure_id: 5, basis: 'PLAN' }), block_id: 2 },
        { ...col(14, 'pct', { col_type: 'EXPR', formula: 'ytd / plan', fmt: 'PERCENT' }), block_id: 2 },
      ] },
  ],
};
const data = { units, items, measures, totals, overrides: [] };

// 1) admin: dòng tổng = đơn vị gốc, KTTH (không có số) bị ẩn, MEMO không được cộng
let r = computeReport(def, data);
const b1 = r.blocks[0];
assert.deepStrictEqual(b1.rows.map((x) => x.label), ['Văn phòng', 'P. XNK', 'CN Bình Chuẩn', 'CN BMT']);
assert.deepStrictEqual(b1.rows.map((x) => x.depth), [0, 1, 1, 0]);
assert.strictEqual(b1.total.label, 'Toàn Cty');
assert.strictEqual(b1.total.values.kn_week, 170);
assert.strictEqual(b1.total.values.kn_ytd, 1500);
assert.strictEqual(b1.total.values.kn_pct, 0.5);                        // 1500 / 3000
assert.strictEqual(b1.rows[1].values.kn_week, 100);                      // không dính 999 của MEMO
assert.strictEqual(b1.rows[1].values.kn_pct, 1000 / 1500);
assert.strictEqual(b1.total.values.net, 400);                            // chỉ tiêu EXPR: 500 - 100
assert.strictEqual(b1.rows[3].values.kn_pct, null);                      // BMT không có KH -> chia 0 -> null
assert.strictEqual(r.kpis.length, 1); assert.strictEqual(r.kpis[0].value, 170);

// 2) khối hàng hóa: theo mặt hàng, cột có kênh cố định, dòng cộng chỉ cộng dòng gốc
const b3 = r.blocks[1];
assert.deepStrictEqual(b3.rows.map((x) => x.label), ['Cà phê', 'Gạo', 'Gạo ST25']);
assert.strictEqual(b3.rows[0].values.xk, 30);
assert.strictEqual(b3.rows[0].values.all, 35);                           // XK 30 + nội địa 5
assert.strictEqual(b3.rows[0].values.pct, 350 / 1000);                  // ytd (300 XK + 50 nội địa) / KH 1000
assert.strictEqual(b3.total.values.all, 35 + 7);                         // Gạo ST25 là con của Gạo, không cộng lần 2
assert.strictEqual(b3.total.values.xk, 37);

// 3) USER chỉ thấy đơn vị mình
r = computeReport(def, data, { unitId: 4 });
assert.deepStrictEqual(r.blocks[0].rows.map((x) => x.label), []);
assert.strictEqual(r.blocks[0].total.label, 'Toàn Cty');
assert.strictEqual(r.blocks[0].total.values.kn_week, 100);
r = computeReport(def, data, { unitId: 3 });
assert.deepStrictEqual(r.blocks[0].rows.map((x) => x.label), ['P. XNK', 'CN Bình Chuẩn']);
assert.strictEqual(r.blocks[0].total.values.kn_week, 150);

// 4) ẩn dòng bằng override + đổi tên
r = computeReport(def, { ...data, overrides: [{ block_id: 1, org_unit_id: 5, item_id: null, is_hidden: 1, label: null }, { block_id: 1, org_unit_id: 6, item_id: null, is_hidden: 0, label: 'BMT (đổi tên)' }] });
assert.deepStrictEqual(r.blocks[0].rows.map((x) => x.label), ['Văn phòng', 'P. XNK', 'BMT (đổi tên)']);

// 5) công thức cột vòng không làm sập
const loop = JSON.parse(JSON.stringify(def));
loop.blocks[0].cols.push(col(30, 'a', { col_type: 'EXPR', formula: 'b + 1' }), col(31, 'b', { col_type: 'EXPR', formula: 'a + 1' }));
assert.doesNotThrow(() => computeReport(loop, data));
console.log('report-engine OK');
