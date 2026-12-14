/*=====================================================================
 13_Seed_Zip_Updates.sql — phần bổ sung tương thích SQL Server từ files (4).zip
 Chạy sau 12_Seed.sql. Có thể chạy lại an toàn; không xóa task/entry của người dùng.
 Chỉ chuyển cấu hình và kế hoạch năm 2026; các procedure MySQL không chạy trên SQL Server.
=====================================================================*/
USE VDU;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
/*========== 1. ĐƠN VỊ CÒN THIẾU TRONG BỘ SEED HIỆN TẠI ==========*/
INSERT dbo.org_unit (code, name, unit_type, is_reporting, sort_order)
SELECT s.code, s.name, s.unit_type, 1, s.sort_order
FROM (VALUES
  (N'TCNS', N'Phòng Tổ chức nhân sự', 'DEPARTMENT', 30),
  (N'TCKT', N'Phòng Tài chính kế toán', 'DEPARTMENT', 31),
  (N'QTRR', N'Ban Quản trị rủi ro', 'DEPARTMENT', 32)
) s(code, name, unit_type, sort_order)
WHERE NOT EXISTS (SELECT 1 FROM dbo.org_unit u WHERE u.code = s.code);
GO
UPDATE child SET parent_id = parent.id, is_reporting = 1
FROM dbo.org_unit child
JOIN (VALUES (N'TCNS'), (N'TCKT'), (N'QTRR')) s(code) ON s.code = child.code
JOIN dbo.org_unit parent ON parent.code = N'VDU';
UPDATE unit
SET is_reporting = 1
FROM dbo.org_unit unit
WHERE unit.unit_type NOT IN ('COMPANY', 'GROUP')
  AND NOT EXISTS (SELECT 1 FROM dbo.org_unit child WHERE child.parent_id = unit.id AND child.is_active = 1);
GO
/*========== 2. CÁC BIỂU MẪU CHƯA CÓ TRONG BỘ CHUYỂN ĐỔI HIỆN TẠI ==========*/
IF NOT EXISTS (SELECT 1 FROM dbo.measure WHERE code = N'PAKD_PROFIT_TN')
  INSERT dbo.measure (code, name, uom_code, value_nature, agg_method, calc_mode, sort_order)
  VALUES (N'PAKD_PROFIT_TN', N'PAKD - Lợi nhuận CN Tây Ninh', 'MVND', 'FLOW', 'SUM', 'INPUT', 950);

IF NOT EXISTS (SELECT 1 FROM dbo.form_template WHERE code = N'BC_TUAN_TN')
  INSERT dbo.form_template (code, name, org_unit_id, period_type)
  SELECT N'BC_TUAN_TN', N'Báo cáo tuần - CN Tây Ninh', id, 'WEEK'
  FROM dbo.org_unit WHERE code = N'TN';
IF NOT EXISTS (SELECT 1 FROM dbo.form_template WHERE code = N'BC_TUAN_PHONG')
  INSERT dbo.form_template (code, name, period_type)
  VALUES (N'BC_TUAN_PHONG', N'Báo cáo tuần của phòng / ban', 'WEEK');

DECLARE @tn INT = (SELECT id FROM dbo.form_template WHERE code = N'BC_TUAN_TN');
DECLARE @cells TABLE (
  SectionCode NVARCHAR(50), SectionName NVARCHAR(250), ItemCode NVARCHAR(50) NULL,
  ChannelCode NVARCHAR(50) NULL, MeasureCode NVARCHAR(50), ValueKind VARCHAR(10),
  PeriodRel VARCHAR(4), SortOrder INT IDENTITY(1,1)
);
INSERT @cells (SectionCode, SectionName, ItemCode, ChannelCode, MeasureCode, ValueKind, PeriodRel) VALUES
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', N'CASHEW', N'PROCESSING', N'QTY', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', N'CASHEW_SHELL', N'DOMESTIC', N'QTY', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', N'OTHER_GOODS', N'WHOLESALE', N'REVENUE_BVND', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', N'OTHER_GOODS', N'WHOLESALE', N'PROFIT_MVND', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', N'RICE_ST25', N'RETAIL', N'QTY', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', NULL, N'RENTAL', N'REVENUE_BVND', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', NULL, N'RENTAL', N'PROFIT_MVND', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', NULL, NULL, N'COST_MGMT', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', NULL, NULL, N'COST_DEPR', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', NULL, NULL, N'COST_LOAN', 'ACTUAL', 'SELF'),
  (N'G1', N'I. SỐ LIỆU KINH DOANH THỰC HIỆN', NULL, NULL, N'COST_OTHER', 'ACTUAL', 'SELF'),
  (N'G2', N'II. TÌNH HÌNH KÝ KẾT HỢP ĐỒNG - PAKD', N'OTHER_GOODS', N'WHOLESALE', N'PAKD_QTY', 'ACTUAL', 'SELF'),
  (N'G2', N'II. TÌNH HÌNH KÝ KẾT HỢP ĐỒNG - PAKD', N'OTHER_GOODS', N'WHOLESALE', N'PAKD_PROFIT_TN', 'ACTUAL', 'SELF'),
  (N'G2', N'II. TÌNH HÌNH KÝ KẾT HỢP ĐỒNG - PAKD', N'CASHEW', N'PROCESSING', N'PAKD_QTY', 'ACTUAL', 'SELF'),
  (N'G2', N'II. TÌNH HÌNH KÝ KẾT HỢP ĐỒNG - PAKD', N'CASHEW', N'PROCESSING', N'PAKD_PROFIT_TN', 'ACTUAL', 'SELF'),
  (N'G2', N'II. TÌNH HÌNH KÝ KẾT HỢP ĐỒNG - PAKD', N'CASHEW_SHELL', N'DOMESTIC', N'PAKD_QTY', 'ACTUAL', 'SELF'),
  (N'G2', N'II. TÌNH HÌNH KÝ KẾT HỢP ĐỒNG - PAKD', N'CASHEW_SHELL', N'DOMESTIC', N'PAKD_PROFIT_TN', 'ACTUAL', 'SELF'),
  (N'G5', N'IV. KẾ HOẠCH KINH DOANH TUẦN TIẾP THEO', N'CASHEW', N'PROCESSING', N'QTY', 'NEXT_PLAN', 'NEXT'),
  (N'G5', N'IV. KẾ HOẠCH KINH DOANH TUẦN TIẾP THEO', N'CASHEW', N'PROCESSING', N'REVENUE_BVND', 'NEXT_PLAN', 'NEXT'),
  (N'G5', N'IV. KẾ HOẠCH KINH DOANH TUẦN TIẾP THEO', N'OTHER_GOODS', N'WHOLESALE', N'QTY', 'NEXT_PLAN', 'NEXT'),
  (N'G5', N'IV. KẾ HOẠCH KINH DOANH TUẦN TIẾP THEO', N'OTHER_GOODS', N'WHOLESALE', N'REVENUE_BVND', 'NEXT_PLAN', 'NEXT');

INSERT dbo.form_field (template_id, section_code, section_name, field_kind, item_id, channel_id, measure_id, value_kind, period_rel, sort_order)
SELECT @tn, c.SectionCode, c.SectionName, 'CELL', i.id, ch.id, m.id, c.ValueKind, c.PeriodRel,
       CASE c.SectionCode WHEN N'G1' THEN c.SortOrder WHEN N'G2' THEN 20 + c.SortOrder ELSE 50 + c.SortOrder END
FROM @cells c
JOIN dbo.measure m ON m.code = c.MeasureCode
LEFT JOIN dbo.item i ON i.kind = 'COMMODITY' AND i.code = c.ItemCode
LEFT JOIN dbo.item ch ON ch.kind = 'CHANNEL' AND ch.code = c.ChannelCode
WHERE NOT EXISTS (
  SELECT 1 FROM dbo.form_field f
  WHERE f.template_id = @tn AND f.section_code = c.SectionCode
    AND f.item_key = ISNULL(i.id, 0) AND f.channel_key = ISNULL(ch.id, 0)
    AND f.measure_id = m.id AND f.value_kind = c.ValueKind AND f.period_rel = c.PeriodRel
);
GO
DECLARE @forms TABLE (Code NVARCHAR(50), SectionCode NVARCHAR(50), SectionName NVARCHAR(250),
                      RecordType VARCHAR(30), SchemaJson NVARCHAR(MAX), SortOrder INT);
INSERT @forms VALUES
  (N'BC_TUAN_TN', N'G3', N'2. TỒN KHO', 'INVENTORY',
   N'{"title":"Danh sách tồn kho","addButtonLabel":"+ Thêm dòng tồn kho","required":["item_name"],"properties":{"item_name":{"title":"Sản phẩm","type":"string"},"qty_ton":{"title":"Tồn kho (tấn)","type":"number"},"note":{"title":"Ghi chú","type":"string"}}}', 40),
  (N'BC_TUAN_TN', N'G4', N'III. ĐÁNH GIÁ TÌNH HÌNH THỊ TRƯỜNG, KIẾN NGHỊ', 'NARRATIVE',
   N'{"title":"Đánh giá thị trường / kiến nghị","addButtonLabel":"+ Thêm nội dung","required":["content"],"properties":{"content":{"title":"Nội dung","type":"string"}}}', 50),
  (N'BC_TUAN_TN', N'G6', N'V. CÁC CÔNG VIỆC THEO CHỈ ĐẠO CỦA BAN TỔNG GIÁM ĐỐC', 'DIRECTIVE',
   N'{"title":"Công việc theo chỉ đạo","addButtonLabel":"+ Thêm công việc","required":["task_title"],"properties":{"task_title":{"title":"Công việc theo chỉ đạo","type":"string"},"assigned_date":{"title":"Ngày giao","type":"string","format":"date"},"due":{"title":"Thời gian hoàn thành","type":"string"},"progress":{"title":"Tiến độ","type":"string"},"remaining":{"title":"Công việc còn lại","type":"string"},"issues":{"title":"Vướng mắc, đề xuất","type":"string"}}}', 100),
  (N'BC_TUAN_PHONG', N'G1', N'CÁC CÔNG VIỆC THEO CHỈ ĐẠO CỦA BAN TỔNG GIÁM ĐỐC', 'DIRECTIVE',
   N'{"title":"Công việc theo chỉ đạo","addButtonLabel":"+ Thêm công việc","required":["task_title"],"properties":{"task_title":{"title":"Công việc theo chỉ đạo","type":"string"},"assigned_date":{"title":"Ngày giao","type":"string","format":"date"},"due":{"title":"Thời gian hoàn thành","type":"string"},"progress":{"title":"Tiến độ","type":"string"},"remaining":{"title":"Công việc còn lại","type":"string"},"issues":{"title":"Vướng mắc, đề xuất","type":"string"}}}', 100),
  (N'BC_TUAN_PHONG', N'G2', N'ỨNG DỤNG AI TẠI CÁC PHÒNG', 'AI_USAGE',
   N'{"title":"Ứng dụng AI","addButtonLabel":"+ Thêm nội dung","required":["content"],"properties":{"content":{"title":"Nội dung","type":"string"}}}', 101),
  (N'BC_TUAN_PHONG', N'G3', N'KẾ HOẠCH TUẦN TIẾP THEO', 'NEXT_PLAN_TEXT',
   N'{"title":"Kế hoạch tuần tiếp theo","addButtonLabel":"+ Thêm nội dung","required":["content"],"properties":{"content":{"title":"Nội dung","type":"string"}}}', 102);
INSERT dbo.form_field (template_id, section_code, section_name, field_kind, record_type, json_schema, sort_order)
SELECT t.id, f.SectionCode, f.SectionName, 'LIST', f.RecordType, f.SchemaJson, f.SortOrder
FROM @forms f JOIN dbo.form_template t ON t.code = f.Code
WHERE NOT EXISTS (
  SELECT 1 FROM dbo.form_field old
  WHERE old.template_id = t.id AND old.field_kind = 'LIST' AND old.record_type = f.RecordType
);
GO
/*========== 3. KẾ HOẠCH 2026 TỪ SEED MYSQL, CHUYỂN VÀO HAI BIỂU MẪU NĂM HIỆN CÓ ==========*/
DECLARE @yp INT = (SELECT id FROM dbo.period WHERE period_type = 'YEAR' AND period_year = 2026);
IF @yp IS NULL
BEGIN
  EXEC dbo.usp_period_generate 2026, 'END';
  SET @yp = (SELECT id FROM dbo.period WHERE period_type = 'YEAR' AND period_year = 2026);
END;

DECLARE @plan TABLE (
  TemplateCode NVARCHAR(50), UnitCode NVARCHAR(30), ItemCode NVARCHAR(50) NULL,
  ChannelCode NVARCHAR(50) NULL, MeasureCode NVARCHAR(50), Value DECIMAL(24,6)
);
INSERT @plan VALUES
  (N'KH_NAM_DON_VI',N'XNK',NULL,NULL,N'VALUE_USD',750000000),
  (N'KH_NAM_DON_VI',N'XKG',NULL,NULL,N'VALUE_USD',53000000),
  (N'KH_NAM_DON_VI',N'BC',NULL,NULL,N'VALUE_USD',35000000),
  (N'KH_NAM_DON_VI',N'BP',NULL,NULL,N'VALUE_USD',14000000),
  (N'KH_NAM_DON_VI',N'NMHT',NULL,NULL,N'VALUE_USD',42000000),
  (N'KH_NAM_DON_VI',N'BMT',NULL,NULL,N'VALUE_USD',90000000),
  (N'KH_NAM_DON_VI',N'DAKMIL',NULL,NULL,N'VALUE_USD',2500000),
  (N'KH_NAM_DON_VI',N'XNK',NULL,NULL,N'REVENUE_BVND',20000),
  (N'KH_NAM_DON_VI',N'XKG',NULL,NULL,N'REVENUE_BVND',1390),
  (N'KH_NAM_DON_VI',N'BC',NULL,NULL,N'REVENUE_BVND',920),
  (N'KH_NAM_DON_VI',N'BP',NULL,NULL,N'REVENUE_BVND',365),
  (N'KH_NAM_DON_VI',N'NMHT',NULL,NULL,N'REVENUE_BVND',1450),
  (N'KH_NAM_DON_VI',N'DT',NULL,NULL,N'REVENUE_BVND',1071),
  (N'KH_NAM_DON_VI',N'TN',NULL,NULL,N'REVENUE_BVND',110),
  (N'KH_NAM_DON_VI',N'BMT',NULL,NULL,N'REVENUE_BVND',5120),
  (N'KH_NAM_DON_VI',N'TTTM',NULL,NULL,N'REVENUE_BVND',3790),
  (N'KH_NAM_DON_VI',N'DAKMIL',NULL,NULL,N'REVENUE_BVND',9270),
  (N'KH_NAM_DON_VI',N'XNK',NULL,NULL,N'PROFIT_MVND',42000),
  (N'KH_NAM_DON_VI',N'XKG',NULL,NULL,N'PROFIT_MVND',7000),
  (N'KH_NAM_DON_VI',N'BC',NULL,NULL,N'PROFIT_MVND',21000),
  (N'KH_NAM_DON_VI',N'BP',NULL,NULL,N'PROFIT_MVND',5000),
  (N'KH_NAM_DON_VI',N'DT',NULL,NULL,N'PROFIT_MVND',1000),
  (N'KH_NAM_DON_VI',N'TN',NULL,NULL,N'PROFIT_MVND',7000),
  (N'KH_NAM_DON_VI',N'BMT',NULL,NULL,N'PROFIT_MVND',21000),
  (N'KH_NAM_DON_VI',N'TTTM',NULL,NULL,N'PROFIT_MVND',3000),
  (N'KH_NAM_DON_VI',N'DAKMIL',NULL,NULL,N'PROFIT_MVND',23500),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'COFFEE',N'EXPORT',N'QTY',182500),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'COFFEE',N'DOMESTIC',N'QTY',132000),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'PEPPER',N'EXPORT',N'QTY',2700),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'RICE',N'EXPORT',N'QTY',132000),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'RICE',N'DOMESTIC',N'QTY',102000),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'CASHEW',N'EXPORT',N'QTY',4500),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'CASHEW',N'SERVICE',N'QTY',3200),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'INSTANT_COFFEE',N'EXPORT',N'QTY',2200),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'INSTANT_COFFEE',N'DOMESTIC',N'QTY',1300),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'INSTANT_COFFEE',NULL,N'PROD_QTY',3500),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'CASHEW_RAW',N'IMPORT',N'QTY',16500),
  (N'KH_NAM_SAN_LUONG',N'VDU',N'COFFEE',N'SERVICE',N'ISSUE_QTY',57000);

INSERT dbo.task (template_id, org_unit_id, period_id, status, assigned_by, submitted_by, submitted_at, completed_by, completed_at)
SELECT DISTINCT t.id, u.id, @yp, 'COMPLETED', N'seed', N'seed', SYSUTCDATETIME(), N'seed', SYSUTCDATETIME()
FROM @plan p
JOIN dbo.form_template t ON t.code = p.TemplateCode
JOIN dbo.org_unit u ON u.code = p.UnitCode
WHERE NOT EXISTS (
  SELECT 1 FROM dbo.task existing
  WHERE existing.template_id = t.id AND existing.org_unit_id = u.id AND existing.period_id = @yp
);

INSERT dbo.task_log (task_id, action, from_status, to_status, actor, note)
SELECT t.id, ev.action, ev.from_status, ev.to_status, N'seed', N'Kế hoạch năm 2026 chuyển từ seed MySQL'
FROM dbo.task t
JOIN dbo.form_template ft ON ft.id = t.template_id AND ft.code IN (N'KH_NAM_DON_VI', N'KH_NAM_SAN_LUONG')
CROSS JOIN (VALUES
  ('ASSIGN', CAST(NULL AS VARCHAR(9)), 'ASSIGNED'),
  ('SUBMIT', 'ASSIGNED', 'SUBMITTED'),
  ('COMPLETE', 'SUBMITTED', 'COMPLETED')
) ev(action, from_status, to_status)
WHERE t.period_id = @yp AND t.assigned_by = N'seed'
  AND NOT EXISTS (SELECT 1 FROM dbo.task_log l WHERE l.task_id = t.id);

INSERT dbo.entry (task_id, item_id, channel_id, measure_id, period_id, value_kind, num_value)
SELECT task.id, item.id, channel.id, measure.id, @yp, 'PLAN', p.Value
FROM @plan p
JOIN dbo.form_template template ON template.code = p.TemplateCode
JOIN dbo.org_unit unit ON unit.code = p.UnitCode
JOIN dbo.task task ON task.template_id = template.id AND task.org_unit_id = unit.id AND task.period_id = @yp
  AND task.assigned_by = N'seed'
JOIN dbo.measure measure ON measure.code = p.MeasureCode
LEFT JOIN dbo.item item ON item.kind = 'COMMODITY' AND item.code = p.ItemCode
LEFT JOIN dbo.item channel ON channel.kind = 'CHANNEL' AND channel.code = p.ChannelCode
WHERE NOT EXISTS (
  SELECT 1 FROM dbo.entry existing
  WHERE existing.task_id = task.id AND existing.item_key = ISNULL(item.id, 0)
    AND existing.channel_key = ISNULL(channel.id, 0) AND existing.measure_id = measure.id
    AND existing.value_kind = 'PLAN' AND existing.period_id = @yp
);
EXEC dbo.usp_total_refresh_year 2026;
GO
PRINT N'13_Seed_Zip_Updates: xong.';
