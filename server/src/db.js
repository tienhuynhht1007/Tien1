const windowsAuth = process.env.DB_AUTH === 'windows';
const sql = require(windowsAuth ? 'mssql/msnodesqlv8' : 'mssql');
let pool;
async function getPool() {
  if (!pool) {
    const config = {
      server: process.env.DB_SERVER, port: Number(process.env.DB_PORT || 1433),
      database: process.env.DB_NAME || 'VDU',
      options: {
        encrypt: process.env.DB_ENCRYPT === 'true',
        trustServerCertificate: true,
        ...(windowsAuth ? { trustedConnection: true } : {}),
      },
      pool: { max: 10, min: 0, idleTimeoutMillis: 30000 },
    };
    if (windowsAuth) config.driver = process.env.DB_DRIVER || 'ODBC Driver 17 for SQL Server';
    else {
      config.user = process.env.DB_USER;
      config.password = process.env.DB_PASSWORD;
    }
    pool = await new sql.ConnectionPool(config).connect();
  }
  return pool;
}
/** run(text, { name: [sql.Int, 5] }, transaction?) -> mssql result */
async function run(text, params = {}, tx) {
  const req = tx ? new sql.Request(tx) : (await getPool()).request();
  for (const [k, [t, v]] of Object.entries(params)) req.input(k, t, v);
  return req.query(text);
}
async function tran(fn) {
  const t = new sql.Transaction(await getPool());
  await t.begin();
  try { const r = await fn(t); await t.commit(); return r; }
  catch (e) { try { await t.rollback(); } catch (_) {} throw e; }
}
const httpError = (status, message) => Object.assign(new Error(message), { status });
module.exports = { sql, getPool, run, tran, httpError };
