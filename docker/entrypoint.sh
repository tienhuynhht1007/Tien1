#!/bin/sh
# Chờ DB sẵn sàng, tạo admin + tài khoản đơn vị nếu chưa có (idempotent), rồi chạy server.
cd /data
i=0
until node /app/server/scripts/seed-users.js; do
  i=$((i+1)); [ "$i" -ge 40 ] && { echo "Không kết nối được DB"; exit 1; }
  echo "DB chưa sẵn sàng, thử lại ($i)..."; sleep 5
done
cd /app/server
exec node src/index.js
