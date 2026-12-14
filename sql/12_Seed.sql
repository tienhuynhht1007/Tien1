/*=====================================================================
 12_Seed.sql — SQL Server — chạy sau 10, 11 (database VDU). Chạy lại nhiều lần vẫn an toàn.
 Dữ liệu đơn vị / danh mục / kế hoạch 2026 giữ nguyên từ 05_Seed_Master.sql cũ:
   Chỉ tiêu -> measure; sản phẩm -> item (COMMODITY); loại hình kinh doanh -> item (CHANNEL)
   Dữ liệu kế hoạch/kinh doanh mẫu không được nạp; dashboard chỉ tổng hợp entry đã gửi/duyệt
   Bộ chỉ tiêu BMT -> form_template WEEKLY-BMT + form_field
=====================================================================*/
USE VDU;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
/*========== 1. ĐƠN VỊ ==========*/
DECLARE @u TABLE (Code NVARCHAR(30), Name NVARCHAR(200), Typ VARCHAR(12), ParentCode NVARCHAR(30), Db SYSNAME NULL, Sheet NVARCHAR(50) NULL, Ord INT);
INSERT @u VALUES
 (N'VDU',    N'Toàn công ty',                'COMPANY',    NULL,    NULL,           N'Bao cao ',     0),
 (N'KTTH',   N'Phòng Kinh tế tổng hợp',      'DEPARTMENT', N'VDU',  NULL,           N'Bao cao ',     5),
 (N'VP',     N'Văn phòng công ty',           'GROUP',      N'VDU',  NULL,           NULL,           10),
 (N'XNK',    N'Phòng Xuất nhập khẩu',        'DEPARTMENT', N'VP',   N'VDU_XNK',     N'P.XNK',       11),
 (N'XKG',    N'Phòng Xuất khẩu gạo',         'DEPARTMENT', N'VP',   N'VDU_XKG',     N'P.XKG',       12),
 (N'BC',     N'CN Bình Chuẩn',               'BRANCH',     N'VP',   N'VDU_BC',      N'CNBC',        13),
 (N'BP',     N'CN Bình Phước',               'BRANCH',     N'VP',   N'VDU_BP',      N'CNBP',        14),
 (N'NMHT',   N'Nhà máy cà phê hòa tan',      'FACTORY',    N'VDU',  N'VDU_NMHT',    N'NMHT',        20),
 (N'LT',     N'CN Long Thành',               'BRANCH',     N'VDU',  N'VDU_LT',      N'CN Long Thanh',21),
 (N'DT',     N'CN Đồng Tháp',                'BRANCH',     N'VDU',  N'VDU_DT',      N'CNDT',        22),
 (N'TN',     N'CN Tây Ninh',                 'BRANCH',     N'VDU',  N'VDU_TN',      N'CN Tay Ninh', 23),
 (N'BMT',    N'CN Buôn Ma Thuột',            'BRANCH',     N'VDU',  N'VDU_BMT',     N'CN BMT',      24),
 (N'TTTM',   N'Trung tâm thương mại BMT',    'CENTER',     N'VDU',  N'VDU_TTTM',    N'TTTM BMT',    25),
 (N'DAKMIL', N'CN Đắk Mil',                  'BRANCH',     N'VDU',  N'VDU_DAKMIL',  N'CN DAKMIL',   26),
 (N'HN',     N'CN Hà Nội (Thăng Long)',      'BRANCH',     N'VDU',  N'VDU_HN',      N'CN TL',       27);
INSERT dbo.org_unit (code, name, unit_type, is_reporting, sort_order)
SELECT Code, Name, Typ, CASE WHEN Db IS NOT NULL THEN 1 ELSE 0 END, Ord FROM @u x
WHERE NOT EXISTS (SELECT 1 FROM dbo.org_unit o WHERE o.code = x.Code);
UPDATE o SET parent_id = p.id
FROM dbo.org_unit o JOIN @u x ON x.Code = o.code JOIN dbo.org_unit p ON p.code = x.ParentCode;

IF NOT EXISTS (SELECT 1 FROM dbo.app_user WHERE username = N'admin')
  INSERT dbo.app_user (username, full_name, user_role, org_unit_id)
  SELECT N'admin', N'Quản trị hệ thống', 'ADMIN', id FROM dbo.org_unit WHERE code = N'VDU';
GO
/*========== 2. HÀNG HÓA / KÊNH (item) và CHỈ TIÊU (measure) ==========*/
DECLARE @c TABLE (Typ VARCHAR(15), Code NVARCHAR(50), Name NVARCHAR(200), ParentCode NVARCHAR(50), Uom VARCHAR(20), Ord INT IDENTITY(1,1));
INSERT @c (Typ, Code, Name, ParentCode, Uom) VALUES
 -- CHỈ TIÊU (METRIC) -----------------------------------------------------------
 ('METRIC', N'QTY',             N'Số lượng hàng hóa (tấn)',                 NULL, 'TON'),
 ('METRIC', N'VALUE_USD',       N'Kim ngạch xuất nhập khẩu (USD)',          NULL, 'USD'),
 ('METRIC', N'REVENUE_BVND',    N'Doanh thu (tỷ đồng)',                     NULL, 'BVND'),
 ('METRIC', N'PROFIT_MVND',     N'LN thực hiện ước tính (triệu đồng)',      NULL, 'MVND'),
 ('METRIC', N'COST_MGMT',       N'Chi phí quản lý',                         NULL, 'MVND'),
 ('METRIC', N'COST_DEPR',       N'Chi phí khấu hao (thuê kho)',             NULL, 'MVND'),
 ('METRIC', N'COST_LOAN',       N'Chi phí lãi vay dự án',                   NULL, 'MVND'),
 ('METRIC', N'COST_OTHER',      N'Chi phí khác',                            NULL, 'MVND'),
 ('METRIC', N'NET_PROFIT',      N'LN sau khi trừ các chi phí (tính tự động)', NULL, 'MVND'),
 ('METRIC', N'PAKD_QTY',        N'PAKD phát sinh - số lượng (tấn)',         NULL, 'TON'),
 ('METRIC', N'PAKD_PROFIT_4C',  N'PAKD - LN hàng có chứng nhận 4C/RA/UTZ (triệu đồng)', NULL, 'MVND'),
 ('METRIC', N'PAKD_PROFIT_TM',  N'PAKD - LN thương mại (triệu đồng)',       NULL, 'MVND'),
 ('METRIC', N'PAKD_PROFIT',     N'PAKD - LN cộng (tính tự động)',           NULL, 'MVND'),
 ('METRIC', N'FX_RATE',         N'Tỷ giá VND/USD',                          NULL, 'VND_USD'),
 ('METRIC', N'CTR_BUY_SIGNED',     N'HĐ mua - đã ký (tấn)',                 NULL, 'TON'),
 ('METRIC', N'CTR_BUY_DELIVERED',  N'HĐ mua - đã giao (tấn)',               NULL, 'TON'),
 ('METRIC', N'CTR_SELL_SIGNED',    N'HĐ bán - đã ký (tấn)',                 NULL, 'TON'),
 ('METRIC', N'CTR_SELL_DELIVERED', N'HĐ bán - đã giao (tấn)',               NULL, 'TON'),
 ('METRIC', N'BAL_STOCK',            N'Cân đối: hàng tồn kho',              NULL, 'TON'),
 ('METRIC', N'BAL_CONSIGNED_OUT',    N'Cân đối: hàng gửi kho',              NULL, 'TON'),
 ('METRIC', N'BAL_BORROWED',         N'Cân đối: hàng đi mượn',              NULL, 'TON'),
 ('METRIC', N'BAL_BUY_UNDEL_FIXED',  N'Cân đối: HĐ mua chưa giao - đã chốt giá',  NULL, 'TON'),
 ('METRIC', N'BAL_BUY_UNDEL_UNFIXED',N'Cân đối: HĐ mua chưa giao - chưa chốt giá (4)', NULL, 'TON'),
 ('METRIC', N'BAL_SELL_UNDEL_FIXED', N'Cân đối: HĐ bán chưa giao - đã chốt giá', NULL, 'TON'),
 ('METRIC', N'BAL_SELL_UNDEL_UNFIXED',N'Cân đối: HĐ bán chưa giao - chưa chốt giá (5)', NULL, 'TON'),
 ('METRIC', N'BAL_UNFIXED_BALANCE',  N'Cân đối: HĐ đã giao chưa chốt giá (3)', NULL, 'TON'),
 ('METRIC', N'BAL_ADJUSTMENT',       N'Cân đối: số hiệu chỉnh thủ công',    NULL, 'TON'),
 ('METRIC', N'COST_ALL',             N'Tổng chi phí gián tiếp',            NULL, 'MVND'),
 ('METRIC', N'CTR_BUY_UNDEL',        N'HĐ mua - chưa giao',                NULL, 'TON'),
 ('METRIC', N'CTR_SELL_UNDEL',       N'HĐ bán - chưa giao',                NULL, 'TON'),
 ('METRIC', N'BAL_ITEM1',            N'Cân đối (1)',                       NULL, 'TON'),
 ('METRIC', N'BAL_ITEM2',            N'Cân đối (2)',                       NULL, 'TON'),
 ('METRIC', N'BAL_C1',               N'Kết luận 1: mua chưa bán',           NULL, 'TON'),
 ('METRIC', N'BAL_C2',               N'Kết luận 2: đã mua đầu cơ chưa fix', NULL, 'TON'),
 ('METRIC', N'BAL_C3',               N'Kết luận 3: đã fix chưa mua',        NULL, 'TON'),
 ('METRIC', N'RAW_IN_QTY',        N'Nguyên liệu nhập kho (tấn)',            NULL, 'TON'),
 ('METRIC', N'RAW_TO_PROD_QTY',   N'Nguyên liệu xuất đưa vào sản xuất (tấn)', NULL, 'TON'),
 ('METRIC', N'PROD_QTY',          N'Sản lượng sản xuất (tấn)',              NULL, 'TON'),
 ('METRIC', N'ISSUE_QTY',         N'Xuất kho (tấn)',                        NULL, 'TON'),
 -- SẢN PHẨM (PRODUCT) ----------------------------------------------------------
 ('PRODUCT', N'COFFEE',        N'Cà phê nhân',        NULL, NULL),
 ('PRODUCT', N'PEPPER',        N'Hồ tiêu',            NULL, NULL),
 ('PRODUCT', N'RICE',          N'Gạo',                NULL, NULL),
 ('PRODUCT', N'RICE_ST24',     N'Gạo ST24',           N'RICE', NULL),
 ('PRODUCT', N'RICE_ST25',     N'Gạo ST25',           N'RICE', NULL),
 ('PRODUCT', N'RICE_JAPONICA', N'Gạo Japonica',       N'RICE', NULL),
 ('PRODUCT', N'RICE_BROKEN',   N'Tấm',                N'RICE', NULL),
 ('PRODUCT', N'RICE_GLUTINOUS',N'Nếp',                N'RICE', NULL),
 ('PRODUCT', N'RICE_OTHER',    N'Gạo thông dụng / khác', N'RICE', NULL),
 ('PRODUCT', N'CASHEW',        N'Hạt điều nhân',      NULL, NULL),
 ('PRODUCT', N'CASHEW_RAW',    N'Hạt điều thô nhập khẩu', NULL, NULL),
 ('PRODUCT', N'CASHEW_SHELL',  N'Bã vỏ điều',         NULL, NULL),
 ('PRODUCT', N'INSTANT_COFFEE',N'Cà phê hòa tan & dịch cà phê', NULL, NULL),
 ('PRODUCT', N'ICF_SPRAY',     N'Cà phê sấy phun',    N'INSTANT_COFFEE', NULL),
 ('PRODUCT', N'ICF_JUICE',     N'Dịch cà phê thanh trùng', N'INSTANT_COFFEE', NULL),
 ('PRODUCT', N'ICF_3IN1',      N'Cà phê 3in1 / 2in1', N'INSTANT_COFFEE', NULL),
 ('PRODUCT', N'STEEL',         N'Thép',               NULL, NULL),
 ('PRODUCT', N'FROZEN_FOOD',   N'Thực phẩm đông lạnh',NULL, NULL),
 ('PRODUCT', N'FF_BUFFALO',    N'Thịt trâu',          N'FROZEN_FOOD', NULL),
 ('PRODUCT', N'FF_CHICKEN',    N'Thịt gà',            N'FROZEN_FOOD', NULL),
 ('PRODUCT', N'OTHER_GOODS',   N'Hàng khác',          NULL, NULL),
 -- LOẠI HÌNH KINH DOANH (BUSINESS_TYPE): gốc EXPORT/IMPORT/DOMESTIC/SERVICE dùng để cộng lên dashboard
 ('BUSINESS_TYPE', N'EXPORT',            N'Xuất khẩu',                     NULL, NULL),
 ('BUSINESS_TYPE', N'EXPORT_TM',         N'Xuất khẩu - thương mại (TM)',   N'EXPORT', NULL),
 ('BUSINESS_TYPE', N'EXPORT_SX',         N'Xuất khẩu - qua sản xuất (SX)', N'EXPORT', NULL),
 ('BUSINESS_TYPE', N'EXPORT_TRUST',      N'Xuất khẩu ủy thác',             N'EXPORT', NULL),
 ('BUSINESS_TYPE', N'EXPORT_PROCESSING', N'Xuất hàng gia công',            N'EXPORT', NULL),
 ('BUSINESS_TYPE', N'EXPORT_FIX',        N'Fix giá hợp đồng xuất khẩu',    N'EXPORT', NULL),
 ('BUSINESS_TYPE', N'IMPORT',            N'Nhập khẩu',                     NULL, NULL),
 ('BUSINESS_TYPE', N'IMPORT_DIRECT',     N'Nhập khẩu trực tiếp',           N'IMPORT', NULL),
 ('BUSINESS_TYPE', N'IMPORT_TRUST',      N'Nhập khẩu ủy thác',             N'IMPORT', NULL),
 ('BUSINESS_TYPE', N'DOMESTIC',          N'Nội địa',                       NULL, NULL),
 ('BUSINESS_TYPE', N'DOMESTIC_TM',       N'Nội địa - thương mại (TM)',     N'DOMESTIC', NULL),
 ('BUSINESS_TYPE', N'DOMESTIC_SX',       N'Nội địa - qua sản xuất (SX)',   N'DOMESTIC', NULL),
 ('BUSINESS_TYPE', N'WHOLESALE',         N'Bán buôn',                      N'DOMESTIC', NULL),
 ('BUSINESS_TYPE', N'RETAIL',            N'Bán lẻ',                        N'DOMESTIC', NULL),
 ('BUSINESS_TYPE', N'SERVICE',           N'Dịch vụ / gia công / cho thuê', NULL, NULL),
 ('BUSINESS_TYPE', N'PROCESSING',        N'Gia công',                      N'SERVICE', NULL),
 ('BUSINESS_TYPE', N'STORAGE_SERVICE',   N'Hàng gửi - dịch vụ',            N'SERVICE', NULL),
 ('BUSINESS_TYPE', N'RENTAL',            N'Cho thuê mặt bằng + phí dịch vụ', N'SERVICE', NULL),
 ('BUSINESS_TYPE', N'MEMO',              N'Trong đó (ghi nhớ, KHÔNG cộng dồn)', NULL, NULL),
 ('BUSINESS_TYPE', N'SELF_TRADE',        N'Tự doanh',                      N'MEMO', NULL);
INSERT dbo.item (kind, code, name, sort_order)
SELECT CASE Typ WHEN 'PRODUCT' THEN 'COMMODITY' ELSE 'CHANNEL' END, Code, Name, Ord FROM @c x
WHERE Typ IN ('PRODUCT','BUSINESS_TYPE')
  AND NOT EXISTS (SELECT 1 FROM dbo.item i WHERE i.kind = CASE x.Typ WHEN 'PRODUCT' THEN 'COMMODITY' ELSE 'CHANNEL' END AND i.code = x.Code);
UPDATE i SET parent_id = p.id
FROM dbo.item i
JOIN @c x ON x.Code = i.code AND CASE x.Typ WHEN 'PRODUCT' THEN 'COMMODITY' ELSE 'CHANNEL' END = i.kind
JOIN dbo.item p ON p.kind = i.kind AND p.code = x.ParentCode;

INSERT dbo.measure (code, name, uom_code, value_nature, agg_method, calc_mode, formula_expr, sort_order)
SELECT Code, Name, Uom,
  CASE WHEN Code = N'FX_RATE' THEN 'RATIO' WHEN Code LIKE N'BAL[_]%' THEN 'STOCK' ELSE 'FLOW' END,
  CASE WHEN Code = N'FX_RATE' OR Code LIKE N'BAL[_]%' THEN 'LAST' ELSE 'SUM' END,
  CASE WHEN Code IN (N'COST_ALL', N'NET_PROFIT', N'PAKD_PROFIT', N'CTR_BUY_UNDEL', N'CTR_SELL_UNDEL',
                     N'BAL_ITEM1', N'BAL_ITEM2', N'BAL_C1', N'BAL_C2', N'BAL_C3') THEN 'EXPR' ELSE 'INPUT' END,
  CASE Code WHEN N'COST_ALL' THEN N'COST_MGMT + COST_DEPR + COST_LOAN + COST_OTHER'
            WHEN N'NET_PROFIT' THEN N'PROFIT_MVND - COST_ALL'
            WHEN N'PAKD_PROFIT' THEN N'PAKD_PROFIT_4C + PAKD_PROFIT_TM'
            WHEN N'CTR_BUY_UNDEL' THEN N'CTR_BUY_SIGNED - CTR_BUY_DELIVERED'
            WHEN N'CTR_SELL_UNDEL' THEN N'CTR_SELL_SIGNED - CTR_SELL_DELIVERED'
            WHEN N'BAL_ITEM1' THEN N'BAL_STOCK + BAL_BUY_UNDEL_FIXED + BAL_BUY_UNDEL_UNFIXED'
            WHEN N'BAL_ITEM2' THEN N'BAL_CONSIGNED_OUT + BAL_BORROWED + BAL_SELL_UNDEL_FIXED + BAL_SELL_UNDEL_UNFIXED'
            WHEN N'BAL_C1' THEN N'BAL_ITEM1 - BAL_ITEM2'
            WHEN N'BAL_C2' THEN N'BAL_ITEM1 - BAL_ITEM2 - BAL_UNFIXED_BALANCE - BAL_BUY_UNDEL_UNFIXED + BAL_SELL_UNDEL_UNFIXED + BAL_ADJUSTMENT'
            WHEN N'BAL_C3' THEN N'LEAST(0, BAL_C2)' END,
  Ord
FROM @c x WHERE Typ = 'METRIC' AND NOT EXISTS (SELECT 1 FROM dbo.measure m WHERE m.code = x.Code);
UPDATE m SET name = x.Name
FROM dbo.measure m JOIN @c x ON x.Code = m.code
WHERE x.Typ = 'METRIC' AND x.Code IN
  (N'COST_ALL',N'CTR_BUY_UNDEL',N'CTR_SELL_UNDEL',N'BAL_ITEM1',N'BAL_ITEM2',N'BAL_C1',N'BAL_C2',N'BAL_C3');

-- ví dụ chỉ tiêu tính từ đơn giá: doanh thu (tỷ đồng) = số lượng (tấn) x giá VND/tấn / 1e9. Khai giá ở bảng price.
IF NOT EXISTS (SELECT 1 FROM dbo.measure WHERE code = N'REVENUE_CALC_BVND')
  INSERT dbo.measure (code, name, uom_code, value_nature, agg_method, calc_mode, source_measure_id, price_currency, scale_divisor, sort_order)
  SELECT N'REVENUE_CALC_BVND', N'Doanh thu tính từ đơn giá (tỷ đồng)', 'BVND', 'FLOW', 'SUM', 'PRICE', m.id, 'VND', 1000000000, 900
  FROM dbo.measure m WHERE m.code = N'QTY';
IF NOT EXISTS (SELECT 1 FROM dbo.measure WHERE code = N'AMOUNT_VND')
  INSERT dbo.measure (code, name, uom_code, value_nature, agg_method, calc_mode, source_measure_id, price_currency, scale_divisor, sort_order)
  SELECT N'AMOUNT_VND', N'Giá trị quy đổi từ số lượng (VND)', 'VND', 'FLOW', 'SUM', 'PRICE', m.id, 'VND', 1, 901
  FROM dbo.measure m WHERE m.code = N'QTY';
IF NOT EXISTS (SELECT 1 FROM dbo.measure WHERE code = N'VALUE_VND')
  INSERT dbo.measure (code, name, uom_code, value_nature, agg_method, calc_mode, source_measure_id, price_currency, scale_divisor, sort_order)
  SELECT N'VALUE_VND', N'Kim ngạch quy đổi (VND)', 'VND', 'FLOW', 'SUM', 'FX', m.id, 'USD', 1, 902
  FROM dbo.measure m WHERE m.code = N'VALUE_USD';
GO
/*========== 3. KỲ 2025 - 2027 (quy ước tuần -> tháng: ngày cuối tuần; đổi bằng @week_anchor) ==========*/
EXEC dbo.usp_period_generate 2025, 'END';
EXEC dbo.usp_period_generate 2026, 'END';
EXEC dbo.usp_period_generate 2027, 'END';   -- mỗi lần chạy đều gắn lại parent_id toàn bộ tuần (tuần vắt qua năm)
GO
/* Không seed số liệu kế hoạch, tỷ giá hay đơn giá giả. */
IF NOT EXISTS (SELECT 1 FROM dbo.form_template WHERE code = N'PLAN-2026')
  INSERT dbo.form_template (code, name, org_unit_id, period_type) VALUES (N'PLAN-2026', N'Kế hoạch kinh doanh năm 2026', NULL, 'YEAR');
GO
/*========== 5. BIỂU MẪU MẪU: CN BMT (khớp các mục I-V của sheet "CN BMT") ==========*/
IF NOT EXISTS (SELECT 1 FROM dbo.form_template WHERE code = N'WEEKLY-BMT')
BEGIN
  DECLARE @bmt INT = (SELECT id FROM dbo.org_unit WHERE code = N'BMT'), @tpl INT;
  INSERT dbo.form_template (code, name, org_unit_id, period_type) VALUES (N'WEEKLY-BMT', N'Báo cáo tuần - CN Buôn Ma Thuột', @bmt, 'WEEK');
  SET @tpl = SCOPE_IDENTITY();

  DECLARE @sec TABLE (G NVARCHAR(10), Nm NVARCHAR(250));
  INSERT @sec VALUES (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN'), (N'G2', N'II. TÌNH HÌNH KÝ KẾT HỢP ĐỒNG - PAKD'),
                     (N'G3', N'III. CÂN ĐỐI MUA BÁN'), (N'G4', N'IV. KẾ HOẠCH KINH DOANH TUẦN TIẾP THEO'),
                     (N'G5', N'V. HỢP ĐỒNG THEO THÁNG GIAO HÀNG'), (N'G6', N'VI. DANH SÁCH CHI TIẾT');

  DECLARE @it TABLE (G NVARCHAR(10), M NVARCHAR(50), P NVARCHAR(50) NULL, B NVARCHAR(50) NULL, VK VARCHAR(10), PR VARCHAR(4), Req BIT, Ord INT IDENTITY(1,1));
  -- G1: cà phê xuất khẩu / nội địa, hồ tiêu nội địa  x  số lượng, kim ngạch (chỉ xuất khẩu), doanh thu, LN
  INSERT @it (G,M,P,B,VK,PR,Req)
  SELECT N'G1', m.Code, c.Prod, c.Bt, 'ACTUAL', 'SELF', CASE WHEN m.Code IN ('QTY','REVENUE_BVND') AND c.Bt <> 'EXPORT_FIX' THEN 1 ELSE 0 END
  FROM (VALUES ('COFFEE','EXPORT_TM',1),('COFFEE','EXPORT_SX',1),('COFFEE','EXPORT_FIX',1),
               ('COFFEE','DOMESTIC_TM',0),('COFFEE','DOMESTIC_SX',0),('PEPPER','DOMESTIC_TM',0)) c(Prod,Bt,IsExp)
  JOIN (VALUES ('QTY'),('VALUE_USD'),('REVENUE_BVND'),('PROFIT_MVND')) m(Code) ON (m.Code <> 'VALUE_USD' OR c.IsExp = 1);
  INSERT @it (G,M,P,B,VK,PR,Req)
  SELECT N'G1', Code, NULL, NULL, 'ACTUAL', 'SELF', 0
  FROM (VALUES ('COST_MGMT'),('COST_DEPR'),('COST_LOAN'),('COST_OTHER'),('FX_RATE')) v(Code);
  -- G2: PAKD phát sinh
  INSERT @it (G,M,P,B,VK,PR,Req)
  SELECT N'G2', m.Code, p.Code, NULL, 'ACTUAL', 'SELF', 0
  FROM (VALUES ('PAKD_QTY'),('PAKD_PROFIT_4C'),('PAKD_PROFIT_TM')) m(Code) CROSS JOIN (VALUES ('COFFEE'),('PEPPER')) p(Code);
  -- G3: cân đối mua bán (cà phê)
  INSERT @it (G,M,P,B,VK,PR,Req)
  SELECT N'G3', Code, 'COFFEE', NULL, 'ACTUAL', 'SELF', CASE WHEN Code = 'BAL_STOCK' THEN 1 ELSE 0 END
  FROM (VALUES ('BAL_STOCK'),('BAL_CONSIGNED_OUT'),('BAL_BORROWED'),('BAL_BUY_UNDEL_FIXED'),('BAL_BUY_UNDEL_UNFIXED'),
               ('BAL_SELL_UNDEL_FIXED'),('BAL_SELL_UNDEL_UNFIXED'),('BAL_UNFIXED_BALANCE'),('BAL_ADJUSTMENT')) v(Code);
  -- G4: kế hoạch tuần tiếp theo (kỳ của dòng = tuần kế tiếp)
  INSERT @it (G,M,P,B,VK,PR,Req)
  SELECT N'G4', m.Code, 'COFFEE', c.Bt, 'NEXT_PLAN', 'NEXT', 0
  FROM (VALUES ('EXPORT_TM',1),('EXPORT_SX',1),('DOMESTIC_TM',0),('DOMESTIC_SX',0)) c(Bt,IsExp)
  JOIN (VALUES ('QTY'),('VALUE_USD'),('REVENUE_BVND')) m(Code) ON (m.Code <> 'VALUE_USD' OR c.IsExp = 1);
  -- G5: hợp đồng mua/bán theo tháng giao (kỳ của dòng = tháng giao hàng)
  INSERT @it (G,M,P,B,VK,PR,Req)
  SELECT N'G5', Code, 'COFFEE', NULL, 'ACTUAL', 'ANY', 0
  FROM (VALUES ('CTR_BUY_SIGNED'),('CTR_BUY_DELIVERED'),('CTR_SELL_SIGNED'),('CTR_SELL_DELIVERED')) v(Code);

  INSERT dbo.form_field (template_id, section_code, section_name, field_kind, item_id, channel_id, measure_id, value_kind, period_rel, is_required, sort_order)
  SELECT @tpl, s.G, s.Nm, 'CELL', p.id, b.id, m.id, i.VK, i.PR, i.Req, i.Ord
  FROM @it i
  JOIN @sec s ON s.G = i.G
  JOIN dbo.measure m ON m.code = i.M
  LEFT JOIN dbo.item p ON p.kind = 'COMMODITY' AND p.code = i.P
  LEFT JOIN dbo.item b ON b.kind = 'CHANNEL'   AND b.code = i.B;

  -- G6: các danh sách JSON (record). json_schema chỉ mô tả khóa cần có, backend dùng để kiểm payload.
  INSERT dbo.form_field (template_id, section_code, section_name, field_kind, record_type, json_schema, is_required, sort_order)
  SELECT @tpl, N'G6', s.Nm, 'LIST', v.rt, v.js, 0, 1000 + v.o
  FROM @sec s CROSS JOIN (VALUES
    ('LATE_DELIVERY', N'{"required":["direction","contract_no","counterparty","product","contract_qty_ton","delivered_qty_ton","days_late","reason","resolution"]}', 1),
    ('INVENTORY',     N'{"required":["category","warehouse","item_name","qty_ton"]}', 2),
    ('CLAIM',         N'{"required":["nature","party","counterparty","product","new_qty_ton","resolved_qty_ton","pending_qty_ton"]}', 3),
    ('OVERDUE',       N'{"required":["customer","invoice_no","amount_usd","overdue_days","resolution"]}', 4),
    ('NARRATIVE',     N'{"required":["type","content"]}', 5)) v(rt, js, o)
  WHERE s.G = N'G6';
END
GO
/*========== 6. BIỂU MẪU CHUYỂN TỪ BỘ CÀI MYSQL (giữ schema và API SQL Server hiện tại) ==========*/
DECLARE @templates TABLE (Code NVARCHAR(50), Name NVARCHAR(200), PeriodType VARCHAR(7));
INSERT @templates VALUES
 (N'BC_TUAN_KD',        N'Báo cáo tuần - Số liệu kinh doanh thực hiện', 'WEEK'),
 (N'BC_TUAN_PAKD',      N'Báo cáo tuần - PAKD phát sinh', 'WEEK'),
 (N'BC_TUAN_CAN_DOI',   N'Báo cáo tuần - Cân đối mua bán', 'WEEK'),
 (N'KH_TUAN_TIEP',      N'Kế hoạch kinh doanh tuần tiếp theo', 'WEEK'),
 (N'BC_THANG_HOP_DONG', N'Hợp đồng theo tháng giao hàng', 'MONTH'),
 (N'BC_TUAN_SAN_XUAT',  N'Báo cáo tuần - Sản xuất / nhập xuất kho', 'WEEK'),
 (N'KH_NAM_DON_VI',     N'Kế hoạch năm - kim ngạch, doanh thu, lợi nhuận', 'YEAR'),
 (N'KH_NAM_SAN_LUONG',  N'Kế hoạch năm - sản lượng theo mặt hàng', 'YEAR'),
 (N'DS_TRE_HAN',        N'Danh sách hợp đồng trễ hạn giao hàng', 'WEEK'),
 (N'DS_TON_KHO',        N'Danh sách tồn kho', 'WEEK'),
 (N'DS_QUA_HAN_TT',     N'Danh sách quá hạn thanh toán', 'WEEK'),
 (N'DS_KHIEU_NAI',      N'Danh sách khiếu nại hàng hóa', 'WEEK'),
 (N'DS_DANH_GIA',       N'Đánh giá thị trường / khó khăn / kiến nghị', 'WEEK'),
 (N'DS_CV_CHI_DAO',     N'Công việc theo chỉ đạo của Ban TGĐ', 'WEEK');
INSERT dbo.form_template (code, name, period_type)
SELECT s.Code, s.Name, s.PeriodType FROM @templates s
WHERE NOT EXISTS (SELECT 1 FROM dbo.form_template t WHERE t.code = s.Code);
UPDATE t SET name = s.Name
FROM dbo.form_template t JOIN @templates s ON s.Code = t.code;

DECLARE @cells TABLE (
  TemplateCode NVARCHAR(50), SectionCode NVARCHAR(50), SectionName NVARCHAR(250),
  ItemCode NVARCHAR(50) NULL, ChannelCode NVARCHAR(50) NULL, MeasureCode NVARCHAR(50),
  ValueKind VARCHAR(10), PeriodRel VARCHAR(4), IsRequired BIT, SortOrder INT IDENTITY(1,1)
);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, ChannelCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_TUAN_KD', N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', c.ItemCode, c.ChannelCode, m.Code, 'ACTUAL', 'SELF',
       CASE WHEN m.Code IN ('QTY','REVENUE_BVND') AND c.ChannelCode IN ('EXPORT_TM','DOMESTIC_TM') AND c.ItemCode = 'COFFEE' THEN 1 ELSE 0 END
FROM (VALUES ('COFFEE','EXPORT_TM',1),('COFFEE','EXPORT_SX',1),('COFFEE','EXPORT_FIX',1),
             ('COFFEE','DOMESTIC_TM',0),('COFFEE','DOMESTIC_SX',0),('PEPPER','DOMESTIC_TM',0)) c(ItemCode,ChannelCode,IsExport)
CROSS JOIN (VALUES ('QTY'),('VALUE_USD'),('REVENUE_BVND'),('PROFIT_MVND')) m(Code)
WHERE m.Code <> 'VALUE_USD' OR c.IsExport = 1;
INSERT @cells (TemplateCode, SectionCode, SectionName, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_TUAN_KD', N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN - chi phí gián tiếp và tỷ giá', Code, 'ACTUAL', 'SELF', 0
FROM (VALUES ('COST_MGMT'),('COST_DEPR'),('COST_LOAN'),('COST_OTHER'),('FX_RATE')) x(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_TUAN_PAKD', N'G2', N'II. PAKD PHÁT SINH', p.Code, m.Code, 'ACTUAL', 'SELF', 0
FROM (VALUES ('COFFEE'),('PEPPER')) p(Code)
CROSS JOIN (VALUES ('PAKD_QTY'),('PAKD_PROFIT_4C'),('PAKD_PROFIT_TM')) m(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_TUAN_CAN_DOI', N'G3', N'III. CÂN ĐỐI MUA BÁN', N'COFFEE', Code, 'ACTUAL', 'SELF', CASE WHEN Code = 'BAL_STOCK' THEN 1 ELSE 0 END
FROM (VALUES ('BAL_STOCK'),('BAL_CONSIGNED_OUT'),('BAL_BORROWED'),('BAL_BUY_UNDEL_FIXED'),('BAL_BUY_UNDEL_UNFIXED'),
             ('BAL_SELL_UNDEL_FIXED'),('BAL_SELL_UNDEL_UNFIXED'),('BAL_UNFIXED_BALANCE'),('BAL_ADJUSTMENT')) x(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, ChannelCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'KH_TUAN_TIEP', N'G4', N'IV. KẾ HOẠCH KINH DOANH TUẦN TIẾP THEO', N'COFFEE', c.Code, m.Code, 'NEXT_PLAN', 'NEXT', 0
FROM (VALUES ('EXPORT_TM',1),('EXPORT_SX',1),('DOMESTIC_TM',0),('DOMESTIC_SX',0)) c(Code,IsExport)
CROSS JOIN (VALUES ('QTY'),('VALUE_USD'),('REVENUE_BVND')) m(Code)
WHERE m.Code <> 'VALUE_USD' OR c.IsExport = 1;
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_THANG_HOP_DONG', N'G5', N'V. HỢP ĐỒNG THEO THÁNG GIAO HÀNG', N'COFFEE', Code, 'ACTUAL', 'SELF', 0
FROM (VALUES ('CTR_BUY_SIGNED'),('CTR_BUY_DELIVERED'),('CTR_SELL_SIGNED'),('CTR_SELL_DELIVERED')) x(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_TUAN_SAN_XUAT', N'G1', N'SẢN XUẤT & XUẤT KHO', p.Code, m.Code, 'ACTUAL', 'SELF', 0
FROM (VALUES ('ICF_SPRAY'),('ICF_JUICE'),('ICF_3IN1')) p(Code)
CROSS JOIN (VALUES ('PROD_QTY'),('ISSUE_QTY')) m(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_TUAN_SAN_XUAT', N'G2', N'NGUYÊN LIỆU', N'COFFEE', Code, 'ACTUAL', 'SELF', 0
FROM (VALUES ('RAW_IN_QTY'),('RAW_TO_PROD_QTY')) x(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, ChannelCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'BC_TUAN_SAN_XUAT', N'G3', N'HÀNG GỬI - DỊCH VỤ (gia công cà phê)', N'COFFEE', N'STORAGE_SERVICE', Code, 'ACTUAL', 'SELF', 0
FROM (VALUES ('PROD_QTY'),('ISSUE_QTY')) x(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, MeasureCode, ValueKind, PeriodRel, IsRequired)
SELECT N'KH_NAM_DON_VI', N'G1', N'KẾ HOẠCH NĂM CỦA ĐƠN VỊ', Code, 'PLAN', 'SELF', 0
FROM (VALUES ('VALUE_USD'),('REVENUE_BVND'),('PROFIT_MVND')) x(Code);
INSERT @cells (TemplateCode, SectionCode, SectionName, ItemCode, ChannelCode, MeasureCode, ValueKind, PeriodRel, IsRequired)
VALUES
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'COFFEE',N'EXPORT',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'COFFEE',N'DOMESTIC',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'PEPPER',N'EXPORT',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'RICE',N'EXPORT',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'RICE',N'DOMESTIC',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'CASHEW',N'EXPORT',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'CASHEW',N'SERVICE',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'INSTANT_COFFEE',N'EXPORT',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'INSTANT_COFFEE',N'DOMESTIC',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'INSTANT_COFFEE',NULL,N'PROD_QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'CASHEW_RAW',N'IMPORT',N'QTY','PLAN','SELF',0),
 (N'KH_NAM_SAN_LUONG',N'G1',N'KẾ HOẠCH SẢN LƯỢNG NĂM',N'COFFEE',N'SERVICE',N'ISSUE_QTY','PLAN','SELF',0);

DELETE f
FROM dbo.form_field f
JOIN dbo.form_template t ON t.id = f.template_id AND t.code = N'BC_THANG_HOP_DONG'
JOIN dbo.measure m ON m.id = f.measure_id
WHERE f.field_kind = 'CELL' AND f.period_rel = 'ANY'
  AND m.code IN ('CTR_BUY_SIGNED','CTR_BUY_DELIVERED','CTR_SELL_SIGNED','CTR_SELL_DELIVERED')
  AND EXISTS (
    SELECT 1 FROM dbo.form_field x
    WHERE x.template_id = f.template_id AND x.section_code = f.section_code
      AND x.item_key = f.item_key AND x.channel_key = f.channel_key AND x.measure_key = f.measure_key
      AND x.value_kind = f.value_kind AND x.period_rel = 'SELF' AND x.record_key = f.record_key
  );
UPDATE f SET period_rel = 'SELF'
FROM dbo.form_field f
JOIN dbo.form_template t ON t.id = f.template_id AND t.code = N'BC_THANG_HOP_DONG'
JOIN dbo.measure m ON m.id = f.measure_id
WHERE f.field_kind = 'CELL' AND f.period_rel = 'ANY'
  AND m.code IN ('CTR_BUY_SIGNED','CTR_BUY_DELIVERED','CTR_SELL_SIGNED','CTR_SELL_DELIVERED');

INSERT dbo.form_field (template_id, section_code, section_name, field_kind, item_id, channel_id, measure_id, value_kind, period_rel, is_required, sort_order)
SELECT t.id, c.SectionCode, c.SectionName, 'CELL', i.id, ch.id, m.id, c.ValueKind, c.PeriodRel, c.IsRequired, c.SortOrder
FROM @cells c
JOIN dbo.form_template t ON t.code = c.TemplateCode
JOIN dbo.measure m ON m.code = c.MeasureCode
LEFT JOIN dbo.item i ON i.kind = 'COMMODITY' AND i.code = c.ItemCode
LEFT JOIN dbo.item ch ON ch.kind = 'CHANNEL' AND ch.code = c.ChannelCode
WHERE NOT EXISTS (
  SELECT 1 FROM dbo.form_field f
  WHERE f.template_id = t.id AND f.section_code = c.SectionCode
    AND f.item_key = ISNULL(i.id,0) AND f.channel_key = ISNULL(ch.id,0) AND f.measure_key = m.id
    AND f.value_kind = c.ValueKind AND f.period_rel = c.PeriodRel AND f.record_key = ''
);
UPDATE f SET section_name = c.SectionName
FROM dbo.form_field f
JOIN dbo.form_template t ON t.id = f.template_id
JOIN @cells c ON c.TemplateCode = t.code AND c.SectionCode = f.section_code
JOIN dbo.measure m ON m.code = c.MeasureCode AND m.id = f.measure_id
LEFT JOIN dbo.item i ON i.kind = 'COMMODITY' AND i.code = c.ItemCode
LEFT JOIN dbo.item ch ON ch.kind = 'CHANNEL' AND ch.code = c.ChannelCode
WHERE f.field_kind = 'CELL' AND f.item_key = ISNULL(i.id,0) AND f.channel_key = ISNULL(ch.id,0)
  AND f.value_kind = c.ValueKind AND f.period_rel = c.PeriodRel AND f.record_key = '';
DECLARE @lists TABLE (Code NVARCHAR(50), Name NVARCHAR(250), RecordType VARCHAR(30), SchemaJson NVARCHAR(MAX), SortOrder INT IDENTITY(1,1));
INSERT @lists (Code, Name, RecordType, SchemaJson) VALUES
 (N'DS_TRE_HAN',N'Danh sách hợp đồng trễ hạn giao hàng','LATE_DELIVERY',N'{"required":["direction","counterparty"],"properties":{"direction":{"enum":["BUY","SELL"]},"contract_no":{"type":"string"},"counterparty":{"type":"string"},"contract_qty":{"type":"number"},"delivered_qty":{"type":"number"},"planned_date":{"type":"string"},"days_late":{"type":"integer"},"reason":{"type":"string"},"resolution":{"type":"string"}}}'),
 (N'DS_TON_KHO',N'Danh sách tồn kho','INVENTORY',N'{"required":["item_name","qty_ton"],"properties":{"warehouse":{"type":"string"},"item_code":{"type":"string"},"item_name":{"type":"string"},"qty_ton":{"type":"number"},"note":{"type":"string"}}}'),
 (N'DS_QUA_HAN_TT',N'Danh sách quá hạn thanh toán','OVERDUE',N'{"required":["customer"],"properties":{"customer":{"type":"string"},"invoice_no":{"type":"string"},"invoice_date":{"type":"string"},"amount_usd":{"type":"number"},"term_days":{"type":"integer"},"overdue_days":{"type":"integer"},"resolution":{"type":"string"}}}'),
 (N'DS_KHIEU_NAI',N'Danh sách khiếu nại hàng hóa','CLAIM',N'{"required":["nature","party"],"properties":{"nature":{"enum":["QUALITY","WEIGHT"]},"party":{"enum":["SELLER","BUYER"]},"counterparty":{"type":"string"},"product":{"type":"string"},"surveyor":{"type":"string"},"new_qty":{"type":"number"},"new_value_usd":{"type":"number"},"resolved_qty":{"type":"number"},"resolved_value_usd":{"type":"number"},"pending_qty":{"type":"number"},"pending_value_usd":{"type":"number"},"payment_status":{"enum":["IN_TERM","OVERDUE"]}}}'),
 (N'DS_DANH_GIA',N'Đánh giá thị trường / khó khăn / kiến nghị','NARRATIVE',N'{"required":["topic","content"],"properties":{"topic":{"enum":["MARKET","DIFFICULTY","PROPOSAL","OTHER"]},"content":{"type":"string"}}}'),
 (N'DS_CV_CHI_DAO',N'Công việc theo chỉ đạo của Ban TGĐ','DIRECTIVE',N'{"required":["task_title"],"properties":{"task_title":{"type":"string"},"assigned_date":{"type":"string"},"due":{"type":"string"},"progress":{"type":"string"},"remaining":{"type":"string"},"issues":{"type":"string"}}}');
INSERT dbo.form_field (template_id, section_code, section_name, field_kind, record_type, json_schema, sort_order)
SELECT t.id, N'LIST', l.Name, 'LIST', l.RecordType, l.SchemaJson, 1000 + l.SortOrder
FROM @lists l JOIN dbo.form_template t ON t.code = l.Code
WHERE NOT EXISTS (SELECT 1 FROM dbo.form_field f WHERE f.template_id = t.id AND f.field_kind = 'LIST' AND f.record_type = l.RecordType);
UPDATE f SET section_name = l.Name
FROM dbo.form_field f
JOIN dbo.form_template t ON t.id = f.template_id
JOIN @lists l ON l.Code = t.code AND l.RecordType = f.record_type
WHERE f.field_kind = 'LIST';
GO
-- Dọn dữ liệu mẫu cũ (nếu có), giữ nguyên mọi task/entry do người dùng tạo.
BEGIN TRY
  BEGIN TRAN;
  DECLARE @plan_tpl INT = (SELECT id FROM dbo.form_template WHERE code = N'PLAN-2026');
  IF @plan_tpl IS NOT NULL
  BEGIN
    DECLARE @seed_tasks TABLE (id INT PRIMARY KEY);
    INSERT @seed_tasks (id)
    SELECT id FROM dbo.task WHERE template_id = @plan_tpl AND assigned_by = N'seed';
    DELETE r FROM dbo.record r JOIN @seed_tasks s ON s.id = r.task_id;
    DELETE l FROM dbo.task_log l JOIN @seed_tasks s ON s.id = l.task_id;
    DELETE e FROM dbo.entry e JOIN @seed_tasks s ON s.id = e.task_id;
    DELETE t FROM dbo.task t JOIN @seed_tasks s ON s.id = t.id;
  END
  DELETE pr
  FROM dbo.price pr
  JOIN dbo.item i ON i.id = pr.item_id
  JOIN dbo.period p ON p.id = pr.period_id
  WHERE i.code = N'COFFEE' AND p.code = N'2026-M01' AND pr.currency_code = 'VND' AND pr.unit_price = 1000000;
  DELETE c
  FROM dbo.currency_rate c
  JOIN dbo.period p ON p.id = c.period_id
  WHERE c.currency_code = 'USD' AND p.code = N'2026-M01' AND c.rate_to_vnd = 26161;
  EXEC dbo.usp_total_refresh_year 2026;
  COMMIT;
END TRY
BEGIN CATCH
  IF @@TRANCOUNT > 0 ROLLBACK;
  THROW;
END CATCH;
GO
PRINT N'12_Seed: xong.';
