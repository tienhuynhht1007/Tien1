require('dotenv').config();
const path = require('path');
const fs = require('fs');
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const { requireAuth, requireAdmin } = require('./auth');

const app = express();
app.disable('x-powered-by');
app.use(helmet({ contentSecurityPolicy: false }));
app.use(cors({ origin: process.env.CORS_ORIGIN ? process.env.CORS_ORIGIN.split(',') : true }));
app.use(express.json({ limit: '2mb' }));

app.get('/healthz', (_req, res) => res.send('ok'));
app.use('/api/auth', require('./routes/auth'));
app.use('/api', requireAuth, require('./routes/tasks'));
app.use('/api', requireAuth, require('./routes/reports'));
app.use('/api/admin', requireAuth, requireAdmin, require('./routes/admin'));
app.use('/api/admin', requireAuth, requireAdmin, require('./routes/catalog'));

const dist = path.join(__dirname, '..', '..', 'client', 'dist');
if (fs.existsSync(dist)) {
  app.use(express.static(dist));
  app.get(/^\/(?!api).*/, (_req, res) => res.sendFile(path.join(dist, 'index.html')));
}

// SQL THROW 50xxx / RAISERROR (trigger) -> 400 với thông điệp tiếng Việt từ procedure
app.use((err, _req, res, _next) => {
  const SQL_MSG = { 2627: 'Mã đã tồn tại, hãy dùng mã khác', 2601: 'Mã đã tồn tại, hãy dùng mã khác', 547: 'Dữ liệu vi phạm ràng buộc hoặc đang được nơi khác sử dụng', 515: 'Thiếu dữ liệu bắt buộc', 8152: 'Dữ liệu nhập quá dài' };
  const status = err.status || (SQL_MSG[err.number] || (err.number >= 50000 && err.number < 60000) ? 400 : 500);
  if (status === 500) console.error(err);
  res.status(status).json({ error: status === 500 ? 'Lỗi máy chủ' : (err.status ? err.message : SQL_MSG[err.number] || err.message) });
});

const port = Number(process.env.PORT || 3000);
app.listen(port, () => console.log(`VDU server: http://localhost:${port}`));
