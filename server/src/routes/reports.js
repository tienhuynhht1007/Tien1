/* Dashboard theo định nghĩa: mọi người dùng đã đăng nhập. ADMIN thấy toàn công ty, USER chỉ thấy đơn vị mình (kiểm ở engine). */
const express = require('express');
const { run } = require('../db');
const wrap = require('../wrap');
const { loadReport } = require('../report-engine');
const router = express.Router();

router.get('/reports', wrap(async (_req, res) => {
  res.json((await run(`SELECT code, name, description, is_default FROM dbo.report_def WHERE is_active = 1 ORDER BY is_default DESC, sort_order, id`)).recordset);
}));
router.get('/reports/:code', wrap(async (req, res) => {
  res.json(await loadReport(req.params.code, Number(req.query.periodId), req.user));
}));
module.exports = router;
