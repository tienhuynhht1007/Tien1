const jwt = require('jsonwebtoken');
const { httpError } = require('./db');

const secret = () => {
  if (!process.env.JWT_SECRET || process.env.JWT_SECRET.length < 32) throw new Error('JWT_SECRET phải có ít nhất 32 ký tự');
  return process.env.JWT_SECRET;
};
const sign = (u) => jwt.sign(
  { id: u.id, role: u.user_role, orgUnitId: u.org_unit_id, username: u.username, fullName: u.full_name },
  secret(), { expiresIn: process.env.JWT_EXPIRES || '8h' });

function requireAuth(req, _res, next) {
  const m = /^Bearer (.+)$/.exec(req.headers.authorization || '');
  if (!m) return next(httpError(401, 'Chưa đăng nhập'));
  try { req.user = jwt.verify(m[1], secret()); next(); }
  catch { next(httpError(401, 'Phiên đăng nhập hết hạn')); }
}
const requireAdmin = (req, _res, next) =>
  req.user && req.user.role === 'ADMIN' ? next() : next(httpError(403, 'Chỉ admin được thực hiện'));

module.exports = { sign, requireAuth, requireAdmin };
