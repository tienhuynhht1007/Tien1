# Deploy: Somee (SQL) + Render (backend) + Vercel (frontend)

## 1. Somee – database
1. Dashboard > **MS SQL > Databases** > tạo database (ghi lại: Server/host, Database name, Login, Password).
2. Mở SSMS, kết nối tới host Somee bằng login trên, mở file `sql/somee/ALL_IN_ONE_somee.sql`, Execute.
3. Tạo tài khoản admin/đơn vị (chạy trên máy bạn, trỏ vào DB Somee):
   ```
   cd server
   cp .env.example .env     # DB_SERVER/DB_NAME/DB_USER/DB_PASSWORD = của Somee, DB_AUTH=sql, ADMIN_PASSWORD=...
   npm install
   npm run seed-users       # lưu mật khẩu in ra / accounts.generated.txt
   ```

## 2. Render – backend
New > **Blueprint** (đọc `render.yaml`) hoặc New > Web Service: Root Directory `server`,
Build `npm ci --omit=dev --ignore-scripts`, Start `node src/index.js`.
Env: DB_SERVER, DB_NAME, DB_USER, DB_PASSWORD, DB_AUTH=sql, DB_ENCRYPT=false, JWT_SECRET (>=32 ký tự),
CORS_ORIGIN=<URL Vercel>. Kiểm tra: `https://<app>.onrender.com/healthz` → `ok`.

## 3. Vercel – frontend
Import repo, **Root Directory = client**, Framework = Vite.
Env: `VITE_API_URL=https://<app>.onrender.com` (không có dấu `/` cuối). Deploy.
Sau đó quay lại Render đặt `CORS_ORIGIN` = URL Vercel và redeploy.
