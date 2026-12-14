# Hướng dẫn sử dụng VDU

Tài liệu này mô tả các chức năng đang có trong ứng dụng và ghi rõ các giới hạn hiện tại để người dùng không nhầm dữ liệu đã nhập với dữ liệu đã được tổng hợp.

## Luồng làm việc

1. **Admin giao báo cáo** cho một hoặc nhiều đơn vị, chọn biểu mẫu, kỳ báo cáo và hạn nộp.
2. **Đơn vị mở báo cáo được giao**, nhập số liệu hoặc thêm các dòng chi tiết, rồi lưu nháp.
3. Khi đã hoàn tất, đơn vị chọn **Gửi báo cáo**.
4. **Admin xem báo cáo đã gửi**, sau đó duyệt hoặc trả lại kèm lý do.
5. Dashboard tổng hợp số thực hiện từ báo cáo đã gửi hoặc đã duyệt.

## Dành cho đơn vị nhập báo cáo

### Xem việc được giao

1. Đăng nhập bằng tài khoản của đơn vị.
2. Mở **Báo cáo của đơn vị**.
3. Dùng các nhóm **Cần nhập / chỉnh sửa**, **Đã gửi, chờ duyệt**, **Đã duyệt** hoặc **Tất cả công việc** để theo dõi việc theo trạng thái.
4. Xem kỳ, biểu mẫu, hạn nộp và ghi chú trả lại của từng việc.
5. Chọn **Bắt đầu nhập** cho báo cáo mới hoặc **Tiếp tục nhập** cho bản nháp/báo cáo bị trả lại. Báo cáo đã gửi/đã duyệt chỉ xem được.

### Nhập và gửi

- Các ô số liệu được chia theo nhóm trong biểu mẫu. Với bảng có nút **+ Thêm dòng**, thêm một dòng cho mỗi hợp đồng, mặt hàng hoặc nội dung cần khai báo.
- Chọn **Lưu nháp** để lưu phần đã làm mà chưa gửi.
- Có thể lưu bản nháp khi còn thiếu thông tin. Chọn **Gửi báo cáo** sau khi hoàn tất; hệ thống sẽ kiểm tra các mục/cột bắt buộc trước khi nhận báo cáo.
- Nếu báo cáo bị trả lại, đọc lý do hiển thị trên màn hình, chỉnh sửa rồi gửi lại.
- Báo cáo đang nhập hoặc bị trả lại chưa được cộng vào số thực hiện trên Dashboard.

## Dành cho Admin

### Dashboard

- Dashboard cho phép lọc tháng/năm rồi chọn tuần để xem số liệu.
- **Tổng hợp** hiển thị các chỉ tiêu kinh doanh cố định của ứng dụng.
- **Kế hoạch tuần tới** hiển thị riêng số `NEXT_PLAN`, không cộng chung vào số thực hiện.
- **Hàng hóa**, **Lợi nhuận** và **Tình trạng nộp** là các màn hình tổng hợp riêng.
- Số thực hiện chỉ tính báo cáo **Đã gửi** hoặc **Đã duyệt**. Bản nháp và bản bị trả lại không được tính.
- Tab **Công việc & chi tiết** theo dõi mọi báo cáo giao trong tháng đã chọn, hạn nộp/quá hạn, các dòng chi tiết như hợp đồng trễ hạn, khiếu nại và thanh toán quá hạn.
- Chỉ tiêu số do Admin tạo được cộng theo cây đơn vị trong tab này, chỉ từ báo cáo đã gửi/đã duyệt. Dòng chi tiết vẫn hiện trạng thái để phân biệt nội dung nháp với số liệu chính thức.

### Giao và duyệt báo cáo

1. Mở **Giao & duyệt báo cáo**.
2. Chọn **Tháng / năm** để lọc kỳ tuần/tháng; nếu biểu mẫu là kế hoạch năm, màn hình chuyển sang **Năm kế hoạch** và chọn kỳ năm tương ứng. Kỳ chưa có sẽ được hệ thống bổ sung khi cần.
3. Chọn biểu mẫu; chọn **Tất cả đơn vị báo cáo** hoặc một đơn vị cụ thể.
4. Nhập hạn nộp nếu cần, rồi chọn **Giao** hoặc **Giao kế hoạch năm** tùy loại biểu mẫu.
5. Trong danh sách, chọn **Xem** để mở nội dung; chọn **Duyệt** với báo cáo đã gửi hoặc **Trả lại** và nhập lý do.

### Tạo biểu mẫu

1. Mở **Thiết kế biểu mẫu** và nhập mã, tên, kỳ báo cáo.
2. Thêm **ô số liệu** hoặc **danh sách chi tiết**. Danh sách hỗ trợ nhiều cột kiểu văn bản, số thập phân, số nguyên, ngày hoặc lựa chọn; có thể đánh dấu trường bắt buộc.
3. Chọn **Tạo biểu mẫu**. Biểu mẫu mới xuất hiện trong danh sách giao việc để Admin giao cho đơn vị.
4. Cấu hình biểu mẫu được giữ nguyên sau khi tạo. Nếu cần thay đổi, tạo biểu mẫu mới với mã khác để không làm thay đổi báo cáo đã giao.

Các biểu mẫu mới dùng chung cấu trúc dữ liệu của hệ thống; không tạo một bảng SQL riêng cho mỗi biểu mẫu. Các ô số tạo chỉ tiêu để theo dõi, còn các danh sách được lưu thành các dòng chi tiết có cấu trúc.

### Quản lý tài khoản

- Trong **Tài khoản**, Admin có thể tạo tài khoản, khóa/mở khóa và cấp lại mật khẩu.
- Mật khẩu mới chỉ hiện một lần khi tạo hoặc cấp lại. Hãy chuyển an toàn cho người dùng và yêu cầu họ đổi mật khẩu.
- Người dùng có thể tự đổi mật khẩu bằng nút **Đổi mật khẩu**.

## Cách hiểu dữ liệu trên Dashboard

- Nhập số liệu và lưu nháp **không đồng nghĩa với đã nộp**. Chỉ gửi báo cáo mới đưa số thực hiện vào tổng hợp.
- Kế hoạch tuần tới là dữ liệu dự báo cho kỳ tiếp theo, vì vậy được xem ở tab riêng.
- Kế hoạch năm 2026 có dữ liệu kế hoạch được chuyển từ bộ seed ZIP; các năm khác có số sau khi đơn vị nhập và gửi báo cáo kế hoạch năm.
- Tổng ở đơn vị cấp trên được cộng từ các đơn vị con theo cấu trúc tổ chức.
- Các ô số mới của Admin được cộng theo đơn vị trong **Công việc & chi tiết**. Chúng không tự thay thế công thức hoặc KPI cố định trong các tab Tổng hợp, Hàng hóa và Lợi nhuận.

## So với workbook Excel

Workbook `vdu excel.xlsx` có nhiều mẫu theo đơn vị. Các nhóm nội dung nổi bật gồm:

- Số thực hiện trong tuần, lũy kế năm, kế hoạch năm và tỷ lệ so kế hoạch.
- Kim ngạch, doanh thu, lợi nhuận và chi phí.
- Tồn kho, sản xuất và tình hình giao hàng.
- Ký kết hợp đồng, hợp đồng trễ hạn, thanh toán quá hạn và khiếu nại.
- Kế hoạch kinh doanh tuần tiếp theo.

Các sheet không dùng chung một bố cục hoặc cùng một tập cột. Một số công thức trong workbook hiện có lỗi tham chiếu/giá trị (`#REF!`, `#VALUE!`, `#N/A`). Vì vậy, số liệu và quy tắc nghiệp vụ cần được xác nhận trước khi đưa lên hệ thống; không nên sao chép nguyên các công thức lỗi hoặc coi mọi ô trong Excel là cùng một loại chỉ tiêu.

## Những giới hạn hiện tại cần biết

- Biểu mẫu đã tạo không sửa trực tiếp được; cần tạo mã biểu mẫu mới để dùng cấu hình khác.
- Các tab KPI chính vẫn theo bộ chỉ tiêu cố định. Chỉ tiêu mới có bảng theo dõi riêng, nhưng không tự sinh công thức doanh thu/lợi nhuận hoặc thay đổi các KPI cũ.
- Bộ lọc tháng/năm hiện phục vụ tìm kỳ lịch sử/tương lai. Kỳ tuần hoặc tháng còn thiếu được hệ thống bổ sung khi Admin chọn tháng đó ở màn hình giao việc.

## Nguyên tắc thiết kế khi bổ sung chức năng

Thêm loại công việc hoặc ô nhập mới được thực hiện bằng cấu hình biểu mẫu do Admin tạo, không tạo một bảng SQL riêng cho mỗi biểu mẫu. Dữ liệu số gắn với chỉ tiêu để tổng hợp; các nội dung dạng danh sách có cấu trúc và được theo dõi trên Dashboard. Cấu hình đã tạo không bị sửa ngầm để giữ nguyên nghĩa của những báo cáo cũ.
