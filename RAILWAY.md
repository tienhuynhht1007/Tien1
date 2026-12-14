# Deploy SQL Server và backend trên Railway, frontend trên Vercel

## 0. Docker trên máy tính

Docker Desktop và Docker Compose đã được cài đặt trên máy Windows này. Mở Docker Desktop và chờ đến khi Docker Engine chạy; kiểm tra bằng PowerShell:

```powershell
docker --version
docker compose version
docker info
```

Chạy ứng dụng local:

```powershell
Set-Location C:\SQLO1
docker compose up -d --build
docker compose ps
docker compose logs -f app
```

Ứng dụng mở tại `http://localhost:3001`; SQL Server local là `localhost,14333`.
Trước khi chạy, đặt `DB_PASSWORD`, `JWT_SECRET` (ít nhất 32 ký tự) và `ADMIN_PASSWORD` mạnh trong `.env`.

Trên máy này, volume cũ `sqlo1_sqldata` đang lỗi khởi tạo SQL Server. Không xóa volume cũ. Để chạy local với volume mới và giữ nguyên volume cũ, dùng cổng khác:

```powershell
$env:DB_PORT = "14334"
$env:APP_PORT = "3002"
docker compose -p sqlo1-new up -d --build
docker compose -p sqlo1-new ps
```

Mở `http://localhost:3002`. Dữ liệu SQL của stack mới được lưu trong volume `sqlo1-new_sqldata`; volume cũ vẫn còn nguyên để có thể kiểm tra/khôi phục.

## 1. Đẩy code lên GitHub

Repo gốc là thư mục có `Dockerfile`, `docker/`, `sql/`, `server/`, và `client/`.

## 2. Tạo service SQL Server trên Railway

1. Railway > New Project > Deploy from GitHub Repo > chọn repo.
2. Đặt tên service là `sqlserver`.
3. Trong Settings > Build, đặt Dockerfile Path là `docker/sqlserver/Dockerfile` (hoặc đặt biến `RAILWAY_DOCKERFILE_PATH=docker/sqlserver/Dockerfile`).
4. Thêm biến:
   - `MSSQL_SA_PASSWORD`: mật khẩu mạnh, ít nhất 8 ký tự, có chữ hoa, chữ thường và số.
   - `RAILWAY_RUN_UID=0`
5. Trong Settings > Volumes, tạo volume và mount tại `/var/opt/mssql`.
6. Không bật Public Networking cho SQL Server. Deploy và đợi log báo `init database xong`.

Volume là bắt buộc để dữ liệu database còn sau khi service restart/redeploy.

## 3. Tạo backend service trên Railway

1. Thêm service mới từ cùng GitHub repo, đặt tên `app`.
2. Dùng Dockerfile ở repo root (`Dockerfile`), không đặt Root Directory thành `server`.
3. Thêm biến môi trường:

   ```
   DB_SERVER=sqlserver.railway.internal
   DB_PORT=1433
   DB_NAME=VDU
   DB_AUTH=sql
   DB_USER=sa
   DB_PASSWORD=${{sqlserver.MSSQL_SA_PASSWORD}}
   DB_ENCRYPT=false
   JWT_SECRET=<chuỗi ngẫu nhiên ít nhất 32 ký tự>
   ADMIN_PASSWORD=<mật khẩu admin mạnh>
   CORS_ORIGIN=<URL frontend Vercel>
   ```

4. Trong Settings > Networking, chọn Generate Domain cho backend.
5. Kiểm tra `https://<domain-backend>/healthz` trả về `ok`.

Backend tạo tài khoản lần đầu khi khởi động. Lưu thông tin tài khoản được in trong Deploy Logs và đổi mật khẩu sau khi đăng nhập.

## 4. Deploy frontend lên Vercel

1. Import cùng GitHub repo vào Vercel.
2. Chọn Root Directory là `client`, framework Vite.
3. Trong Project Settings > Environment Variables, đặt:

   ```
   VITE_API_URL=https://<domain-backend-Railway>
   ```

   Không thêm dấu `/` ở cuối URL.

4. Deploy frontend, copy domain Vercel và cập nhật `CORS_ORIGIN` trên Railway bằng đúng origin, ví dụ `https://vdu.vercel.app` (không có dấu `/` cuối).
5. Redeploy backend sau khi sửa `CORS_ORIGIN`.

## Lưu ý bảo mật

- Không commit `.env`, `accounts.generated.txt` hoặc mật khẩu vào Git.
- Không public cổng SQL Server ra Internet; backend kết nối qua mạng private Railway.
- Dùng mật khẩu riêng, mạnh cho SQL `sa`, tài khoản admin và `JWT_SECRET`.
