/*=====================================================================
 21_Seed_Report_Master.sql — chạy sau 20_Meta_Report.sql. Chạy lại an toàn (không ghi đè nếu báo cáo MASTER đã tồn tại,
 vì admin có thể đã chỉnh trên giao diện "Thiết kế dashboard").
 Dựng lại sheet "Bao cao" của vdu_excel.xlsx bằng DỮ LIỆU cấu hình:
   Khối 1 = mục "1. Số liệu tổng hợp các đơn vị, phòng ban"  (kim ngạch XNK, doanh thu: tuần / lũy kế / KH năm / % KH / cùng kỳ)
   Khối 2 = mục "2. PAKD phát sinh và thực tế thực hiện"      (lợi nhuận PAKD, lợi nhuận sau chi phí, % KH)
   Khối 3 = bảng "HÀNG HÓA (tấn)" theo mặt hàng x loại hình
 Muốn thêm cột / khối mới: vào giao diện admin, KHÔNG cần sửa SQL hay code.
=====================================================================*/
USE VDU;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
IF EXISTS (SELECT 1 FROM dbo.report_def WHERE code = N'MASTER')
  PRINT N'21_Seed_Report_Master: báo cáo MASTER đã có — giữ nguyên bản admin đã chỉnh.';
ELSE
BEGIN
DECLARE @rid INT;
INSERT dbo.report_def (code, name, description, is_default, sort_order, created_by)
VALUES (N'MASTER', N'Báo cáo tổng hợp SXKD tuần', N'Tổng hợp số liệu các phòng, chi nhánh, nhà máy — tương đương sheet "Bao cao" của file Excel.', 1, 0, N'seed');
SET @rid = SCOPE_IDENTITY();

INSERT dbo.report_block (report_id, code, title, sort_order, row_source, root_unit_id, fixed_unit_id, max_depth, include_groups, hide_empty, show_total, total_label)
VALUES
 (@rid, N'TONG_HOP',  N'1. Số liệu tổng hợp các đơn vị, phòng ban',           10, 'UNIT', NULL, NULL, 9, 1, 1, 1, N'Toàn công ty'),
 (@rid, N'LOI_NHUAN', N'2. PAKD phát sinh và thực tế thực hiện (triệu đồng)', 20, 'UNIT', NULL, NULL, 9, 1, 1, 1, N'Tổng cộng'),
 (@rid, N'HANG_HOA',  N'3. Hàng hóa (tấn) — toàn công ty',                    30, 'ITEM', NULL, NULL, 2, 1, 1, 1, N'Cộng');

DECLARE @c TABLE (BlockCode NVARCHAR(40), K VARCHAR(30), Hdr NVARCHAR(150), Grp NVARCHAR(150), Typ VARCHAR(7),
                  MeasureCode NVARCHAR(50), Basis VARCHAR(6), ItemCode NVARCHAR(50), ChanCode NVARCHAR(50),
                  Formula NVARCHAR(300), Fmt VARCHAR(7), Dp TINYINT, Kpi BIT, Ord INT);
INSERT @c VALUES
 -- Khối 1: kim ngạch
 (N'TONG_HOP','kn_week', N'Tuần',            N'KIM NGẠCH XUẤT NHẬP KHẨU (USD)','MEASURE',N'VALUE_USD','PERIOD',NULL,NULL,NULL,'NUMBER',0,1, 10),
 (N'TONG_HOP','kn_ytd',  N'Lũy kế năm',      N'KIM NGẠCH XUẤT NHẬP KHẨU (USD)','MEASURE',N'VALUE_USD','YTD',   NULL,NULL,NULL,'NUMBER',0,0, 20),
 (N'TONG_HOP','kn_plan', N'KH năm',          N'KIM NGẠCH XUẤT NHẬP KHẨU (USD)','MEASURE',N'VALUE_USD','PLAN',  NULL,NULL,NULL,'NUMBER',0,0, 30),
 (N'TONG_HOP','kn_pct',  N'% so KH',         N'KIM NGẠCH XUẤT NHẬP KHẨU (USD)','EXPR',NULL,NULL,NULL,NULL,N'kn_ytd / kn_plan','PERCENT',1,0, 40),
 (N'TONG_HOP','kn_py',   N'Lũy kế cùng kỳ',  N'KIM NGẠCH XUẤT NHẬP KHẨU (USD)','MEASURE',N'VALUE_USD','PY',     NULL,NULL,NULL,'NUMBER',0,0, 50),
 (N'TONG_HOP','kn_vs',   N'% so cùng kỳ',    N'KIM NGẠCH XUẤT NHẬP KHẨU (USD)','EXPR',NULL,NULL,NULL,NULL,N'kn_ytd / kn_py','PERCENT',1,0, 60),
 -- Khối 1: doanh thu
 (N'TONG_HOP','dt_week', N'Tuần',            N'DOANH THU (tỷ đồng)','MEASURE',N'REVENUE_BVND','PERIOD',NULL,NULL,NULL,'NUMBER',2,1, 70),
 (N'TONG_HOP','dt_ytd',  N'Lũy kế năm',      N'DOANH THU (tỷ đồng)','MEASURE',N'REVENUE_BVND','YTD',   NULL,NULL,NULL,'NUMBER',2,0, 80),
 (N'TONG_HOP','dt_plan', N'KH năm',          N'DOANH THU (tỷ đồng)','MEASURE',N'REVENUE_BVND','PLAN',  NULL,NULL,NULL,'NUMBER',2,0, 90),
 (N'TONG_HOP','dt_pct',  N'% so KH',         N'DOANH THU (tỷ đồng)','EXPR',NULL,NULL,NULL,NULL,N'dt_ytd / dt_plan','PERCENT',1,0, 100),
 (N'TONG_HOP','dt_py',   N'Lũy kế cùng kỳ',  N'DOANH THU (tỷ đồng)','MEASURE',N'REVENUE_BVND','PY',     NULL,NULL,NULL,'NUMBER',2,0, 110),
 (N'TONG_HOP','dt_vs',   N'% so cùng kỳ',    N'DOANH THU (tỷ đồng)','EXPR',NULL,NULL,NULL,NULL,N'dt_ytd / dt_py','PERCENT',1,0, 120),
 -- Khối 2: lợi nhuận
 (N'LOI_NHUAN','pakd_week', N'Trong tuần',   N'LN PAKD PHÁT SINH','MEASURE',N'PAKD_PROFIT','PERIOD',NULL,NULL,NULL,'NUMBER',0,0, 10),
 (N'LOI_NHUAN','pakd_ytd',  N'Lũy kế',       N'LN PAKD PHÁT SINH','MEASURE',N'PAKD_PROFIT','YTD',   NULL,NULL,NULL,'NUMBER',0,0, 20),
 (N'LOI_NHUAN','ln_week',   N'Trong tuần',   N'LỢI NHUẬN THỰC TẾ ƯỚC TÍNH (sau chi phí)','MEASURE',N'NET_PROFIT','PERIOD',NULL,NULL,NULL,'NUMBER',0,1, 30),
 (N'LOI_NHUAN','ln_ytd',    N'Lũy kế',       N'LỢI NHUẬN THỰC TẾ ƯỚC TÍNH (sau chi phí)','MEASURE',N'NET_PROFIT','YTD',   NULL,NULL,NULL,'NUMBER',0,0, 40),
 (N'LOI_NHUAN','ln_plan',   N'KH năm',       N'SO VỚI KẾ HOẠCH','MEASURE',N'PROFIT_MVND','PLAN',NULL,NULL,NULL,'NUMBER',0,0, 50),
 (N'LOI_NHUAN','ln_pct',    N'% so KH',      N'SO VỚI KẾ HOẠCH','EXPR',NULL,NULL,NULL,NULL,N'ln_ytd / ln_plan','PERCENT',1,0, 60),
 (N'LOI_NHUAN','ln_py',     N'Lũy kế cùng kỳ',N'SO VỚI KẾ HOẠCH','MEASURE',N'NET_PROFIT','PY',NULL,NULL,NULL,'NUMBER',0,0, 70),
 (N'LOI_NHUAN','ln_diff',   N'Chênh lệch cùng kỳ',N'SO VỚI KẾ HOẠCH','EXPR',NULL,NULL,NULL,NULL,N'ln_ytd - ln_py','DELTA',0,0, 80),
 -- Khối 3: hàng hóa (mỗi dòng 1 mặt hàng, lấy số toàn công ty)
 (N'HANG_HOA','xk',    N'Xuất khẩu', N'SỐ LƯỢNG TRONG TUẦN (tấn)','MEASURE',N'QTY','PERIOD',NULL,N'EXPORT',  NULL,'NUMBER',1,0, 10),
 (N'HANG_HOA','nk',    N'Nhập khẩu', N'SỐ LƯỢNG TRONG TUẦN (tấn)','MEASURE',N'QTY','PERIOD',NULL,N'IMPORT',  NULL,'NUMBER',1,0, 20),
 (N'HANG_HOA','nd',    N'Nội địa',   N'SỐ LƯỢNG TRONG TUẦN (tấn)','MEASURE',N'QTY','PERIOD',NULL,N'DOMESTIC',NULL,'NUMBER',1,0, 30),
 (N'HANG_HOA','tong',  N'Tổng tuần', N'SỐ LƯỢNG TRONG TUẦN (tấn)','MEASURE',N'QTY','PERIOD',NULL,NULL,       NULL,'NUMBER',1,0, 40),
 (N'HANG_HOA','ytd',   N'Lũy kế năm',N'LŨY KẾ & KẾ HOẠCH (tấn)',   'MEASURE',N'QTY','YTD',   NULL,NULL,       NULL,'NUMBER',1,0, 50),
 (N'HANG_HOA','plan',  N'KH năm',    N'LŨY KẾ & KẾ HOẠCH (tấn)',   'MEASURE',N'QTY','PLAN',  NULL,NULL,       NULL,'NUMBER',1,0, 60),
 (N'HANG_HOA','pct',   N'% so KH',   N'LŨY KẾ & KẾ HOẠCH (tấn)',   'EXPR',NULL,NULL,NULL,NULL,N'ytd / plan','PERCENT',1,0, 70),
 (N'HANG_HOA','sx',    N'Sản xuất',  N'SẢN XUẤT & XUẤT KHO (tấn)', 'MEASURE',N'PROD_QTY','PERIOD',NULL,NULL,NULL,'NUMBER',1,0, 80),
 (N'HANG_HOA','xkho',  N'Xuất kho',  N'SẢN XUẤT & XUẤT KHO (tấn)', 'MEASURE',N'ISSUE_QTY','PERIOD',NULL,NULL,NULL,'NUMBER',1,0, 90);

INSERT dbo.report_col (block_id, col_key, header, group_header, col_type, measure_id, basis, item_id, channel_id, formula, fmt, decimals, is_kpi, sort_order)
SELECT b.id, c.K, c.Hdr, c.Grp, c.Typ, m.id, c.Basis, i.id, ch.id, c.Formula, c.Fmt, c.Dp, c.Kpi, c.Ord
FROM @c c
JOIN dbo.report_block b ON b.report_id = @rid AND b.code = c.BlockCode
LEFT JOIN dbo.measure m ON m.code = c.MeasureCode
LEFT JOIN dbo.item i    ON i.code = c.ItemCode AND i.kind = 'COMMODITY'
LEFT JOIN dbo.item ch   ON ch.code = c.ChanCode AND ch.kind = 'CHANNEL';

-- kiểm tra: mọi cột MEASURE phải tìm được chỉ tiêu / hàng / kênh theo mã seed
IF EXISTS (SELECT 1 FROM @c c WHERE c.Typ = 'MEASURE' AND NOT EXISTS (SELECT 1 FROM dbo.measure m WHERE m.code = c.MeasureCode))
  RAISERROR(N'Seed báo cáo MASTER: có mã chỉ tiêu không tồn tại — kiểm tra 12_Seed.sql.', 16, 1);
IF EXISTS (SELECT 1 FROM @c c WHERE c.ChanCode IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.item i WHERE i.code = c.ChanCode AND i.kind = 'CHANNEL'))
  RAISERROR(N'Seed báo cáo MASTER: có mã loại hình không tồn tại.', 16, 1);
PRINT N'21_Seed_Report_Master: xong.';
END
GO
