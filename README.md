# VDU – Báo cáo tuần (React + Node.js + SQL Server)

Hướng dẫn người dùng: [HUONG_DAN_SU_DUNG.md](./HUONG_DAN_SU_DUNG.md).
Hướng dẫn deploy SQL Server/backend lên Railway và frontend lên Vercel: [RAILWAY.md](./RAILWAY.md).

## 1. Database (SSMS, SQL Server 2016 SP1+)
Chạy theo thứ tự: `sql/10_Schema.sql` → `11_Procedures.sql` → `12_Seed.sql` → `13_Seed_Zip_Updates.sql` → **`20_Meta_Report.sql` → `21_Seed_Report_Master.sql`** (hai file mới, chỉ thêm, không xóa/sửa dữ liệu cũ; chạy lại an toàn)
Nếu chạy bằng `sqlcmd`, dùng tùy chọn `-f 65001` để giữ đúng tiếng Việt UTF-8.
Các truy vấn chỉ đọc để xem bảng, biểu mẫu, báo cáo, số liệu và lịch sử trạng thái có tại `khsac/00_Xem_Database.sql`.

## 2. Backend
```
cd server
copy .env.example .env      # sửa DB_*, đặt JWT_SECRET >= 32 ký tự
# Nếu SQL Server dùng Windows Authentication: đặt DB_AUTH=windows trong .env
npm install
npm run seed-users          # tạo admin + 1 tài khoản/đơn vị, in mật khẩu ngẫu nhiên 1 lần (accounts.generated.txt)
npm start                   # http://localhost:3001
```
## 3. Frontend
```
cd client
npm install
npm run dev                 # http://localhost:5173 (proxy /api -> :3001)
npm run build               # ra client/dist, backend tự phục vụ khi có dist
```
## Phân quyền
- **ADMIN** (`admin`): dashboard theo dõi tiến độ/chi tiết, giao/duyệt/trả báo cáo, thiết kế biểu mẫu mới, quản lý tài khoản.
- **USER** (mỗi đơn vị 1 tài khoản, username = mã đơn vị viết thường, vd `bmt`): chỉ thấy và nhập báo cáo của đơn vị mình; kiểm quyền ở backend (không chỉ ẩn nút).

## Quy trình
Admin chọn tháng/năm và kỳ → *Giao & duyệt* → Giao (hạn nộp) → đơn vị nhập, Lưu nháp, Gửi → số liệu chính thức được tổng hợp → Admin xem Dashboard/chi tiết, Duyệt hoặc Trả lại (kèm lý do).
- Khi giao biểu mẫu, ADMIN có thể chọn **tất cả đơn vị báo cáo** hoặc giao riêng cho một đơn vị; biểu mẫu gắn sẵn với đơn vị chỉ giao được cho đơn vị đó.

## Ghi chú
- Tài khoản đơn vị có thêm tab **Dashboard đơn vị** (chỉ số liệu của đơn vị mình).
- Dashboard mặc định mở tuần hiện tại. Số thực hiện chỉ tổng hợp từ task đã gửi/duyệt; bản nháp hoặc bị trả lại chưa được cộng. Kế hoạch tuần tới được tổng hợp riêng ở tab **Kế hoạch tuần tới**, không trộn với số thực hiện.
- `sql/12_Seed.sql` không nạp số liệu kinh doanh/kế hoạch mẫu. Chạy lại seed sẽ dọn các task mẫu cũ và làm mới total 2026, không xóa dữ liệu do người dùng tạo.
- `sql/12_Seed.sql` nạp danh mục, biểu mẫu, danh sách JSON và công thức chỉ tiêu từ bộ dữ liệu MySQL sang cấu trúc SQL Server hiện tại; `task_log` lưu các lần giao, bắt đầu, gửi, duyệt và trả báo cáo. Tỷ giá và đơn giá phải được khai báo bằng dữ liệu thực tế trước khi dùng các chỉ tiêu quy đổi.
- `sql/13_Seed_Zip_Updates.sql` chuyển các đơn vị/phòng ban còn thiếu, biểu mẫu tuần Tây Ninh/phòng ban và kế hoạch năm 2026 từ ZIP vào cấu trúc SQL Server hiện tại; chạy sau `12_Seed.sql`. Các file SQL MySQL trong ZIP không chạy trực tiếp trên SQL Server. Script này có thể chạy lại và không xóa task/entry người dùng.
- Bản chuyển đổi giữ theo mô hình `form_field` / `entry` / `record` đang được ứng dụng hỗ trợ; procedure MySQL và các công thức/bố cục dòng đặc thù của workbook không được chạy hoặc chuyển nguyên trạng.
- Admin có thể giao biểu mẫu theo tuần/tháng/quý/năm từ cùng màn hình **Giao & duyệt báo cáo**. Biểu mẫu năm dùng bộ chọn **Năm kế hoạch** và được gắn nhãn **Giao kế hoạch năm**; task năm cũng hiện trong danh sách đơn vị.
- Admin có thể tạo biểu mẫu theo kỳ năm; các ô số liệu kế hoạch năm được lưu trong cùng mô hình `form_field` / `entry` và giao theo từng năm.
- Biểu mẫu dạng danh sách hiển thị cả trường tùy chọn và hỗ trợ lựa chọn enum theo JSON schema.
- Admin có thể tạo biểu mẫu mới gồm ô số liệu và bảng chi tiết có cột tùy chọn; các biểu mẫu dùng chung bảng `form_template` / `form_field` / `entry` / `record`, không tạo bảng SQL theo từng mẫu. Cấu hình mới được giữ nguyên; dùng mã mới cho phiên bản điều chỉnh.
- Tab **Công việc & chi tiết** theo dõi hạn nộp, trạng thái, dòng chi tiết và các chỉ tiêu số do Admin tạo trong tháng đã chọn; số nháp không được cộng vào tổng chỉ tiêu.
- Màn hình giao báo cáo tự chuyển tuần/tháng/quý/năm theo loại biểu mẫu đã chọn.
- Đổi quy ước tuần → tháng: `EXEC dbo.usp_period_generate 2026, 'START'` (hoặc `'MAJORITY'`), mặc định `'END'`.


## Dashboard theo cấu hình (bản v2)
- Dashboard **không còn mã chỉ tiêu viết cứng**: định nghĩa nằm ở `report_def` / `report_block` / `report_col`; backend `report-engine.js` dựng bảng từ định nghĩa + bảng `total`.
- Admin vào **Thiết kế dashboard** để thêm khối / cột (chọn chỉ tiêu, loại số: tuần – lũy kế – cùng kỳ – kế hoạch, lọc loại hình / mặt hàng, cột tính `ytd / plan`, cột KPI) — lưu xong dashboard đổi ngay.
- Admin vào **Danh mục** để thêm đơn vị, mặt hàng, loại hình, chỉ tiêu (chỉ thêm DÒNG, không thêm bảng). Mọi thay đổi ghi `audit_log`; danh mục chỉ "ngưng dùng", không xóa cứng.
- Chuỗi làm việc cho 1 chỉ tiêu mới: Danh mục → Chỉ tiêu (tạo) → Thiết kế biểu mẫu (đưa vào mẫu cho đơn vị nhập) → Thiết kế dashboard (thêm cột) → Giao báo cáo.
- Kiểm thử: `cd server && npm run test:report` (không cần SQL Server).
- Toàn vẹn thêm ở DB: khóa kỳ chặn sửa số liệu, lịch sử sửa số (`entry_history`), chống vòng lặp cây đơn vị / hàng hóa, ràng buộc công thức cột.
