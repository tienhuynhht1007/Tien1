/* Ghi nhật ký thay đổi danh mục / định nghĩa dashboard. Gọi trong cùng transaction với thay đổi để không lệch. */
const { sql, run } = require('./db');
const json = (o) => (o == null ? null : JSON.stringify(o));
async function audit(tx, user, table, pk, action, oldObj, newObj) {
  await run(
    `INSERT dbo.audit_log (table_name, pk_value, action, old_json, new_json, actor) VALUES (@t, @pk, @a, @o, @n, @u)`,
    { t: [sql.NVarChar(128), table], pk: [sql.NVarChar(60), pk == null ? null : String(pk)], a: [sql.VarChar(10), action],
      o: [sql.NVarChar(sql.MAX), json(oldObj)], n: [sql.NVarChar(sql.MAX), json(newObj)], u: [sql.NVarChar(100), user && user.username] }, tx);
}
module.exports = { audit };
