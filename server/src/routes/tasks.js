/* API cho cả USER (chỉ task của đơn vị mình) và ADMIN (xem mọi task). Ghi dữ liệu chỉ khi task ở ASSIGNED/DRAFT/RETURNED và là USER của đơn vị đó. */
const express = require('express');
const { sql, run, tran, httpError } = require('../db');
const wrap = require('../wrap');
const { buildDashboard } = require('../dash');
const { validateRecordItems } = require('../form-config');
const router = express.Router();
const EDITABLE = ['ASSIGNED', 'DRAFT', 'RETURNED'];

router.get('/periods', wrap(async (req, res) => {
  const r = await run(
    `SELECT id, code, name, period_type, period_year, period_no, start_date, end_date, is_closed FROM dbo.period
     WHERE (@t IS NULL OR period_type = @t) AND (@y IS NULL OR period_year = @y) ORDER BY start_date, period_type`,
    { t: [sql.VarChar(7), req.query.type || null], y: [sql.SmallInt, req.query.year ? Number(req.query.year) : null] });
  res.json(r.recordset);
}));

router.get('/dashboard', wrap(async (req, res) => {
  res.json(await buildDashboard(Number(req.query.periodId), req.user, req.query.unitId));
}));

router.get('/tasks', wrap(async (req, res) => {
  const admin = req.user.role === 'ADMIN';
  const r = await run(
    `SELECT t.id, t.status, t.due_at, t.submitted_at, t.return_reason, u.code AS unit_code, u.name AS unit_name,
            f.name AS template_name, p.code AS period_code, p.name AS period_name, p.start_date, p.end_date,
            CASE WHEN t.status IN ('SUBMITTED','COMPLETED') THEN 0 WHEN t.due_at IS NOT NULL AND SYSUTCDATETIME() > t.due_at THEN 1 ELSE 0 END AS is_overdue
     FROM dbo.task t JOIN dbo.org_unit u ON u.id = t.org_unit_id JOIN dbo.form_template f ON f.id = t.template_id JOIN dbo.period p ON p.id = t.period_id
     WHERE (@all = 1 OR t.org_unit_id = @unit) AND (@p IS NULL OR t.period_id = @p) AND (@s IS NULL OR t.status = @s)
     ORDER BY p.start_date DESC, u.sort_order`,
    { all: [sql.Bit, admin], unit: [sql.Int, req.user.orgUnitId], p: [sql.Int, req.query.periodId ? Number(req.query.periodId) : null], s: [sql.VarChar(9), req.query.status || null] });
  res.json(r.recordset);
}));

async function loadTask(id, user) {
  const r = await run(
    `SELECT t.id, t.status, t.due_at, t.return_reason, t.org_unit_id, t.period_id, t.template_id,
            u.name AS unit_name, f.name AS template_name, p.code AS period_code, p.name AS period_name,
            p.start_date, p.end_date, p.period_year, p.is_closed
     FROM dbo.task t JOIN dbo.org_unit u ON u.id = t.org_unit_id JOIN dbo.form_template f ON f.id = t.template_id JOIN dbo.period p ON p.id = t.period_id
     WHERE t.id = @id`, { id: [sql.Int, id] });
  const t = r.recordset[0];
  if (!t || (user.role !== 'ADMIN' && t.org_unit_id !== user.orgUnitId)) throw httpError(404, 'Không tìm thấy báo cáo');
  return t;
}
const canEdit = (t, user) => user.role === 'USER' && t.org_unit_id === user.orgUnitId && EDITABLE.includes(t.status) && !t.is_closed;
async function startTask(t, user, tx) {
  if (t.status !== 'ASSIGNED') return;
  const updated = await run(`UPDATE dbo.task SET status = 'DRAFT', status_changed_at = SYSUTCDATETIME()
                             OUTPUT deleted.status AS from_status, inserted.status AS to_status
                             WHERE id = @id AND status = 'ASSIGNED'`, { id: [sql.Int, t.id] }, tx);
  if (!updated.recordset.length) return;
  await run(`INSERT dbo.task_log (task_id, action, from_status, to_status, actor)
             VALUES (@id, 'START', @from, @to, @actor)`,
    { id: [sql.Int, t.id], from: [sql.VarChar(9), updated.recordset[0].from_status], to: [sql.VarChar(9), updated.recordset[0].to_status],
      actor: [sql.NVarChar(100), user.username] }, tx);
}
const nextWeek = async (t) => (await run(
  `SELECT TOP 1 id FROM dbo.period WHERE period_type = 'WEEK' AND start_date = DATEADD(DAY, 7, @s)`, { s: [sql.Date, t.start_date] })).recordset[0];

router.get('/tasks/:id', wrap(async (req, res) => {
  const t = await loadTask(Number(req.params.id), req.user);
  const [fields, entries, records, months, nw] = await Promise.all([
    run(`SELECT f.id, f.section_code, f.section_name, f.field_kind, f.item_id, f.channel_id, f.measure_id, f.value_kind, f.period_rel,
                f.record_type, f.json_schema, f.is_required, i.name AS item_name, c.name AS channel_name, m.code AS measure_code, m.name AS measure_name, m.uom_code
         FROM dbo.form_field f LEFT JOIN dbo.item i ON i.id = f.item_id LEFT JOIN dbo.item c ON c.id = f.channel_id LEFT JOIN dbo.measure m ON m.id = f.measure_id
         WHERE f.template_id = @t ORDER BY f.sort_order, f.id`, { t: [sql.Int, t.template_id] }),
    run(`SELECT f.id AS field_id, e.period_id, e.num_value FROM dbo.form_field f
         JOIN dbo.entry e ON e.task_id = @id AND e.measure_id = f.measure_id AND e.item_key = f.item_key AND e.channel_key = f.channel_key AND e.value_kind = f.value_kind
         WHERE f.template_id = @t AND f.field_kind = 'CELL'`, { id: [sql.Int, t.id], t: [sql.Int, t.template_id] }),
    run(`SELECT form_field_id AS field_id, payload FROM dbo.record WHERE task_id = @id ORDER BY sort_order, id`, { id: [sql.Int, t.id] }),
    run(`SELECT TOP 6 id, code, name FROM dbo.period WHERE period_type = 'MONTH' AND start_date >= DATEFROMPARTS(YEAR(@s), MONTH(@s), 1) ORDER BY start_date`, { s: [sql.Date, t.start_date] }),
    nextWeek(t),
  ]);
  res.json({
    task: { ...t, next_period_id: nw ? nw.id : null, can_edit: canEdit(t, req.user) },
    fields: fields.recordset, entries: entries.recordset, months: months.recordset,
    records: records.recordset.map((r) => ({ field_id: r.field_id, data: JSON.parse(r.payload) })),
  });
}));

router.put('/tasks/:id/entries', wrap(async (req, res) => {
  const t = await loadTask(Number(req.params.id), req.user);
  if (!canEdit(t, req.user)) throw httpError(403, 'Báo cáo này không thể chỉnh sửa');
  const items = Array.isArray(req.body.items) ? req.body.items : [];
  if (items.length > 5000) throw httpError(400, 'Quá nhiều ô');
  const f = await run(`SELECT id, item_id, channel_id, measure_id, value_kind, period_rel FROM dbo.form_field WHERE template_id = @t AND field_kind = 'CELL'`, { t: [sql.Int, t.template_id] });
  const fieldMap = new Map(f.recordset.map((x) => [x.id, x]));
  const nw = await nextWeek(t);
  const months = new Set((await run(`SELECT id FROM dbo.period WHERE period_type = 'MONTH'`)).recordset.map((x) => x.id));

  await tran(async (tx) => {
    await startTask(t, req.user, tx);
    for (const it of items) {
      const fd = fieldMap.get(Number(it.fieldId));
      if (!fd) throw httpError(400, 'Ô nhập không thuộc biểu mẫu');
      const pid = Number(it.periodId);
      if (fd.period_rel === 'SELF' && pid !== t.period_id) throw httpError(400, 'Kỳ không hợp lệ');
      if (fd.period_rel === 'NEXT' && !(nw && pid === nw.id)) throw httpError(400, 'Chưa có kỳ kế tiếp');
      if (fd.period_rel === 'ANY' && !months.has(pid)) throw httpError(400, 'Kỳ (tháng) không hợp lệ');
      const key = {
        task: [sql.Int, t.id], item: [sql.Int, fd.item_id], chan: [sql.Int, fd.channel_id], meas: [sql.Int, fd.measure_id],
        period: [sql.Int, pid], vk: [sql.VarChar(10), fd.value_kind],
      };
      const raw = it.value;
      if (raw === null || raw === '' || raw === undefined) {
        await run(`DELETE FROM dbo.entry WHERE task_id = @task AND item_key = ISNULL(@item,0) AND channel_key = ISNULL(@chan,0)
                   AND measure_id = @meas AND period_id = @period AND value_kind = @vk`, key, tx);
        continue;
      }
      const v = Number(raw);
      if (!Number.isFinite(v) || Math.abs(v) >= 1e17) throw httpError(400, 'Giá trị không hợp lệ: ' + raw);
      await run(`MERGE dbo.entry AS t USING (SELECT @task AS task_id) s ON t.task_id = s.task_id AND t.item_key = ISNULL(@item,0) AND t.channel_key = ISNULL(@chan,0)
                 AND t.measure_id = @meas AND t.period_id = @period AND t.value_kind = @vk
                 WHEN MATCHED THEN UPDATE SET num_value = @val, updated_at = SYSUTCDATETIME()
                 WHEN NOT MATCHED THEN INSERT (task_id, item_id, channel_id, measure_id, period_id, value_kind, num_value)
                      VALUES (@task, @item, @chan, @meas, @period, @vk, @val);`,
        { ...key, val: [sql.Decimal(24, 6), v] }, tx);
    }
  });
  res.json({ ok: true });
}));

router.put('/tasks/:id/records', wrap(async (req, res) => {
  const t = await loadTask(Number(req.params.id), req.user);
  if (!canEdit(t, req.user)) throw httpError(403, 'Báo cáo này không thể chỉnh sửa');
  const lists = Array.isArray(req.body.lists) ? req.body.lists : [];
  const f = await run(`SELECT id, record_type, json_schema FROM dbo.form_field WHERE template_id = @t AND field_kind = 'LIST'`, { t: [sql.Int, t.template_id] });
  const fieldMap = new Map(f.recordset.map((x) => [x.id, x]));
  await tran(async (tx) => {
    await startTask(t, req.user, tx);
    for (const l of lists) {
      const fd = fieldMap.get(Number(l.fieldId));
      if (!fd) throw httpError(400, 'Danh sách không thuộc biểu mẫu');
      let schema = {};
      try { schema = fd.json_schema ? JSON.parse(fd.json_schema) : {}; }
      catch (_) { throw httpError(500, `Cấu hình danh sách ${fd.record_type} không hợp lệ`); }
      const rows = validateRecordItems(schema, l.items, schema.title || fd.record_type, { requireRequired: false });
      await run('DELETE FROM dbo.record WHERE task_id = @t AND form_field_id = @f', { t: [sql.Int, t.id], f: [sql.Int, fd.id] }, tx);
      let n = 0;
      for (const o of rows)
        await run('INSERT dbo.record (task_id, form_field_id, record_type, payload, sort_order) VALUES (@t, @f, @rt, @p, @o)',
          { t: [sql.Int, t.id], f: [sql.Int, fd.id], rt: [sql.VarChar(30), fd.record_type], p: [sql.NVarChar(sql.MAX), JSON.stringify(o)], o: [sql.Int, n++] }, tx);
    }
  });
  res.json({ ok: true });
}));

router.post('/tasks/:id/submit', wrap(async (req, res) => {
  const t = await loadTask(Number(req.params.id), req.user);
  if (!canEdit(t, req.user)) throw httpError(403, 'Báo cáo này không thể gửi');
  const fields = await run(
    `SELECT id, record_type, json_schema, is_required
     FROM dbo.form_field WHERE template_id = @template AND field_kind = 'LIST'`,
    { template: [sql.Int, t.template_id] });
  const records = await run(
    `SELECT form_field_id, payload FROM dbo.record WHERE task_id = @task`,
    { task: [sql.Int, t.id] });
  const recordsByField = new Map();
  for (const record of records.recordset) {
    if (!recordsByField.has(record.form_field_id)) recordsByField.set(record.form_field_id, []);
    try { recordsByField.get(record.form_field_id).push(JSON.parse(record.payload)); }
    catch (_) { throw httpError(500, `Dữ liệu danh sách ${record.form_field_id} không hợp lệ`); }
  }
  for (const field of fields.recordset) {
    let schema = {};
    try { schema = field.json_schema ? JSON.parse(field.json_schema) : {}; }
    catch (_) { throw httpError(500, `Cấu hình danh sách ${field.record_type} không hợp lệ`); }
    const items = recordsByField.get(field.id) || [];
    if (field.is_required && !items.length) {
      throw httpError(400, `Cần nhập ít nhất một dòng cho "${schema.title || field.record_type}"`);
    }
    validateRecordItems(schema, items, schema.title || field.record_type);
  }
  await run('EXEC dbo.usp_task_change_status @task_id = @id, @to_status = @s, @actor = @a',
    { id: [sql.Int, t.id], s: [sql.VarChar(9), 'SUBMITTED'], a: [sql.NVarChar(100), req.user.username] });
  res.json({ ok: true });
}));

module.exports = router;
