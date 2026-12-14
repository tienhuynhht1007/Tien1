/* ADMIN: danh mục (đơn vị, hàng hóa/loại hình, chỉ tiêu), thiết kế dashboard, tính lại tổng hợp, nhật ký.
   Mọi thay đổi chạy trong transaction + ghi audit_log. Mục đang được tham chiếu chỉ có thể "ngưng dùng" (is_active = 0)
   để số liệu lịch sử và công thức cũ không bị gãy. */
const express = require('express');
const { sql, run, tran, httpError } = require('../db');
const wrap = require('../wrap');
const { audit } = require('../audit');
const { evaluate } = require('../expr');
const router = express.Router();

/* ---------- đặc tả bảng danh mục: cột được phép sửa + kiểu ---------- */
const NV = (n) => sql.NVarChar(n), V = (n) => sql.VarChar(n);
const SPEC = {
  units: { table: 'dbo.org_unit', required: ['code', 'name', 'unit_type'], immutable: ['code'], cols: {
    parent_id: sql.Int, code: NV(30), name: NV(200), unit_type: V(12), is_reporting: sql.Bit, sort_order: sql.Int, is_active: sql.Bit } },
  items: { table: 'dbo.item', required: ['code', 'name', 'kind'], immutable: ['code', 'kind'], cols: {
    parent_id: sql.Int, kind: V(10), code: NV(50), name: NV(200), uom_code: V(20), sort_order: sql.Int, is_active: sql.Bit } },
  measures: { table: 'dbo.measure', required: ['code', 'name', 'value_nature', 'agg_method'], immutable: ['code', 'is_custom'], cols: {
    code: NV(50), name: NV(200), uom_code: V(20), value_nature: V(5), agg_method: V(4), calc_mode: V(5), source_measure_id: sql.Int,
    price_currency: V(3), scale_divisor: sql.Decimal(18, 6), formula_expr: NV(500), group_id: sql.Int, decimals: sql.TinyInt,
    description: NV(500), is_custom: sql.Bit, sort_order: sql.Int, is_active: sql.Bit } },
};
const norm = (v) => (v === '' || v === undefined ? null : v);

async function checkMeasure(body, id, tx) {
  if (body.calc_mode === 'EXPR' || body.formula_expr) {
    if (!body.formula_expr) throw httpError(400, 'Chỉ tiêu EXPR cần công thức');
    const codes = new Set((await run('SELECT code FROM dbo.measure', {}, tx)).recordset.map((r) => r.code));
    const used = [];
    try { evaluate(body.formula_expr, (c) => { used.push(c); return 1; }); } catch (e) { throw httpError(400, 'Công thức không hợp lệ: ' + e.message); }
    const bad = used.filter((c) => !codes.has(c));
    if (bad.length) throw httpError(400, 'Công thức dùng mã chỉ tiêu chưa có: ' + [...new Set(bad)].join(', '));
    if (body.code && used.includes(body.code)) throw httpError(400, 'Công thức không được tham chiếu chính nó');
  }
  if (['PRICE', 'FX'].includes(body.calc_mode) && !(body.source_measure_id && body.price_currency)) throw httpError(400, 'Chỉ tiêu PRICE/FX cần chỉ tiêu nguồn và đơn vị tiền');
}
const hasUserCols = (spec, body) => Object.keys(spec.cols).filter((c) => body[c] !== undefined);

router.get('/catalog', wrap(async (_req, res) => {
  const [units, items, measures, groups] = await Promise.all([
    run('SELECT id, parent_id, code, name, unit_type, is_reporting, sort_order, is_active FROM dbo.org_unit ORDER BY sort_order, id'),
    run('SELECT id, parent_id, kind, code, name, uom_code, sort_order, is_active FROM dbo.item ORDER BY kind, sort_order, id'),
    run(`SELECT id, code, name, uom_code, value_nature, agg_method, calc_mode, source_measure_id, price_currency, scale_divisor, formula_expr,
                group_id, decimals, description, is_custom, sort_order, is_active FROM dbo.measure ORDER BY sort_order, id`),
    run('SELECT id, code, name FROM dbo.measure_group ORDER BY sort_order, id'),
  ]);
  res.json({ units: units.recordset, items: items.recordset, measures: measures.recordset, groups: groups.recordset });
}));

for (const [name, spec] of Object.entries(SPEC)) {
  router.post(`/catalog/${name}`, wrap(async (req, res) => {
    const b = Object.fromEntries(Object.keys(spec.cols).map((c) => [c, norm(req.body[c])]));
    for (const r of spec.required) if (b[r] == null) throw httpError(400, `Thiếu ${r}`);
    const id = await tran(async (tx) => {
      if (name === 'measures') { await checkMeasure(b, null, tx); b.is_custom = true; }   // chỉ tiêu tạo trên giao diện luôn đánh dấu is_custom
      const cols = Object.keys(b).filter((c) => b[c] != null && c in spec.cols);
      const params = Object.fromEntries(cols.map((c) => [c, [spec.cols[c], b[c]]]));
      const r = await run(`INSERT ${spec.table} (${cols.join(',')}) OUTPUT inserted.id VALUES (${cols.map((c) => '@' + c).join(',')})`, params, tx);
      const newId = r.recordset[0].id;
      await audit(tx, req.user, spec.table, newId, 'INSERT', null, b);
      return newId;
    });
    res.status(201).json({ id });
  }));
  router.patch(`/catalog/${name}/:id`, wrap(async (req, res) => {
    const id = Number(req.params.id);
    await tran(async (tx) => {
      const old = (await run(`SELECT * FROM ${spec.table} WHERE id = @id`, { id: [sql.Int, id] }, tx)).recordset[0];
      if (!old) throw httpError(404, 'Không tìm thấy');
      const touched = hasUserCols(spec, req.body).filter((c) => !spec.immutable.includes(c));
      if (!touched.length) throw httpError(400, 'Không có trường nào để sửa (mã không được đổi sau khi tạo)');
      const b = Object.fromEntries(touched.map((c) => [c, norm(req.body[c])]));
      if (name === 'measures') await checkMeasure({ ...old, ...b }, id, tx);
      for (const r of spec.required) if (b[r] === null) throw httpError(400, `Không được để trống ${r}`);
      await run(`UPDATE ${spec.table} SET ${touched.map((c) => `${c} = @${c}`).join(', ')} WHERE id = @id`,
        { id: [sql.Int, id], ...Object.fromEntries(touched.map((c) => [c, [spec.cols[c], b[c]]])) }, tx);
      await audit(tx, req.user, spec.table, id, 'UPDATE', Object.fromEntries(touched.map((c) => [c, old[c]])), b);
    });
    res.json({ ok: true });
  }));
  router.delete(`/catalog/${name}/:id`, wrap(async (req, res) => {
    const id = Number(req.params.id);
    try {
      await tran(async (tx) => {
        const old = (await run(`SELECT * FROM ${spec.table} WHERE id = @id`, { id: [sql.Int, id] }, tx)).recordset[0];
        if (!old) throw httpError(404, 'Không tìm thấy');
        if (name === 'measures' && !old.is_custom) throw httpError(409, 'Không thể xóa chỉ tiêu hệ thống');
        await run(`DELETE FROM ${spec.table} WHERE id = @id`, { id: [sql.Int, id] }, tx);
        await audit(tx, req.user, spec.table, id, 'DELETE', old, null);
      });
    } catch (e) {
      if (e.number === 547) throw httpError(409, 'Không thể xóa vì danh mục này đang được dữ liệu khác sử dụng. Hãy bỏ chọn "Đang dùng" thay vì xóa.');
      throw e;
    }
    res.json({ ok: true });
  }));
}

/* ---------- thiết kế dashboard ---------- */
const COL_KEY = /^[A-Za-z_][A-Za-z0-9_]*$/;
const CODE = /^[A-Za-z0-9_-]+$/;
function validateDef(d, measureIds) {
  if (!d || !CODE.test(d.code || '')) throw httpError(400, 'Mã báo cáo chỉ gồm chữ không dấu, số, _ và -');
  if (!d.name || !String(d.name).trim()) throw httpError(400, 'Thiếu tên báo cáo');
  if (!Array.isArray(d.blocks) || !d.blocks.length) throw httpError(400, 'Báo cáo cần ít nhất 1 khối');
  const bc = new Set();
  for (const b of d.blocks) {
    if (!CODE.test(b.code || '')) throw httpError(400, `Mã khối "${b.code || ''}" không hợp lệ`);
    if (bc.has(b.code)) throw httpError(400, 'Trùng mã khối: ' + b.code); bc.add(b.code);
    if (!b.title) throw httpError(400, `Khối ${b.code} thiếu tiêu đề`);
    if (!['UNIT', 'ITEM'].includes(b.row_source)) throw httpError(400, `Khối ${b.code}: nguồn dòng phải là UNIT hoặc ITEM`);
    const keys = new Set();
    for (const c of b.cols || []) {
      if (!COL_KEY.test(c.col_key || '')) throw httpError(400, `Khối ${b.code}: mã cột "${c.col_key || ''}" không hợp lệ (chữ không dấu, số, _)`);
      if (keys.has(c.col_key)) throw httpError(400, `Khối ${b.code}: trùng mã cột ${c.col_key}`); keys.add(c.col_key);
      if (!c.header) throw httpError(400, `Cột ${c.col_key} thiếu tiêu đề`);
      if (c.col_type === 'MEASURE') {
        if (!measureIds.has(Number(c.measure_id))) throw httpError(400, `Cột ${c.col_key}: chưa chọn chỉ tiêu`);
        if (!['PERIOD', 'YTD', 'PY', 'PLAN'].includes(c.basis)) throw httpError(400, `Cột ${c.col_key}: chưa chọn loại số (tuần/lũy kế/cùng kỳ/kế hoạch)`);
      } else if (c.col_type === 'EXPR') {
        if (!c.formula) throw httpError(400, `Cột ${c.col_key}: thiếu công thức`);
      } else throw httpError(400, `Cột ${c.col_key}: loại cột không hợp lệ`);
    }
    for (const c of (b.cols || []).filter((x) => x.col_type === 'EXPR')) {
      const used = [];
      try { evaluate(c.formula, (k) => { used.push(k); return 1; }); } catch (e) { throw httpError(400, `Cột ${c.col_key}: công thức sai — ${e.message}`); }
      const bad = used.filter((k) => !keys.has(k));
      if (bad.length) throw httpError(400, `Cột ${c.col_key}: công thức dùng cột chưa có (${[...new Set(bad)].join(', ')})`);
      if (used.includes(c.col_key)) throw httpError(400, `Cột ${c.col_key}: công thức tự tham chiếu chính nó`);
    }
  }
}
const bool = (v) => (v ? 1 : 0);
async function saveBlocks(tx, reportId, blocks) {
  let bo = 0;
  for (const b of blocks) {
    const r = await run(
      `INSERT dbo.report_block (report_id, code, title, sort_order, row_source, root_unit_id, root_item_id, fixed_unit_id, max_depth, include_groups, hide_empty, show_total, total_label)
       OUTPUT inserted.id VALUES (@r, @code, @title, @ord, @src, @ru, @ri, @fu, @md, @ig, @he, @st, @tl)`,
      { r: [sql.Int, reportId], code: [NV(40), b.code], title: [NV(250), b.title], ord: [sql.Int, (bo += 10)], src: [V(4), b.row_source],
        ru: [sql.Int, norm(b.root_unit_id)], ri: [sql.Int, norm(b.root_item_id)], fu: [sql.Int, norm(b.fixed_unit_id)],
        md: [sql.TinyInt, Math.min(9, Math.max(1, Number(b.max_depth) || 9))], ig: [sql.Bit, bool(b.include_groups !== false && b.include_groups !== 0)],
        he: [sql.Bit, bool(b.hide_empty !== false && b.hide_empty !== 0)], st: [sql.Bit, bool(b.show_total !== false && b.show_total !== 0)], tl: [NV(100), norm(b.total_label)] }, tx);
    const bid = r.recordset[0].id;
    let co = 0;
    for (const c of b.cols || []) {
      await run(
        `INSERT dbo.report_col (block_id, col_key, header, group_header, col_type, measure_id, basis, item_id, channel_id, formula, fmt, decimals, is_kpi, sort_order)
         VALUES (@b, @k, @h, @g, @t, @m, @bs, @i, @ch, @f, @fmt, @dp, @kpi, @o)`,
        { b: [sql.Int, bid], k: [V(30), c.col_key], h: [NV(150), c.header], g: [NV(150), norm(c.group_header)], t: [V(7), c.col_type],
          m: [sql.Int, c.col_type === 'MEASURE' ? Number(c.measure_id) : null], bs: [V(6), c.col_type === 'MEASURE' ? c.basis : null],
          i: [sql.Int, norm(c.item_id)], ch: [sql.Int, norm(c.channel_id)], f: [NV(300), c.col_type === 'EXPR' ? c.formula : null],
          fmt: [V(7), ['NUMBER', 'PERCENT', 'DELTA'].includes(c.fmt) ? c.fmt : 'NUMBER'], dp: [sql.TinyInt, Math.min(6, Math.max(0, Number(c.decimals) || 0))],
          kpi: [sql.Bit, bool(c.is_kpi)], o: [sql.Int, (co += 10)] }, tx);
    }
    for (const o of b.overrides || []) {
      await run(`INSERT dbo.report_row_override (block_id, org_unit_id, item_id, label, is_hidden, sort_order) VALUES (@b, @u, @i, @l, @h, @s)`,
        { b: [sql.Int, bid], u: [sql.Int, norm(o.org_unit_id)], i: [sql.Int, norm(o.item_id)], l: [NV(200), norm(o.label)], h: [sql.Bit, bool(o.is_hidden)], s: [sql.Int, norm(o.sort_order)] }, tx);
    }
  }
}
async function loadFull(id) {
  const d = (await run('SELECT id, code, name, description, is_default, is_active, sort_order, CONVERT(VARCHAR(40), row_ver, 1) AS row_ver FROM dbo.report_def WHERE id = @i', { i: [sql.Int, id] })).recordset[0];
  if (!d) throw httpError(404, 'Không tìm thấy báo cáo');
  const [b, c, o] = await Promise.all([
    run('SELECT * FROM dbo.report_block WHERE report_id = @i ORDER BY sort_order, id', { i: [sql.Int, id] }),
    run('SELECT c.* FROM dbo.report_col c JOIN dbo.report_block b ON b.id = c.block_id WHERE b.report_id = @i ORDER BY c.sort_order, c.id', { i: [sql.Int, id] }),
    run('SELECT o.* FROM dbo.report_row_override o JOIN dbo.report_block b ON b.id = o.block_id WHERE b.report_id = @i', { i: [sql.Int, id] }),
  ]);
  d.blocks = b.recordset.map((x) => ({ ...x, cols: c.recordset.filter((y) => y.block_id === x.id), overrides: o.recordset.filter((y) => y.block_id === x.id) }));
  return d;
}
const measureIdSet = async (tx) => new Set((await run('SELECT id FROM dbo.measure', {}, tx)).recordset.map((r) => r.id));

router.get('/report-defs', wrap(async (_req, res) => {
  res.json((await run('SELECT id, code, name, description, is_default, is_active, sort_order FROM dbo.report_def ORDER BY is_default DESC, sort_order, id')).recordset);
}));
router.get('/report-defs/:id', wrap(async (req, res) => res.json(await loadFull(Number(req.params.id)))));
router.post('/report-defs', wrap(async (req, res) => {
  const id = await tran(async (tx) => {
    validateDef(req.body, await measureIdSet(tx));
    const d = req.body;
    if (d.is_default) await run('UPDATE dbo.report_def SET is_default = 0 WHERE is_default = 1', {}, tx);
    const r = await run(`INSERT dbo.report_def (code, name, description, is_default, created_by) OUTPUT inserted.id VALUES (@c, @n, @d, @df, @u)`,
      { c: [NV(40), d.code], n: [NV(200), d.name], d: [NV(500), norm(d.description)], df: [sql.Bit, bool(d.is_default)], u: [NV(100), req.user.username] }, tx);
    await saveBlocks(tx, r.recordset[0].id, d.blocks);
    await audit(tx, req.user, 'dbo.report_def', r.recordset[0].id, 'INSERT', null, d);
    return r.recordset[0].id;
  });
  res.status(201).json({ id });
}));
router.put('/report-defs/:id', wrap(async (req, res) => {
  const id = Number(req.params.id);
  await tran(async (tx) => {
    validateDef(req.body, await measureIdSet(tx));
    const d = req.body;
    // khóa lạc quan: nếu người khác lưu trước thì báo, không ghi đè mất thay đổi của họ
    const cur = (await run('SELECT CONVERT(VARCHAR(40), row_ver, 1) AS row_ver FROM dbo.report_def WITH (UPDLOCK) WHERE id = @i', { i: [sql.Int, id] }, tx)).recordset[0];
    if (!cur) throw httpError(404, 'Không tìm thấy báo cáo');
    if (d.row_ver && d.row_ver !== cur.row_ver) throw httpError(409, 'Báo cáo vừa được người khác chỉnh sửa. Tải lại trang rồi sửa tiếp.');
    const old = await loadFull(id);
    if (d.is_default) await run('UPDATE dbo.report_def SET is_default = 0 WHERE is_default = 1 AND id <> @i', { i: [sql.Int, id] }, tx);
    await run(`UPDATE dbo.report_def SET name = @n, description = @d, is_default = @df, is_active = @a, updated_at = SYSUTCDATETIME() WHERE id = @i`,
      { i: [sql.Int, id], n: [NV(200), d.name], d: [NV(500), norm(d.description)], df: [sql.Bit, bool(d.is_default)], a: [sql.Bit, d.is_active === false || d.is_active === 0 ? 0 : 1] }, tx);
    await run('DELETE FROM dbo.report_block WHERE report_id = @i', { i: [sql.Int, id] }, tx);   // cascade: cột + dòng đè
    await saveBlocks(tx, id, d.blocks);
    await audit(tx, req.user, 'dbo.report_def', id, 'UPDATE', old, d);
  });
  res.json({ ok: true });
}));
router.post('/report-defs/:id/clone', wrap(async (req, res) => {
  const src = await loadFull(Number(req.params.id));
  const code = String(req.body.code || '');
  const id = await tran(async (tx) => {
    const r = await run(`INSERT dbo.report_def (code, name, description, is_default, created_by) OUTPUT inserted.id VALUES (@c, @n, @d, 0, @u)`,
      { c: [NV(40), code], n: [NV(200), req.body.name || src.name + ' (bản sao)'], d: [NV(500), src.description], u: [NV(100), req.user.username] }, tx);
    await saveBlocks(tx, r.recordset[0].id, src.blocks);
    await audit(tx, req.user, 'dbo.report_def', r.recordset[0].id, 'INSERT', null, { clonedFrom: src.code, code });
    return r.recordset[0].id;
  });
  res.status(201).json({ id });
}));

/* ---------- tính lại tổng hợp + nhật ký ---------- */
// Đổi kế hoạch năm / đơn giá / tỷ giá / cây đơn vị thì bảng total cũ không còn đúng -> admin bấm "Tính lại".
router.post('/recalc', wrap(async (req, res) => {
  const year = Number(req.body.year);
  if (!Number.isInteger(year) || year < 2000 || year > 2100) throw httpError(400, 'Năm không hợp lệ');
  await tran(async (tx) => {
    await run('EXEC dbo.usp_total_refresh_year @y', { y: [sql.Int, year] }, tx);
    await audit(tx, req.user, 'dbo.total', year, 'RECALC', null, { year });
  });
  res.json({ ok: true });
}));
router.get('/audit', wrap(async (req, res) => {
  const limit = Math.min(500, Math.max(1, Number(req.query.limit) || 100));
  res.json((await run(`SELECT TOP (${limit}) id, table_name, pk_value, action, old_json, new_json, actor, created_at FROM dbo.audit_log
                       WHERE (@t IS NULL OR table_name = @t) ORDER BY id DESC`, { t: [NV(128), req.query.table || null] })).recordset);
}));

module.exports = router;
