const express = require('express');
const bcrypt = require('bcryptjs');
const { sql, run, httpError } = require('../db');
const { sign, requireAuth } = require('../auth');
const wrap = require('../wrap');
const router = express.Router();

// giới hạn thử mật khẩu: 8 lần sai / 15 phút cho mỗi (ip + username)
const fails = new Map();
const WINDOW = 15 * 60 * 1000, MAX = 8;
function blocked(key) {
  const f = fails.get(key);
  if (!f) return false;
  if (Date.now() - f.t > WINDOW) { fails.delete(key); return false; }
  return f.n >= MAX;
}
function fail(key) {
  const f = fails.get(key);
  if (!f || Date.now() - f.t > WINDOW) fails.set(key, { n: 1, t: Date.now() }); else f.n++;
}

router.post('/login', wrap(async (req, res) => {
  const username = String(req.body.username || '').trim();
  const password = String(req.body.password || '');
  if (!username || !password) throw httpError(400, 'Nhập tên đăng nhập và mật khẩu');
  const key = req.ip + '|' + username.toLowerCase();
  if (blocked(key)) throw httpError(429, 'Đăng nhập sai quá nhiều lần, thử lại sau 15 phút');
  const r = await run(
    `SELECT u.id, u.username, u.full_name, u.user_role, u.org_unit_id, u.password_hash, u.is_active, o.name AS unit_name, o.code AS unit_code
     FROM dbo.app_user u JOIN dbo.org_unit o ON o.id = u.org_unit_id WHERE u.username = @u`,
    { u: [sql.NVarChar(60), username] });
  const u = r.recordset[0];
  const ok = u && u.is_active && u.password_hash && (await bcrypt.compare(password, u.password_hash));
  if (!ok) { fail(key); throw httpError(401, 'Sai tên đăng nhập hoặc mật khẩu'); }
  fails.delete(key);
  res.json({ token: sign(u), user: { id: u.id, username: u.username, fullName: u.full_name, role: u.user_role, orgUnitId: u.org_unit_id, unitName: u.unit_name, unitCode: u.unit_code } });
}));

router.post('/change-password', requireAuth, wrap(async (req, res) => {
  const { oldPassword = '', newPassword = '' } = req.body;
  if (newPassword.length < 8) throw httpError(400, 'Mật khẩu mới tối thiểu 8 ký tự');
  const r = await run('SELECT password_hash FROM dbo.app_user WHERE id = @id', { id: [sql.Int, req.user.id] });
  const h = r.recordset[0] && r.recordset[0].password_hash;
  if (!h || !(await bcrypt.compare(oldPassword, h))) throw httpError(400, 'Mật khẩu cũ không đúng');
  await run('UPDATE dbo.app_user SET password_hash = @h WHERE id = @id',
    { h: [sql.NVarChar(255), await bcrypt.hash(newPassword, 10)], id: [sql.Int, req.user.id] });
  res.json({ ok: true });
}));

module.exports = router;
