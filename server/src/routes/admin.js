/* API chỉ dành cho ADMIN chính: dashboard tổng hợp, giao/duyệt báo cáo, quản lý tài khoản các công ty. */
const express = require('express');
const crypto = require('crypto');
const bcrypt = require('bcryptjs');
const { sql, run, tran, httpError } = require('../db');
const wrap = require('../wrap');
const { normalizeTemplatePayload } = require('../form-config');
const router = express.Router();

const newPassword = () => crypto.randomBytes(9).toString('base64url');

router.get('/units', wrap(async (_req, res) => {
  res.json((await run('SELECT id, parent_id, code, name, unit_type, is_reporting, sort_order, is_active FROM dbo.org_unit ORDER BY sort_order, id')).recordset);
}));
router.get('/oversight', wrap(async (req, res) => {
  const month = String(req.query.month || '');
  const match = /^(\d{4})-(\d{2})$/.exec(month);
  const year = match ? Number(match[1]) : 0;
  const monthNo = match ? Number(match[2]) : 0;
  if (!match || year < 1901 || year > 9998 || monthNo < 1 || monthNo > 12) {
    throw httpError(400, 'Tháng báo cáo không hợp lệ');
  }
  const monthStart = new Date(Date.UTC(year, monthNo - 1, 1));
  const monthEnd = new Date(Date.UTC(year, monthNo, 0));
  const params = { start: [sql.Date, monthStart], end: [sql.Date, monthEnd] };
  const [tasks, records, metrics] = await Promise.all([
    run(
      `SELECT t.id, t.status, t.due_at, t.submitted_at, t.return_reason,
              u.id AS unit_id, u.code AS unit_code, u.name AS unit_name,
              f.code AS template_code, f.name AS template_name, f.period_type,
              p.id AS period_id, p.code AS period_code, p.name AS period_name, p.start_date, p.end_date,
              CASE WHEN t.status IN ('SUBMITTED','COMPLETED') THEN 0
                   WHEN t.due_at IS NOT NULL AND SYSUTCDATETIME() > t.due_at THEN 1 ELSE 0 END AS is_overdue
       FROM dbo.task t
       JOIN dbo.org_unit u ON u.id = t.org_unit_id
       JOIN dbo.form_template f ON f.id = t.template_id
       JOIN dbo.period p ON p.id = t.period_id
       WHERE f.period_type <> 'YEAR' AND p.start_date <= @end AND p.end_date >= @start
       ORDER BY p.start_date DESC, u.sort_order, f.name`,
      params),
    run(
      `SELECT r.id AS record_id, t.id AS task_id, t.status, u.id AS unit_id, u.name AS unit_name,
              f.name AS template_name, p.name AS period_name, p.start_date,
              ff.section_name, ff.record_type, ff.json_schema, r.payload, r.sort_order
       FROM dbo.record r
       JOIN dbo.task t ON t.id = r.task_id
       JOIN dbo.org_unit u ON u.id = t.org_unit_id
       JOIN dbo.form_template f ON f.id = t.template_id
       JOIN dbo.period p ON p.id = t.period_id
       JOIN dbo.form_field ff ON ff.id = r.form_field_id
       WHERE f.period_type <> 'YEAR' AND p.start_date <= @end AND p.end_date >= @start
       ORDER BY p.start_date DESC, u.sort_order, ff.sort_order, r.sort_order, r.id`,
      params),
    run(
      `WITH source AS (
         SELECT t.org_unit_id AS source_unit_id, ff.id AS field_id, ff.section_name,
                f.name AS template_name, m.id AS measure_id, m.name AS measure_name, m.uom_code,
                SUM(e.num_value) AS value, COUNT(DISTINCT t.id) AS source_tasks
         FROM dbo.entry e
         JOIN dbo.task t ON t.id = e.task_id AND t.status IN ('SUBMITTED','COMPLETED')
         JOIN dbo.form_template f ON f.id = t.template_id
         JOIN dbo.period p ON p.id = t.period_id
         JOIN dbo.form_field ff ON ff.template_id = t.template_id AND ff.measure_id = e.measure_id AND ff.field_kind = 'CELL'
         JOIN dbo.measure m ON m.id = e.measure_id AND LEFT(m.code, 7) = N'CUSTOM_'
         WHERE f.period_type <> 'YEAR' AND p.start_date <= @end AND p.end_date >= @start AND e.value_kind = 'ACTUAL'
         GROUP BY t.org_unit_id, ff.id, ff.section_name, f.name, m.id, m.name, m.uom_code
       ),
       org_tree AS (
         SELECT id AS ancestor_id, id AS descendant_id FROM dbo.org_unit
         UNION ALL
         SELECT tree.ancestor_id, child.id FROM org_tree tree JOIN dbo.org_unit child ON child.parent_id = tree.descendant_id
       )
       SELECT unit.id AS unit_id, unit.name AS unit_name, source.template_name, source.section_name,
              source.measure_id, source.measure_name, source.uom_code, SUM(source.value) AS value,
              SUM(source.source_tasks) AS source_tasks
       FROM source
       JOIN org_tree tree ON tree.descendant_id = source.source_unit_id
       JOIN dbo.org_unit unit ON unit.id = tree.ancestor_id
       GROUP BY unit.id, unit.name, unit.sort_order, source.template_name, source.section_name,
                source.field_id, source.measure_id, source.measure_name, source.uom_code
       ORDER BY unit.sort_order, source.template_name, source.field_id
       OPTION (MAXRECURSION 100)`,
      params),
  ]);
  const details = records.recordset.map((record) => {
    let schema = {};
    let payload;
    try {
      schema = record.json_schema ? JSON.parse(record.json_schema) : {};
      payload = JSON.parse(record.payload);
    } catch (_) {
      throw httpError(500, `Dữ liệu chi tiết của báo cáo ${record.task_id} không hợp lệ`);
    }
    if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
      throw httpError(500, `Dữ liệu chi tiết của báo cáo ${record.task_id} không hợp lệ`);
    }
    const properties = schema.properties || {};
    const values = Object.entries(payload)
      .filter(([, value]) => value !== null && value !== undefined && String(value).trim() !== '')
      .map(([key, value]) => ({ key, label: properties[key]?.title || key, value }));
    return { ...record, values };
  });
  res.json({ month, tasks: tasks.recordset, details, metrics: metrics.recordset });
}));
router.post('/periods/ensure', wrap(async (req, res) => {
  const year = Number(req.body.year);
  if (!Number.isInteger(year) || year < 1901 || year > 9998) throw httpError(400, 'Năm báo cáo không hợp lệ');
  const existing = (await run(
    `SELECT COUNT(CASE WHEN period_type = 'YEAR' THEN 1 END) AS year_count,
            COUNT(CASE WHEN period_type = 'QUARTER' THEN 1 END) AS quarter_count,
            COUNT(CASE WHEN period_type = 'MONTH' THEN 1 END) AS month_count,
            COUNT(CASE WHEN period_type = 'WEEK' THEN 1 END) AS week_count
     FROM dbo.period WHERE period_year = @y`, { y: [sql.Int, year] })).recordset[0];
  if (existing.year_count !== 1 || existing.quarter_count !== 4 || existing.month_count !== 12 || existing.week_count < 52 || existing.week_count > 53) {
    await run("EXEC dbo.usp_period_generate @year = @y, @week_anchor = 'END'", { y: [sql.Int, year] });
  }
  res.json({ ok: true, year });
}));
router.get('/templates', wrap(async (_req, res) => {
  res.json((await run(`SELECT t.id, t.code, t.name, t.period_type, t.org_unit_id
                       FROM dbo.form_template t
                       WHERE t.status = 'ACTIVE'
                         AND EXISTS (SELECT 1 FROM dbo.form_field f WHERE f.template_id = t.id)
                       ORDER BY t.code`)).recordset);
}));
router.post('/templates', wrap(async (req, res) => {
  const template = normalizeTemplatePayload(req.body);
  const duplicate = await run('SELECT 1 FROM dbo.form_template WHERE code = @code',
    { code: [sql.NVarChar(50), template.code] });
  if (duplicate.recordset.length) throw httpError(409, 'Mã biểu mẫu đã tồn tại; hãy tạo biểu mẫu mới với mã khác');

  try {
    const created = await tran(async (tx) => {
      const inserted = await run(
        `INSERT dbo.form_template (code, name, period_type, version_no, status)
         OUTPUT inserted.id
         VALUES (@code, @name, @periodType, 1, 'ACTIVE')`,
        { code: [sql.NVarChar(50), template.code], name: [sql.NVarChar(200), template.name],
          periodType: [sql.VarChar(7), template.periodType] }, tx);
      const templateId = inserted.recordset[0].id;

      for (const field of template.fields) {
        if (field.kind === 'NUMBER') {
          const measure = await run(
            `INSERT dbo.measure (code, name, uom_code, value_nature, agg_method, calc_mode, sort_order, is_active)
             OUTPUT inserted.id
             VALUES (@code, @name, @unit, 'FLOW', 'SUM', 'INPUT', @sort, 1)`,
            { code: [sql.NVarChar(50), `CUSTOM_${templateId}_${field.index + 1}`],
              name: [sql.NVarChar(200), field.label], unit: [sql.VarChar(20), field.unit || null],
              sort: [sql.Int, field.index] }, tx);
          await run(
            `INSERT dbo.form_field (template_id, section_code, section_name, field_kind, measure_id, value_kind, period_rel, is_required, sort_order)
             VALUES (@templateId, @sectionCode, @sectionName, 'CELL', @measureId, 'ACTUAL', 'SELF', @required, @sort)`,
            { templateId: [sql.Int, templateId], sectionCode: [sql.NVarChar(50), field.sectionCode],
              sectionName: [sql.NVarChar(250), field.sectionName], measureId: [sql.Int, measure.recordset[0].id],
              required: [sql.Bit, field.required], sort: [sql.Int, field.index] }, tx);
        } else {
          await run(
            `INSERT dbo.form_field (template_id, section_code, section_name, field_kind, record_type, json_schema, is_required, sort_order)
             VALUES (@templateId, @sectionCode, @sectionName, 'LIST', @recordType, @schema, @required, @sort)`,
            { templateId: [sql.Int, templateId], sectionCode: [sql.NVarChar(50), field.sectionCode],
              sectionName: [sql.NVarChar(250), field.sectionName], recordType: [sql.VarChar(30), `CUSTOM_${templateId}_${field.index + 1}`],
              schema: [sql.NVarChar(sql.MAX), field.jsonSchema], required: [sql.Bit, field.required],
              sort: [sql.Int, field.index] }, tx);
        }
      }
      return templateId;
    });
    res.status(201).json({ id: created, code: template.code, name: template.name, versionNo: 1, fieldCount: template.fields.length });
  } catch (error) {
    if (error.number === 2601 || error.number === 2627) throw httpError(409, 'Mã biểu mẫu đã tồn tại; hãy tạo biểu mẫu mới với mã khác');
    throw error;
  }
}));

/* ---------- giao việc & duyệt ---------- */
router.post('/tasks/assign', wrap(async (req, res) => {
  const { templateCode, periodCode, dueAt, unitCode } = req.body;
  if (!templateCode || !periodCode) throw httpError(400, 'Thiếu biểu mẫu hoặc kỳ');
  if (unitCode != null && typeof unitCode !== 'string') throw httpError(400, 'Đơn vị nhận không hợp lệ');
  const due = dueAt ? new Date(dueAt) : null;
  if (due && isNaN(due)) throw httpError(400, 'Hạn nộp không hợp lệ');
  const r = await run('EXEC dbo.usp_task_assign @template_code = @t, @period_code = @p, @due_at = @d, @actor = @a, @unit_code = @u',
    { t: [sql.NVarChar(50), templateCode], p: [sql.NVarChar(20), periodCode], d: [sql.DateTime2(0), due],
      a: [sql.NVarChar(100), req.user.username], u: [sql.NVarChar(30), unitCode || null] });
  res.json(r.recordset[0]);
}));
for (const [path, to] of [['complete', 'COMPLETED'], ['return', 'RETURNED']]) {
  router.post(`/tasks/:id/${path}`, wrap(async (req, res) => {
    if (to === 'RETURNED' && !String(req.body.reason || '').trim()) throw httpError(400, 'Nhập lý do trả lại');
    await run('EXEC dbo.usp_task_change_status @task_id = @id, @to_status = @s, @actor = @a, @reason = @r',
      { id: [sql.Int, Number(req.params.id)], s: [sql.VarChar(9), to], a: [sql.NVarChar(100), req.user.username], r: [sql.NVarChar(500), req.body.reason || null] });
    res.json({ ok: true });
  }));
}

/* ---------- tài khoản ---------- */
router.get('/users', wrap(async (_req, res) => {
  res.json((await run(`SELECT u.id, u.username, u.full_name, u.email, u.user_role, u.org_unit_id, o.name AS unit_name, u.is_active,
                              CASE WHEN u.password_hash IS NULL THEN 0 ELSE 1 END AS has_password
                       FROM dbo.app_user u JOIN dbo.org_unit o ON o.id = u.org_unit_id ORDER BY u.user_role, o.sort_order, u.username`)).recordset);
}));
router.post('/users', wrap(async (req, res) => {
  const { username, fullName, email, role = 'USER', orgUnitId } = req.body;
  if (!/^[a-z0-9._-]{3,60}$/i.test(username || '')) throw httpError(400, 'Tên đăng nhập 3-60 ký tự (chữ, số, . _ -)');
  if (!fullName || !orgUnitId) throw httpError(400, 'Thiếu họ tên hoặc đơn vị');
  if (!['ADMIN', 'USER'].includes(role)) throw httpError(400, 'Vai trò không hợp lệ');
  const exists = await run('SELECT 1 FROM dbo.app_user WHERE username = @u', { u: [sql.NVarChar(60), username] });
  if (exists.recordset.length) throw httpError(409, 'Tên đăng nhập đã tồn tại');
  const pw = newPassword();
  await run(`INSERT dbo.app_user (username, full_name, email, password_hash, user_role, org_unit_id) VALUES (@u, @n, @e, @h, @r, @o)`,
    { u: [sql.NVarChar(60), username], n: [sql.NVarChar(150), fullName], e: [sql.NVarChar(150), email || null], h: [sql.NVarChar(255), await bcrypt.hash(pw, 10)], r: [sql.VarChar(5), role], o: [sql.Int, Number(orgUnitId)] });
  res.status(201).json({ username, password: pw });   // chỉ hiện 1 lần
}));
router.patch('/users/:id', wrap(async (req, res) => {
  const id = Number(req.params.id);
  const { fullName, email, isActive } = req.body;
  if (id === req.user.id && isActive === false) throw httpError(400, 'Không thể tự khóa tài khoản của mình');
  await run(`UPDATE dbo.app_user SET full_name = COALESCE(@n, full_name), email = COALESCE(@e, email), is_active = COALESCE(@a, is_active) WHERE id = @id`,
    { n: [sql.NVarChar(150), fullName ?? null], e: [sql.NVarChar(150), email ?? null], a: [sql.Bit, isActive ?? null], id: [sql.Int, id] });
  res.json({ ok: true });
}));
router.post('/users/:id/reset-password', wrap(async (req, res) => {
  const pw = newPassword();
  const r = await run('UPDATE dbo.app_user SET password_hash = @h OUTPUT inserted.username WHERE id = @id',
    { h: [sql.NVarChar(255), await bcrypt.hash(pw, 10)], id: [sql.Int, Number(req.params.id)] });
  if (!r.recordset.length) throw httpError(404, 'Không có tài khoản');
  res.json({ username: r.recordset[0].username, password: pw });
}));

module.exports = router;
