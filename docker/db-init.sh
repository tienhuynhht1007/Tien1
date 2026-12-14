#!/bin/bash
# Chạy 1 lần: tạo DB VDU + schema + seed. Bỏ qua nếu DB đã có dữ liệu.
set -euo pipefail
sq() { /opt/mssql-tools18/bin/sqlcmd -C -S db -U sa -P "$DB_PASSWORD" -b -f 65001 "$@"; }

exists=$(sq -h -1 -W -Q "SET NOCOUNT ON; SELECT CASE WHEN OBJECT_ID('VDU.dbo.org_unit','U') IS NULL THEN 0 ELSE 1 END" | tr -d '[:space:]')
if [ "$exists" = "1" ]; then
  echo ">> Database VDU đã tồn tại, bỏ qua init."
  exit 0
fi

for f in 10_Schema 11_Procedures 12_Seed 13_Seed_Zip_Updates 20_Meta_Report 21_Seed_Report_Master; do
  echo ">> Chạy $f.sql"
  sq -i "/sql/$f.sql"
done
echo ">> Init database xong."
