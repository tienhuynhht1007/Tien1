/* Tạo tài khoản: 1 admin chính + 1 tài khoản cho mỗi đơn vị báo cáo (username = mã đơn vị viết thường).
   Mật khẩu sinh ngẫu nhiên, in ra 1 lần và ghi vào accounts.generated.txt (đừng commit file này; đổi mật khẩu sau khi đăng nhập). */
require('dotenv').config();
const fs = require('fs');
const crypto = require('crypto');
const bcrypt = require('bcryptjs');
const { sql, run, getPool } = require('../src/db');

const pw = () => crypto.randomBytes(9).toString('base64url');
(async () => {
  const lines = [];
  const adminPw = process.env.ADMIN_PASSWORD || pw();
  const a = await run(`SELECT id, password_hash FROM dbo.app_user WHERE username = N'admin'`);
  if (!a.recordset.length) {
    await run(`INSERT dbo.app_user (username, full_name, password_hash, user_role, org_unit_id)
               SELECT N'admin', N'Quản trị hệ thống', @h, 'ADMIN', id FROM dbo.org_unit WHERE parent_id IS NULL`,
      { h: [sql.NVarChar(255), await bcrypt.hash(adminPw, 10)] });
    lines.push(`admin\t${adminPw}\tADMIN`);
  } else if (!a.recordset[0].password_hash) {
    await run(`UPDATE dbo.app_user SET password_hash = @h WHERE username = N'admin'`, { h: [sql.NVarChar(255), await bcrypt.hash(adminPw, 10)] });
    lines.push(`admin\t${adminPw}\tADMIN`);
  }
  const units = await run(`SELECT id, code, name FROM dbo.org_unit u WHERE is_reporting = 1 AND is_active = 1
                           AND NOT EXISTS (SELECT 1 FROM dbo.app_user x WHERE x.org_unit_id = u.id AND x.user_role = 'USER')`);
  for (const u of units.recordset) {
    const name = u.code.toLowerCase(), p = pw();
    await run(`INSERT dbo.app_user (username, full_name, password_hash, user_role, org_unit_id) VALUES (@n, @f, @h, 'USER', @o)`,
      { n: [sql.NVarChar(60), name], f: [sql.NVarChar(150), 'Tài khoản ' + u.name], h: [sql.NVarChar(255), await bcrypt.hash(p, 10)], o: [sql.Int, u.id] });
    lines.push(`${name}\t${p}\tUSER (${u.name})`);
  }
  if (!lines.length) console.log('Không có tài khoản mới cần tạo.');
  else {
    const out = 'username\tpassword\trole\n' + lines.join('\n') + '\n';
    fs.writeFileSync('accounts.generated.txt', out, { mode: 0o600 });
    console.log(out + '\n=> đã ghi accounts.generated.txt');
  }
  await (await getPool()).close();
})().catch((e) => { console.error(e); process.exit(1); });
