/*=====================================================================
 20_Meta_Report.sql — SQL Server 2016 SP1+ — chạy SAU 10/11/12/13, an toàn chạy lại nhiều lần
 Không xóa/sửa dữ liệu cũ. Thêm:
   A. measure_group + cột phụ của measure     : nhóm chỉ tiêu, số lẻ hiển thị, chỉ tiêu do admin tạo trên UI
   B. report_def / report_block / report_col  : ĐỊNH NGHĨA DASHBOARD nằm trong dữ liệu (admin chỉnh trên giao diện)
      report_row_override                     : ẩn/đổi tên/xếp lại 1 dòng của khối
   C. audit_log                               : nhật ký thay đổi danh mục / định nghĩa dashboard (backend ghi)
   D. entry_history                           : trigger tự lưu giá trị cũ khi số liệu bị sửa/xóa
   E. Trigger toàn vẹn: kỳ đã khóa không cho sửa số liệu; cây org_unit / item không được tạo vòng lặp
 Nguyên tắc: thêm đơn vị / mặt hàng / chỉ tiêu / cột dashboard = thêm DÒNG, không thêm BẢNG.
=====================================================================*/
USE VDU;
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
/*================ A. NHÓM CHỈ TIÊU ================*/
IF OBJECT_ID('dbo.measure_group','U') IS NULL
CREATE TABLE dbo.measure_group (
  id         INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_measure_group PRIMARY KEY,
  code       NVARCHAR(30)  NOT NULL CONSTRAINT UQ_measure_group_code UNIQUE,
  name       NVARCHAR(100) NOT NULL,
  sort_order INT NOT NULL CONSTRAINT DF_measure_group_ord DEFAULT 0
);
GO
IF COL_LENGTH('dbo.measure','group_id') IS NULL
  ALTER TABLE dbo.measure ADD group_id INT NULL CONSTRAINT FK_measure_group REFERENCES dbo.measure_group(id);
IF COL_LENGTH('dbo.measure','decimals') IS NULL
  ALTER TABLE dbo.measure ADD decimals TINYINT NOT NULL CONSTRAINT DF_measure_dec DEFAULT 0;
IF COL_LENGTH('dbo.measure','is_custom') IS NULL
  ALTER TABLE dbo.measure ADD is_custom BIT NOT NULL CONSTRAINT DF_measure_custom DEFAULT 0;
IF COL_LENGTH('dbo.measure','description') IS NULL
  ALTER TABLE dbo.measure ADD description NVARCHAR(500) NULL;
GO
-- đánh dấu chỉ tiêu admin đã tạo bằng form designer (mã CUSTOM_*)
UPDATE dbo.measure SET is_custom = 1 WHERE LEFT(code, 7) = N'CUSTOM_' AND is_custom = 0;
GO
INSERT dbo.measure_group (code, name, sort_order)
SELECT v.code, v.name, v.ord FROM (VALUES
  (N'TRADE',   N'Kim ngạch & doanh thu', 10),
  (N'VOLUME',  N'Sản lượng & hàng hóa',  20),
  (N'PROFIT',  N'Lợi nhuận',             30),
  (N'COST',    N'Chi phí',               40),
  (N'PAKD',    N'Phương án kinh doanh',  50),
  (N'BALANCE', N'Cân đối hợp đồng',      60),
  (N'OTHER',   N'Khác',                  90)) v(code, name, ord)
WHERE NOT EXISTS (SELECT 1 FROM dbo.measure_group g WHERE g.code = v.code);
GO
UPDATE m SET group_id = g.id
FROM dbo.measure m
JOIN dbo.measure_group g ON g.code = CASE
     WHEN m.code IN (N'VALUE_USD', N'REVENUE_BVND', N'VALUE_VND', N'AMOUNT_VND', N'REVENUE_CALC_BVND', N'FX_RATE') THEN N'TRADE'
     WHEN m.code IN (N'QTY', N'PROD_QTY', N'ISSUE_QTY', N'RAW_IN_QTY', N'RAW_TO_PROD_QTY') THEN N'VOLUME'
     WHEN m.code IN (N'PROFIT_MVND', N'NET_PROFIT') THEN N'PROFIT'
     WHEN m.code LIKE N'COST[_]%' THEN N'COST'
     WHEN m.code LIKE N'PAKD[_]%' THEN N'PAKD'
     WHEN m.code LIKE N'BAL[_]%' OR m.code LIKE N'CTR[_]%' THEN N'BALANCE'
     ELSE N'OTHER' END
WHERE m.group_id IS NULL;
GO
UPDATE dbo.measure SET decimals = CASE
     WHEN uom_code IN ('TON') THEN 1 WHEN uom_code IN ('BVND') THEN 2 ELSE 0 END
WHERE decimals = 0 AND uom_code IN ('TON','BVND');
GO
/*================ B. ĐỊNH NGHĨA DASHBOARD ================*/
IF OBJECT_ID('dbo.report_def','U') IS NULL
CREATE TABLE dbo.report_def (
  id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_report_def PRIMARY KEY,
  code        NVARCHAR(40)  NOT NULL CONSTRAINT UQ_report_def_code UNIQUE,
  name        NVARCHAR(200) NOT NULL,
  description NVARCHAR(500) NULL,
  is_default  BIT NOT NULL CONSTRAINT DF_report_def_def DEFAULT 0,
  is_active   BIT NOT NULL CONSTRAINT DF_report_def_act DEFAULT 1,
  sort_order  INT NOT NULL CONSTRAINT DF_report_def_ord DEFAULT 0,
  created_by  NVARCHAR(100) NULL,
  created_at  DATETIME2(0) NOT NULL CONSTRAINT DF_report_def_cr DEFAULT SYSUTCDATETIME(),
  updated_at  DATETIME2(0) NULL,
  row_ver     ROWVERSION NOT NULL,
  CONSTRAINT CK_report_def_code CHECK (code NOT LIKE N'%[^A-Za-z0-9_-]%')
);
GO
-- chỉ 1 báo cáo mặc định đang hoạt động
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_report_def_default' AND object_id = OBJECT_ID('dbo.report_def'))
  CREATE UNIQUE INDEX UX_report_def_default ON dbo.report_def(is_default) WHERE is_default = 1;
GO
IF OBJECT_ID('dbo.report_block','U') IS NULL
CREATE TABLE dbo.report_block (
  id             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_report_block PRIMARY KEY,
  report_id      INT NOT NULL CONSTRAINT FK_report_block_rep REFERENCES dbo.report_def(id) ON DELETE CASCADE,
  code           NVARCHAR(40)  NOT NULL,
  title          NVARCHAR(250) NOT NULL,
  sort_order     INT NOT NULL CONSTRAINT DF_report_block_ord DEFAULT 0,
  row_source     VARCHAR(4) NOT NULL CONSTRAINT CK_report_block_src CHECK (row_source IN ('UNIT','ITEM')),
                 -- UNIT: mỗi dòng 1 đơn vị (cây org_unit)  |  ITEM: mỗi dòng 1 mặt hàng (cây item) của 1 đơn vị
  root_unit_id   INT NULL CONSTRAINT FK_report_block_unit  REFERENCES dbo.org_unit(id),  -- UNIT: gốc cây (NULL = gốc công ty)
  root_item_id   INT NULL CONSTRAINT FK_report_block_item  REFERENCES dbo.item(id),      -- ITEM: gốc cây (NULL = các nhóm hàng gốc)
  fixed_unit_id  INT NULL CONSTRAINT FK_report_block_fixed REFERENCES dbo.org_unit(id),  -- ITEM: lấy số của đơn vị nào (NULL = gốc công ty)
  max_depth      TINYINT NOT NULL CONSTRAINT DF_report_block_depth DEFAULT 9,
  include_groups BIT NOT NULL CONSTRAINT DF_report_block_grp DEFAULT 1,   -- 0 = chỉ hiện đơn vị nhập báo cáo (ẩn dòng nhóm)
  hide_empty     BIT NOT NULL CONSTRAINT DF_report_block_empty DEFAULT 1, -- ẩn dòng không có số liệu
  show_total     BIT NOT NULL CONSTRAINT DF_report_block_tot DEFAULT 1,
  total_label    NVARCHAR(100) NULL,
  CONSTRAINT UQ_report_block UNIQUE (report_id, code),
  CONSTRAINT CK_report_block_code CHECK (code NOT LIKE N'%[^A-Za-z0-9_-]%')
);
GO
IF OBJECT_ID('dbo.report_col','U') IS NULL
CREATE TABLE dbo.report_col (
  id           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_report_col PRIMARY KEY,
  block_id     INT NOT NULL CONSTRAINT FK_report_col_block REFERENCES dbo.report_block(id) ON DELETE CASCADE,
  col_key      VARCHAR(30)   NOT NULL,     -- tên dùng trong công thức của cột EXPR, vd ytd_kn
  header       NVARCHAR(150) NOT NULL,
  group_header NVARCHAR(150) NULL,         -- tiêu đề nhóm cột (hàng 1 của header 2 tầng), vd "KIM NGẠCH XNK (USD)"
  col_type     VARCHAR(7) NOT NULL CONSTRAINT CK_report_col_type CHECK (col_type IN ('MEASURE','EXPR')),
  measure_id   INT NULL CONSTRAINT FK_report_col_meas REFERENCES dbo.measure(id),
  basis        VARCHAR(6) NULL CONSTRAINT CK_report_col_basis CHECK (basis IN ('PERIOD','YTD','PY','PLAN')),
               -- PERIOD = số tuần | YTD = lũy kế năm | PY = lũy kế cùng kỳ năm trước | PLAN = kế hoạch năm
  item_id      INT NULL CONSTRAINT FK_report_col_item REFERENCES dbo.item(id),   -- khối UNIT: chỉ lấy 1 mặt hàng
  channel_id   INT NULL CONSTRAINT FK_report_col_chan REFERENCES dbo.item(id),   -- chỉ lấy 1 loại hình (xuất khẩu/nội địa...)
  formula      NVARCHAR(300) NULL,         -- EXPR: dùng col_key của các cột khác trong cùng khối: ytd_kn / plan_kn
  fmt          VARCHAR(7) NOT NULL CONSTRAINT DF_report_col_fmt DEFAULT 'NUMBER' CONSTRAINT CK_report_col_fmt CHECK (fmt IN ('NUMBER','PERCENT','DELTA')),
  decimals     TINYINT NOT NULL CONSTRAINT DF_report_col_dec DEFAULT 0,
  is_kpi       BIT NOT NULL CONSTRAINT DF_report_col_kpi DEFAULT 0,   -- hiện thành thẻ KPI + biểu đồ đầu trang
  sort_order   INT NOT NULL CONSTRAINT DF_report_col_ord DEFAULT 0,
  CONSTRAINT UQ_report_col_key UNIQUE (block_id, col_key),
  CONSTRAINT CK_report_col_key CHECK (col_key NOT LIKE '%[^A-Za-z0-9_]%' AND col_key LIKE '[A-Za-z_]%'),
  CONSTRAINT CK_report_col_shape CHECK (
    (col_type = 'MEASURE' AND measure_id IS NOT NULL AND basis IS NOT NULL AND formula IS NULL)
 OR (col_type = 'EXPR'    AND formula IS NOT NULL AND measure_id IS NULL AND basis IS NULL))
);
GO
IF OBJECT_ID('dbo.report_row_override','U') IS NULL
CREATE TABLE dbo.report_row_override (
  id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_report_row_ovr PRIMARY KEY,
  block_id    INT NOT NULL CONSTRAINT FK_report_row_ovr_block REFERENCES dbo.report_block(id) ON DELETE CASCADE,
  org_unit_id INT NULL CONSTRAINT FK_report_row_ovr_unit REFERENCES dbo.org_unit(id),
  item_id     INT NULL CONSTRAINT FK_report_row_ovr_item REFERENCES dbo.item(id),
  label       NVARCHAR(200) NULL,          -- đổi tên hiển thị
  is_hidden   BIT NOT NULL CONSTRAINT DF_report_row_ovr_hid DEFAULT 0,
  sort_order  INT NULL,                    -- NULL = giữ thứ tự cây
  CONSTRAINT CK_report_row_ovr_one CHECK ((org_unit_id IS NULL AND item_id IS NOT NULL) OR (org_unit_id IS NOT NULL AND item_id IS NULL))
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'UX_report_row_ovr' AND object_id = OBJECT_ID('dbo.report_row_override'))
  CREATE UNIQUE INDEX UX_report_row_ovr ON dbo.report_row_override(block_id, org_unit_id, item_id);
GO
/*================ C. NHẬT KÝ THAY ĐỔI (backend ghi) ================*/
IF OBJECT_ID('dbo.audit_log','U') IS NULL
CREATE TABLE dbo.audit_log (
  id         BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_audit_log PRIMARY KEY,
  table_name SYSNAME NOT NULL,
  pk_value   NVARCHAR(60) NULL,
  action     VARCHAR(10) NOT NULL CONSTRAINT CK_audit_log_action CHECK (action IN ('INSERT','UPDATE','DELETE','RECALC')),
  old_json   NVARCHAR(MAX) NULL CONSTRAINT CK_audit_log_old CHECK (old_json IS NULL OR ISJSON(old_json) = 1),
  new_json   NVARCHAR(MAX) NULL CONSTRAINT CK_audit_log_new CHECK (new_json IS NULL OR ISJSON(new_json) = 1),
  actor      NVARCHAR(100) NULL,
  created_at DATETIME2(3) NOT NULL CONSTRAINT DF_audit_log_cr DEFAULT SYSUTCDATETIME()
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_audit_log_tbl' AND object_id = OBJECT_ID('dbo.audit_log'))
  CREATE INDEX IX_audit_log_tbl ON dbo.audit_log(table_name, created_at DESC);
GO
/*================ D. LỊCH SỬ SỬA SỐ LIỆU ================*/
IF OBJECT_ID('dbo.entry_history','U') IS NULL
CREATE TABLE dbo.entry_history (
  id         BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_entry_history PRIMARY KEY,
  entry_id   BIGINT NOT NULL,
  task_id    INT NOT NULL,
  item_id    INT NULL, channel_id INT NULL,
  measure_id INT NOT NULL, period_id INT NOT NULL, value_kind VARCHAR(10) NOT NULL,
  op         CHAR(1) NOT NULL CONSTRAINT CK_entry_history_op CHECK (op IN ('U','D')),
  old_value  DECIMAL(24,6) NOT NULL,
  new_value  DECIMAL(24,6) NULL,
  changed_at DATETIME2(3) NOT NULL CONSTRAINT DF_entry_history_at DEFAULT SYSUTCDATETIME()
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_entry_history_task' AND object_id = OBJECT_ID('dbo.entry_history'))
  CREATE INDEX IX_entry_history_task ON dbo.entry_history(task_id, changed_at);
GO
CREATE OR ALTER TRIGGER dbo.trg_entry_history ON dbo.entry AFTER UPDATE, DELETE AS
BEGIN
  SET NOCOUNT ON;
  IF EXISTS (SELECT 1 FROM inserted)      -- UPDATE: chỉ ghi khi giá trị thật sự đổi
    INSERT dbo.entry_history (entry_id, task_id, item_id, channel_id, measure_id, period_id, value_kind, op, old_value, new_value)
    SELECT d.id, d.task_id, d.item_id, d.channel_id, d.measure_id, d.period_id, d.value_kind, 'U', d.num_value, i.num_value
    FROM deleted d JOIN inserted i ON i.id = d.id WHERE i.num_value <> d.num_value;
  ELSE                                    -- DELETE
    INSERT dbo.entry_history (entry_id, task_id, item_id, channel_id, measure_id, period_id, value_kind, op, old_value, new_value)
    SELECT d.id, d.task_id, d.item_id, d.channel_id, d.measure_id, d.period_id, d.value_kind, 'D', d.num_value, NULL FROM deleted d;
END
GO
/*================ E. TOÀN VẸN ================*/
-- kỳ đã khóa (period.is_closed = 1) thì không thêm/sửa/xóa số liệu và danh sách của báo cáo thuộc kỳ đó
CREATE OR ALTER TRIGGER dbo.trg_entry_period_lock ON dbo.entry AFTER INSERT, UPDATE, DELETE AS
BEGIN
  SET NOCOUNT ON;
  IF EXISTS (SELECT 1 FROM (SELECT task_id FROM inserted UNION SELECT task_id FROM deleted) x
             JOIN dbo.task t ON t.id = x.task_id JOIN dbo.period p ON p.id = t.period_id WHERE p.is_closed = 1)
  BEGIN
    RAISERROR(N'Kỳ báo cáo đã khóa, không được sửa số liệu.', 16, 1);
    ROLLBACK TRANSACTION;
  END
END
GO
CREATE OR ALTER TRIGGER dbo.trg_record_period_lock ON dbo.record AFTER INSERT, UPDATE, DELETE AS
BEGIN
  SET NOCOUNT ON;
  IF EXISTS (SELECT 1 FROM (SELECT task_id FROM inserted UNION SELECT task_id FROM deleted) x
             JOIN dbo.task t ON t.id = x.task_id JOIN dbo.period p ON p.id = t.period_id WHERE p.is_closed = 1)
  BEGIN
    RAISERROR(N'Kỳ báo cáo đã khóa, không được sửa danh sách chi tiết.', 16, 1);
    ROLLBACK TRANSACTION;
  END
END
GO
-- cây đơn vị không được có vòng lặp (A là cha của B, B là cha của A...)
CREATE OR ALTER TRIGGER dbo.trg_org_unit_nocycle ON dbo.org_unit AFTER INSERT, UPDATE AS
BEGIN
  SET NOCOUNT ON;
  IF NOT UPDATE(parent_id) RETURN;
  DECLARE @bad INT = 0;
  ;WITH c AS (
    SELECT i.id AS start_id, i.parent_id AS cur, 1 AS d FROM inserted i WHERE i.parent_id IS NOT NULL
    UNION ALL
    SELECT c.start_id, o.parent_id, c.d + 1 FROM c JOIN dbo.org_unit o ON o.id = c.cur WHERE o.parent_id IS NOT NULL AND c.d < 60
  )
  SELECT @bad = COUNT(*) FROM c WHERE cur = start_id OPTION (MAXRECURSION 100);
  IF @bad > 0
  BEGIN
    RAISERROR(N'Cây đơn vị bị lặp vòng: một đơn vị không thể là cấp trên của chính cấp trên nó.', 16, 1);
    ROLLBACK TRANSACTION;
  END
END
GO
CREATE OR ALTER TRIGGER dbo.trg_item_nocycle ON dbo.item AFTER INSERT, UPDATE AS
BEGIN
  SET NOCOUNT ON;
  IF NOT UPDATE(parent_id) RETURN;
  DECLARE @bad INT = 0;
  ;WITH c AS (
    SELECT i.id AS start_id, i.parent_id AS cur, 1 AS d FROM inserted i WHERE i.parent_id IS NOT NULL
    UNION ALL
    SELECT c.start_id, o.parent_id, c.d + 1 FROM c JOIN dbo.item o ON o.id = c.cur WHERE o.parent_id IS NOT NULL AND c.d < 60
  )
  SELECT @bad = COUNT(*) FROM c WHERE cur = start_id OPTION (MAXRECURSION 100);
  IF @bad > 0
  BEGIN
    RAISERROR(N'Cây hàng hóa / loại hình bị lặp vòng.', 16, 1);
    ROLLBACK TRANSACTION;
  END
END
GO
-- cột dashboard chỉ được trỏ tới chỉ tiêu / hàng hóa đang tồn tại; xóa cứng danh mục đã dùng bị FK chặn, nên backend chỉ "ngưng dùng" (is_active = 0)
/*================ F. VIEW KIỂM TRA ================*/
CREATE OR ALTER VIEW dbo.vw_report_cols AS
SELECT d.code AS report_code, b.code AS block_code, b.title AS block_title, c.sort_order, c.col_key, c.group_header, c.header,
       c.col_type, m.code AS measure_code, c.basis, i.code AS item_code, ch.code AS channel_code, c.formula, c.fmt, c.is_kpi
FROM dbo.report_col c
JOIN dbo.report_block b ON b.id = c.block_id
JOIN dbo.report_def d   ON d.id = b.report_id
LEFT JOIN dbo.measure m ON m.id = c.measure_id
LEFT JOIN dbo.item i    ON i.id = c.item_id
LEFT JOIN dbo.item ch   ON ch.id = c.channel_id;
GO
PRINT N'20_Meta_Report: xong.';
