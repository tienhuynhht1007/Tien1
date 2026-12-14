#!/bin/bash
set -uo pipefail
SQLCMD=/opt/mssql-tools18/bin/sqlcmd
sq() { "$SQLCMD" -C -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -b -f 65001 "$@"; }

/opt/mssql/bin/sqlservr &
pid=$!
trap 'kill -TERM $pid; wait $pid' TERM INT

for i in $(seq 1 60); do sq -Q "SELECT 1" >/dev/null 2>&1 && break; sleep 2; done

exists=$(sq -h -1 -W -Q "SET NOCOUNT ON; SELECT CASE WHEN OBJECT_ID('VDU.dbo.org_unit','U') IS NULL THEN 0 ELSE 1 END" 2>/dev/null | tr -d '[:space:]')
if [ "$exists" != "1" ]; then
  for f in 10_Schema 11_Procedures 12_Seed 13_Seed_Zip_Updates 20_Meta_Report 21_Seed_Report_Master; do
    echo ">> init $f.sql"
    sq -i "/sql/$f.sql" || { echo "!! lỗi ở $f.sql"; break; }
  done
  echo ">> init database xong"
else
  echo ">> VDU đã có dữ liệu, bỏ qua init"
fi
wait $pid
