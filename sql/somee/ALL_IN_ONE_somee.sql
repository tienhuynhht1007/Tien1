/* Somee: chạy file này trong database Somee đã tạo sẵn (đã bỏ CREATE DATABASE / USE VDU) */
GO

-- ===== 10_Schema.sql =====
/*=====================================================================
 10_Schema.sql — SQL Server 2016 SP1+ — HƯỚNG E: 1 database, 14 bảng cố định
 Không bảng nào tăng theo số chi nhánh / mặt hàng. Thêm hạt điều = thêm 1 dòng ở item + gắn vào form_field.
 Thay cho 13 database cũ (không còn push/pull đồng bộ).
   org_unit      cây công ty -> văn phòng -> XNK, BMT...
   app_user      Admin và User chung 1 bảng (user_role + org_unit_id phụ trách)
   item          cây hàng hóa (kind=COMMODITY: nhóm->sản phẩm->chủng loại) và kênh (kind=CHANNEL: xuất khẩu/nội địa...)
   measure       chỉ tiêu + cách gộp (agg_method) + cách tính (calc_mode: INPUT / PRICE / EXPR / FX)
   period        ngày, tuần, tháng, quý, năm có parent_id
   currency_rate, price   tỷ giá và đơn giá theo kỳ
   form_template, form_field   biểu mẫu = các ô (mặt hàng x chỉ tiêu) và các danh sách (record)
   task          admin giao biểu mẫu cho đơn vị trong 1 kỳ (hạn nộp, trạng thái)
   task_log      lịch sử giao, bắt đầu, gửi, duyệt, trả báo cáo
   entry         số liệu nhập: task, mặt hàng, kênh, chỉ tiêu, kỳ, giá trị (kế hoạch năm = value_kind 'PLAN')
   record        danh sách dạng JSON (hợp đồng trễ, tồn kho, khiếu nại, ghi chú...)
   total         KẾT QUẢ do usp_total_refresh sinh ra, không nhập tay
=====================================================================*/
GO
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
IF OBJECT_ID('dbo.org_unit','U') IS NULL
CREATE TABLE dbo.org_unit (
  id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_org_unit PRIMARY KEY,
  parent_id   INT NULL CONSTRAINT FK_org_unit_parent REFERENCES dbo.org_unit(id),
  code        NVARCHAR(30)  NOT NULL CONSTRAINT UQ_org_unit_code UNIQUE,
  name        NVARCHAR(200) NOT NULL,
  unit_type   VARCHAR(12)   NOT NULL CONSTRAINT CK_org_unit_type CHECK (unit_type IN ('COMPANY','GROUP','BRANCH','DEPARTMENT','FACTORY','CENTER')),
  is_reporting BIT NOT NULL CONSTRAINT DF_org_unit_rep DEFAULT 0,   -- 1 = đơn vị nhập báo cáo (được giao task)
  sort_order  INT NOT NULL CONSTRAINT DF_org_unit_ord DEFAULT 0,
  is_active   BIT NOT NULL CONSTRAINT DF_org_unit_act DEFAULT 1
);
GO
IF OBJECT_ID('dbo.app_user','U') IS NULL
CREATE TABLE dbo.app_user (
  id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_app_user PRIMARY KEY,
  username      NVARCHAR(60)  NOT NULL CONSTRAINT UQ_app_user_name UNIQUE,
  full_name     NVARCHAR(150) NOT NULL,
  email         NVARCHAR(150) NULL,
  password_hash NVARCHAR(255) NULL,                       -- backend (bcrypt/argon2) tự xử lý
  user_role     VARCHAR(5)    NOT NULL CONSTRAINT CK_app_user_role CHECK (user_role IN ('ADMIN','USER')),
  org_unit_id   INT NOT NULL CONSTRAINT FK_app_user_unit REFERENCES dbo.org_unit(id),   -- đơn vị phụ trách (ADMIN: gốc công ty)
  is_active     BIT NOT NULL CONSTRAINT DF_app_user_act DEFAULT 1,
  created_at    DATETIME2(0) NOT NULL CONSTRAINT DF_app_user_cr DEFAULT SYSUTCDATETIME()
);
GO
IF OBJECT_ID('dbo.item','U') IS NULL
CREATE TABLE dbo.item (
  id         INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_item PRIMARY KEY,
  parent_id  INT NULL CONSTRAINT FK_item_parent REFERENCES dbo.item(id),
  kind       VARCHAR(10) NOT NULL CONSTRAINT CK_item_kind CHECK (kind IN ('COMMODITY','CHANNEL')),
  level_code VARCHAR(10) NULL CONSTRAINT CK_item_level CHECK (level_code IS NULL OR level_code IN ('GROUP','PRODUCT','GRADE')),
  code       NVARCHAR(50)  NOT NULL,
  name       NVARCHAR(200) NOT NULL,
  uom_code   VARCHAR(20) NULL,
  sort_order INT NOT NULL CONSTRAINT DF_item_ord DEFAULT 0,
  is_active  BIT NOT NULL CONSTRAINT DF_item_act DEFAULT 1,
  CONSTRAINT UQ_item_kind_code UNIQUE (kind, code)
);
GO
IF OBJECT_ID('dbo.measure','U') IS NULL
CREATE TABLE dbo.measure (
  id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_measure PRIMARY KEY,
  code          NVARCHAR(50)  NOT NULL CONSTRAINT UQ_measure_code UNIQUE,
  name          NVARCHAR(200) NOT NULL,
  uom_code      VARCHAR(20) NULL,
  value_nature  VARCHAR(5) NOT NULL CONSTRAINT CK_measure_nat CHECK (value_nature IN ('FLOW','STOCK','RATIO')),   -- RATIO không cộng lên cha
  agg_method    VARCHAR(4) NOT NULL CONSTRAINT CK_measure_agg CHECK (agg_method IN ('SUM','LAST','AVG','MAX','MIN','NONE')), -- gộp theo thời gian (lũy kế)
  calc_mode     VARCHAR(5) NOT NULL CONSTRAINT DF_measure_calc DEFAULT 'INPUT' CONSTRAINT CK_measure_calc CHECK (calc_mode IN ('INPUT','PRICE','EXPR','FX')),
                -- INPUT = đơn vị nhập | PRICE = source_measure x đơn giá | FX = source_measure x tỷ giá | EXPR = backend Node.js tính
  source_measure_id INT NULL CONSTRAINT FK_measure_src REFERENCES dbo.measure(id),
  price_currency VARCHAR(3) NULL,
  scale_divisor DECIMAL(18,6) NOT NULL CONSTRAINT DF_measure_scale DEFAULT 1,    -- vd 1.000.000.000 để ra "tỷ đồng"
  formula_expr  NVARCHAR(500) NULL,                                              -- vd N'PROFIT_MVND - (COST_MGMT + COST_DEPR + COST_LOAN + COST_OTHER)'
  sort_order    INT NOT NULL CONSTRAINT DF_measure_ord DEFAULT 0,
  is_active     BIT NOT NULL CONSTRAINT DF_measure_act DEFAULT 1,
  CONSTRAINT CK_measure_price CHECK (calc_mode NOT IN ('PRICE','FX') OR (source_measure_id IS NOT NULL AND price_currency IS NOT NULL)),
  CONSTRAINT CK_measure_expr  CHECK (calc_mode <> 'EXPR'  OR formula_expr IS NOT NULL)
);
GO
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('dbo.measure') AND name = 'CK_measure_calc')
  ALTER TABLE dbo.measure DROP CONSTRAINT CK_measure_calc;
ALTER TABLE dbo.measure WITH CHECK ADD CONSTRAINT CK_measure_calc CHECK (calc_mode IN ('INPUT','PRICE','EXPR','FX'));
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('dbo.measure') AND name = 'CK_measure_price')
  ALTER TABLE dbo.measure DROP CONSTRAINT CK_measure_price;
ALTER TABLE dbo.measure WITH CHECK ADD CONSTRAINT CK_measure_price CHECK (calc_mode NOT IN ('PRICE','FX') OR (source_measure_id IS NOT NULL AND price_currency IS NOT NULL));
GO
IF OBJECT_ID('dbo.period','U') IS NULL
CREATE TABLE dbo.period (
  id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_period PRIMARY KEY,
  parent_id   INT NULL CONSTRAINT FK_period_parent REFERENCES dbo.period(id),   -- ngày->tuần, tuần->tháng (theo quy ước), tháng->quý, quý->năm
  period_type VARCHAR(7) NOT NULL CONSTRAINT CK_period_type CHECK (period_type IN ('DAY','WEEK','MONTH','QUARTER','YEAR')),
  period_year SMALLINT NOT NULL,
  period_no   SMALLINT NOT NULL,                        -- ngày trong năm / tuần ISO 1-53 / tháng 1-12 / quý 1-4 / năm 1
  code        NVARCHAR(20) NOT NULL CONSTRAINT UQ_period_code UNIQUE,
  name        NVARCHAR(60) NOT NULL,
  start_date  DATE NOT NULL,
  end_date    DATE NOT NULL,
  is_closed   BIT NOT NULL CONSTRAINT DF_period_closed DEFAULT 0,
  CONSTRAINT UQ_period_type_year_no UNIQUE (period_type, period_year, period_no),
  CONSTRAINT CK_period_dates CHECK (end_date >= start_date)
);
GO
IF OBJECT_ID('dbo.currency_rate','U') IS NULL
CREATE TABLE dbo.currency_rate (
  id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_currency_rate PRIMARY KEY,
  currency_code VARCHAR(3) NOT NULL,
  period_id     INT NOT NULL CONSTRAINT FK_currency_rate_period REFERENCES dbo.period(id),
  rate_to_vnd   DECIMAL(18,6) NOT NULL CONSTRAINT CK_currency_rate_pos CHECK (rate_to_vnd > 0),
  CONSTRAINT UQ_currency_rate UNIQUE (currency_code, period_id)      -- VND mặc định = 1, không cần khai
);
GO
IF OBJECT_ID('dbo.price','U') IS NULL
CREATE TABLE dbo.price (
  id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_price PRIMARY KEY,
  item_id       INT NOT NULL CONSTRAINT FK_price_item REFERENCES dbo.item(id),
  period_id     INT NOT NULL CONSTRAINT FK_price_period REFERENCES dbo.period(id),
  currency_code VARCHAR(3) NOT NULL CONSTRAINT DF_price_cur DEFAULT 'VND',
  unit_price    DECIMAL(24,6) NOT NULL,                  -- giá / 1 đơn vị tính của mặt hàng (tấn)
  CONSTRAINT UQ_price UNIQUE (item_id, period_id, currency_code)
);
GO
IF OBJECT_ID('dbo.form_template','U') IS NULL
CREATE TABLE dbo.form_template (
  id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_form_template PRIMARY KEY,
  code        NVARCHAR(50)  NOT NULL CONSTRAINT UQ_form_template_code UNIQUE,
  name        NVARCHAR(200) NOT NULL,
  org_unit_id INT NULL CONSTRAINT FK_form_template_unit REFERENCES dbo.org_unit(id),   -- NULL = dùng chung
  period_type VARCHAR(7) NOT NULL CONSTRAINT CK_form_template_pt CHECK (period_type IN ('WEEK','MONTH','QUARTER','YEAR')),
  version_no  INT NOT NULL CONSTRAINT DF_form_template_ver DEFAULT 1,
  status      VARCHAR(7) NOT NULL CONSTRAINT DF_form_template_st DEFAULT 'ACTIVE' CONSTRAINT CK_form_template_st CHECK (status IN ('DRAFT','ACTIVE','RETIRED')),
  created_at  DATETIME2(0) NOT NULL CONSTRAINT DF_form_template_cr DEFAULT SYSUTCDATETIME()
);
GO
IF OBJECT_ID('dbo.form_field','U') IS NULL
CREATE TABLE dbo.form_field (
  id           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_form_field PRIMARY KEY,
  template_id  INT NOT NULL CONSTRAINT FK_form_field_tpl REFERENCES dbo.form_template(id),
  section_code NVARCHAR(50)  NOT NULL,
  section_name NVARCHAR(250) NOT NULL,                   -- vd "I. SỐ LIỆU KINH DOANH THỰC HIỆN"
  field_kind   VARCHAR(4) NOT NULL CONSTRAINT CK_form_field_kind CHECK (field_kind IN ('CELL','LIST')),
  item_id      INT NULL CONSTRAINT FK_form_field_item REFERENCES dbo.item(id),
  channel_id   INT NULL CONSTRAINT FK_form_field_chan REFERENCES dbo.item(id),
  measure_id   INT NULL CONSTRAINT FK_form_field_meas REFERENCES dbo.measure(id),
  value_kind   VARCHAR(10) NOT NULL CONSTRAINT DF_form_field_vk DEFAULT 'ACTUAL' CONSTRAINT CK_form_field_vk CHECK (value_kind IN ('ACTUAL','CUM_INPUT','PLAN','NEXT_PLAN','ESTIMATE')),
  period_rel   VARCHAR(4) NOT NULL CONSTRAINT DF_form_field_pr DEFAULT 'SELF' CONSTRAINT CK_form_field_pr CHECK (period_rel IN ('SELF','NEXT','ANY')),  -- SELF = kỳ của task; NEXT = kỳ kế tiếp; ANY = kỳ khác (vd tháng giao hàng)
  record_type  VARCHAR(30) NULL,                         -- LIST: LATE_DELIVERY, INVENTORY, CLAIM, OVERDUE, NARRATIVE...
  json_schema  NVARCHAR(MAX) NULL CONSTRAINT CK_form_field_json CHECK (json_schema IS NULL OR ISJSON(json_schema) = 1),  -- mô tả các khóa JSON bắt buộc, backend kiểm
  is_required  BIT NOT NULL CONSTRAINT DF_form_field_req DEFAULT 0,
  sort_order   INT NOT NULL CONSTRAINT DF_form_field_ord DEFAULT 0,
  item_key     AS ISNULL(item_id,0)    PERSISTED,
  channel_key  AS ISNULL(channel_id,0) PERSISTED,
  measure_key  AS ISNULL(measure_id,0) PERSISTED,
  record_key   AS ISNULL(record_type,'') PERSISTED,
  CONSTRAINT CK_form_field_shape CHECK ((field_kind = 'CELL' AND measure_id IS NOT NULL) OR (field_kind = 'LIST' AND record_type IS NOT NULL)),
  CONSTRAINT UQ_form_field UNIQUE (template_id, section_code, item_key, channel_key, measure_key, value_kind, period_rel, record_key)
);
GO
IF OBJECT_ID('dbo.task','U') IS NULL
CREATE TABLE dbo.task (
  id          INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_task PRIMARY KEY,
  template_id INT NOT NULL CONSTRAINT FK_task_tpl    REFERENCES dbo.form_template(id),
  org_unit_id INT NOT NULL CONSTRAINT FK_task_unit   REFERENCES dbo.org_unit(id),
  period_id   INT NOT NULL CONSTRAINT FK_task_period REFERENCES dbo.period(id),
  due_at      DATETIME2(0) NULL,
  status      VARCHAR(9) NOT NULL CONSTRAINT DF_task_st DEFAULT 'ASSIGNED' CONSTRAINT CK_task_st CHECK (status IN ('ASSIGNED','DRAFT','SUBMITTED','COMPLETED','RETURNED')),
  assigned_by NVARCHAR(100) NULL,
  assigned_at DATETIME2(0) NOT NULL CONSTRAINT DF_task_asg DEFAULT SYSUTCDATETIME(),
  submitted_by NVARCHAR(100) NULL, submitted_at DATETIME2(0) NULL,
  completed_by NVARCHAR(100) NULL, completed_at DATETIME2(0) NULL,
  return_reason NVARCHAR(500) NULL,
  status_changed_at DATETIME2(3) NOT NULL CONSTRAINT DF_task_sca DEFAULT SYSUTCDATETIME(),
  CONSTRAINT UQ_task UNIQUE (template_id, org_unit_id, period_id)
);
GO
IF OBJECT_ID('dbo.task_log','U') IS NULL
CREATE TABLE dbo.task_log (
  id          BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_task_log PRIMARY KEY,
  task_id     INT NOT NULL CONSTRAINT FK_task_log_task REFERENCES dbo.task(id),
  action      VARCHAR(12) NOT NULL CONSTRAINT CK_task_log_action CHECK (action IN ('ASSIGN','START','SUBMIT','COMPLETE','RETURN')),
  from_status VARCHAR(9) NULL,
  to_status   VARCHAR(9) NOT NULL,
  actor       NVARCHAR(100) NULL,
  note        NVARCHAR(500) NULL,
  created_at  DATETIME2(0) NOT NULL CONSTRAINT DF_task_log_created DEFAULT SYSUTCDATETIME()
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_task_log_task' AND object_id=OBJECT_ID('dbo.task_log'))
CREATE INDEX IX_task_log_task ON dbo.task_log(task_id, created_at);
GO
IF OBJECT_ID('dbo.entry','U') IS NULL
CREATE TABLE dbo.entry (
  id         BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_entry PRIMARY KEY,
  task_id    INT NOT NULL CONSTRAINT FK_entry_task   REFERENCES dbo.task(id),
  item_id    INT NULL     CONSTRAINT FK_entry_item   REFERENCES dbo.item(id),
  channel_id INT NULL     CONSTRAINT FK_entry_chan   REFERENCES dbo.item(id),
  measure_id INT NOT NULL CONSTRAINT FK_entry_meas   REFERENCES dbo.measure(id),
  period_id  INT NOT NULL CONSTRAINT FK_entry_period REFERENCES dbo.period(id),   -- kỳ số liệu thuộc về (tuần 22, tháng giao hàng 03...)
  value_kind VARCHAR(10) NOT NULL CONSTRAINT DF_entry_vk DEFAULT 'ACTUAL' CONSTRAINT CK_entry_vk CHECK (value_kind IN ('ACTUAL','CUM_INPUT','PLAN','NEXT_PLAN','ESTIMATE')),
  num_value  DECIMAL(24,6) NOT NULL,
  note       NVARCHAR(500) NULL,
  created_at DATETIME2(0) NOT NULL CONSTRAINT DF_entry_cr DEFAULT SYSUTCDATETIME(),
  updated_at DATETIME2(0) NULL,
  item_key    AS ISNULL(item_id,0)    PERSISTED,
  channel_key AS ISNULL(channel_id,0) PERSISTED,
  CONSTRAINT UQ_entry UNIQUE (task_id, item_key, channel_key, measure_id, value_kind, period_id)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_entry_measure' AND object_id=OBJECT_ID('dbo.entry'))
CREATE INDEX IX_entry_measure ON dbo.entry(measure_id, period_id) INCLUDE (task_id, item_key, channel_key, value_kind, num_value);
GO
/* Chống tính trùng: số thực tế chỉ nhập ở dòng LÁ (mặt hàng/kênh không có con). Kế hoạch (PLAN) được khai ở mức cha. */
CREATE OR ALTER TRIGGER dbo.trg_entry_leaf ON dbo.entry AFTER INSERT, UPDATE AS
BEGIN
  SET NOCOUNT ON;
  IF EXISTS (SELECT 1 FROM inserted i
             WHERE i.value_kind <> 'PLAN'
               AND EXISTS (SELECT 1 FROM dbo.item c WHERE c.parent_id IN (i.item_id, i.channel_id)))
  BEGIN
    RAISERROR(N'Chỉ được nhập số liệu ở dòng chi tiết (không có mục con). Dòng tổng do hệ thống tự cộng.',16,1);
    ROLLBACK TRANSACTION;
  END
END
GO
IF OBJECT_ID('dbo.record','U') IS NULL
CREATE TABLE dbo.record (
  id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_record PRIMARY KEY,
  task_id       INT NOT NULL CONSTRAINT FK_record_task REFERENCES dbo.task(id),
  form_field_id INT NOT NULL CONSTRAINT FK_record_field REFERENCES dbo.form_field(id),   -- field_kind = 'LIST'
  record_type   VARCHAR(30) NOT NULL,
  payload       NVARCHAR(MAX) NOT NULL CONSTRAINT CK_record_json CHECK (ISJSON(payload) = 1),
  sort_order    INT NOT NULL CONSTRAINT DF_record_ord DEFAULT 0,
  created_at    DATETIME2(0) NOT NULL CONSTRAINT DF_record_cr DEFAULT SYSUTCDATETIME()
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name='IX_record_task' AND object_id=OBJECT_ID('dbo.record'))
CREATE INDEX IX_record_task ON dbo.record(task_id, form_field_id);
GO
IF OBJECT_ID('dbo.total','U') IS NULL
CREATE TABLE dbo.total (
  id           BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_total PRIMARY KEY,
  period_id    INT NOT NULL CONSTRAINT FK_total_period REFERENCES dbo.period(id),     -- tuần được tổng hợp
  org_unit_id  INT NOT NULL CONSTRAINT FK_total_unit   REFERENCES dbo.org_unit(id),   -- đơn vị hoặc đơn vị cha (đã cộng dồn)
  item_id      INT NULL CONSTRAINT FK_total_item REFERENCES dbo.item(id),
  channel_id   INT NULL CONSTRAINT FK_total_chan REFERENCES dbo.item(id),
  measure_id   INT NOT NULL CONSTRAINT FK_total_meas REFERENCES dbo.measure(id),
  period_value DECIMAL(38,6) NULL,       -- số của tuần
  ytd_value    DECIMAL(38,6) NULL,       -- lũy kế năm đến hết tuần (tính, không lưu ở entry)
  py_ytd_value DECIMAL(38,6) NULL,       -- lũy kế cùng kỳ năm trước (cùng số tuần)
  plan_value   DECIMAL(38,6) NULL,       -- kế hoạch năm
  calculated_at DATETIME2(0) NOT NULL CONSTRAINT DF_total_calc DEFAULT SYSUTCDATETIME(),
  item_key    AS ISNULL(item_id,0)    PERSISTED,
  channel_key AS ISNULL(channel_id,0) PERSISTED,
  CONSTRAINT UQ_total UNIQUE (period_id, org_unit_id, item_key, channel_key, measure_id)
);
GO
PRINT N'10_Schema: xong.';
GO

-- ===== 11_Procedures.sql =====
/*=====================================================================
 11_Procedures.sql — SQL Server 2016 SP1+ — chạy sau 10_Schema.sql (database VDU)
   vw_entry_valid / vw_fact        số liệu task đã SUBMITTED/COMPLETED (+ giá trị PRICE/FX)
   fn_ytd                          lũy kế năm theo measure.agg_method (SUM/LAST/AVG/MAX/MIN), CUM_INPUT được ưu tiên
   usp_period_generate             sinh kỳ + parent_id; QUY ƯỚC TUẦN -> THÁNG nằm ở tham số @week_anchor
   usp_total_refresh / _year       dựng lại bảng total (tuần, lũy kế, cùng kỳ, kế hoạch) rồi cộng lên cha theo cây org_unit và item
   usp_task_assign                 admin giao biểu mẫu cho các đơn vị báo cáo trong 1 kỳ
   usp_task_change_status          ASSIGNED/DRAFT/RETURNED -> SUBMITTED -> COMPLETED | RETURNED (SUBMITTED/RETURNED làm mới total)
 Công thức dẫn xuất (calc_mode = 'EXPR': LN - chi phí, lũy kế / kế hoạch...) KHÔNG tính ở đây: backend Node.js đọc measure.formula_expr.
=====================================================================*/
GO
SET NOCOUNT ON; SET QUOTED_IDENTIFIER ON; SET ANSI_NULLS ON;
GO
CREATE OR ALTER VIEW dbo.vw_entry_valid AS
SELECT t.org_unit_id, e.item_key, e.channel_key, e.measure_id, e.value_kind, e.period_id,
       p.period_type AS p_type, p.period_year AS p_year, p.start_date AS p_start, p.end_date AS p_end, e.num_value
FROM dbo.entry e
JOIN dbo.task t   ON t.id = e.task_id AND t.status IN ('SUBMITTED','COMPLETED')
JOIN dbo.period p ON p.id = e.period_id;
GO
/* INPUT: lấy nguyên số nhập. PRICE: số lượng x đơn giá gần nhất x tỷ giá; FX: số nhập x tỷ giá.
   Thiếu giá/tỷ giá thì dòng dẫn xuất không sinh giá trị — dùng vw_price_missing để rà đơn giá. */
CREATE OR ALTER VIEW dbo.vw_fact AS
SELECT v.org_unit_id, v.item_key, v.channel_key, v.measure_id, v.value_kind, v.period_id,
       v.p_type, v.p_year, v.p_start, v.p_end, v.num_value
FROM dbo.vw_entry_valid v
JOIN dbo.measure m ON m.id = v.measure_id AND m.calc_mode = 'INPUT'
UNION ALL
SELECT v.org_unit_id, v.item_key, v.channel_key, dm.id, v.value_kind, v.period_id,
       v.p_type, v.p_year, v.p_start, v.p_end,
       v.num_value * pr.unit_price * ISNULL(fx.rate_to_vnd, 1) / dm.scale_divisor
FROM dbo.vw_entry_valid v
JOIN dbo.measure dm ON dm.calc_mode = 'PRICE' AND dm.source_measure_id = v.measure_id
CROSS APPLY (SELECT TOP 1 p.unit_price FROM dbo.price p JOIN dbo.period pp ON pp.id = p.period_id
             WHERE p.item_id = v.item_key AND p.currency_code = dm.price_currency AND pp.start_date <= v.p_end
             ORDER BY pp.start_date DESC) pr
OUTER APPLY (SELECT TOP 1 c.rate_to_vnd FROM dbo.currency_rate c JOIN dbo.period cp ON cp.id = c.period_id
             WHERE c.currency_code = dm.price_currency AND cp.start_date <= v.p_end
             ORDER BY cp.start_date DESC) fx
WHERE v.item_key <> 0 AND (dm.price_currency = 'VND' OR fx.rate_to_vnd IS NOT NULL)
UNION ALL
SELECT v.org_unit_id, v.item_key, v.channel_key, dm.id, v.value_kind, v.period_id,
       v.p_type, v.p_year, v.p_start, v.p_end,
       v.num_value * fx.rate_to_vnd / dm.scale_divisor
FROM dbo.vw_entry_valid v
JOIN dbo.measure dm ON dm.calc_mode = 'FX' AND dm.source_measure_id = v.measure_id
CROSS APPLY (SELECT TOP 1 c.rate_to_vnd FROM dbo.currency_rate c JOIN dbo.period cp ON cp.id = c.period_id
             WHERE c.currency_code = dm.price_currency AND cp.start_date <= v.p_end
             ORDER BY cp.start_date DESC) fx;
GO
CREATE OR ALTER VIEW dbo.vw_price_missing AS   -- số lượng đã nhập nhưng chưa có đơn giá để tính doanh thu
SELECT v.org_unit_id, v.item_key, v.period_id, dm.code AS derived_measure
FROM dbo.vw_entry_valid v
JOIN dbo.measure dm ON dm.calc_mode = 'PRICE' AND dm.source_measure_id = v.measure_id
WHERE NOT EXISTS (SELECT 1 FROM dbo.price p JOIN dbo.period pp ON pp.id = p.period_id
                  WHERE p.item_id = v.item_key AND p.currency_code = dm.price_currency AND pp.start_date <= v.p_end);
GO
CREATE OR ALTER VIEW dbo.vw_total_named AS
SELECT t.period_id, p.code AS period_code, u.code AS unit_code, u.name AS unit_name,
       i.code AS item_code, i.name AS item_name, c.code AS channel_code, m.code AS measure_code, m.name AS measure_name,
       t.period_value, t.ytd_value, t.py_ytd_value, t.plan_value, t.calculated_at
FROM dbo.total t
JOIN dbo.period p   ON p.id = t.period_id
JOIN dbo.org_unit u ON u.id = t.org_unit_id
JOIN dbo.measure m  ON m.id = t.measure_id
LEFT JOIN dbo.item i ON i.id = t.item_id
LEFT JOIN dbo.item c ON c.id = t.channel_id;
GO
CREATE OR ALTER VIEW dbo.vw_task_status AS
SELECT t.id AS task_id, f.code AS template_code, u.code AS unit_code, u.name AS unit_name, p.code AS period_code,
       t.status, t.due_at, t.submitted_at,
       CASE WHEN t.status IN ('SUBMITTED','COMPLETED') THEN 0
            WHEN t.due_at IS NOT NULL AND SYSUTCDATETIME() > t.due_at THEN 1 ELSE 0 END AS is_overdue
FROM dbo.task t
JOIN dbo.form_template f ON f.id = t.template_id
JOIN dbo.org_unit u ON u.id = t.org_unit_id
JOIN dbo.period p ON p.id = t.period_id;
GO
/*------------------ LŨY KẾ NĂM đến hết tuần @period_id ------------------*/
CREATE OR ALTER FUNCTION dbo.fn_ytd (@period_id INT)
RETURNS TABLE AS RETURN
WITH tp AS (SELECT period_year, end_date FROM dbo.period WHERE id = @period_id AND period_type = 'WEEK'),
wk AS (
  SELECT f.org_unit_id, f.measure_id, f.item_key, f.channel_key, f.p_start, f.num_value, m.agg_method
  FROM dbo.vw_fact f
  JOIN dbo.measure m ON m.id = f.measure_id
  JOIN tp ON f.p_year = tp.period_year AND f.p_end <= tp.end_date
  WHERE f.value_kind = 'ACTUAL' AND f.p_type = 'WEEK'
),
agg AS (
  SELECT org_unit_id, measure_id, item_key, channel_key,
         CASE MAX(agg_method) WHEN 'AVG' THEN AVG(num_value) WHEN 'MAX' THEN MAX(num_value)
                              WHEN 'MIN' THEN MIN(num_value) ELSE SUM(num_value) END AS val
  FROM wk WHERE agg_method NOT IN ('LAST','NONE')
  GROUP BY org_unit_id, measure_id, item_key, channel_key
),
lst AS (
  SELECT org_unit_id, measure_id, item_key, channel_key, num_value AS val
  FROM (SELECT wk.*, ROW_NUMBER() OVER (PARTITION BY org_unit_id, measure_id, item_key, channel_key ORDER BY p_start DESC) AS rn
        FROM wk WHERE agg_method = 'LAST') x
  WHERE rn = 1
),
cum AS (   -- đơn vị nhập thẳng số lũy kế thì ưu tiên số đó
  SELECT f.org_unit_id, f.measure_id, f.item_key, f.channel_key, SUM(f.num_value) AS val
  FROM dbo.vw_fact f
  WHERE f.period_id = @period_id AND f.value_kind = 'CUM_INPUT'
  GROUP BY f.org_unit_id, f.measure_id, f.item_key, f.channel_key
),
allv AS (
  SELECT org_unit_id, measure_id, item_key, channel_key, val FROM cum
  UNION ALL
  SELECT a.org_unit_id, a.measure_id, a.item_key, a.channel_key, a.val FROM agg a
  WHERE NOT EXISTS (SELECT 1 FROM cum c WHERE c.org_unit_id=a.org_unit_id AND c.measure_id=a.measure_id AND c.item_key=a.item_key AND c.channel_key=a.channel_key)
  UNION ALL
  SELECT l.org_unit_id, l.measure_id, l.item_key, l.channel_key, l.val FROM lst l
  WHERE NOT EXISTS (SELECT 1 FROM cum c WHERE c.org_unit_id=l.org_unit_id AND c.measure_id=l.measure_id AND c.item_key=l.item_key AND c.channel_key=l.channel_key)
)
SELECT org_unit_id, measure_id, item_key, channel_key, val AS ytd_value FROM allv;
GO
/*------------------ SINH KỲ + parent_id ------------------
 @week_anchor = ngày dùng để chọn THÁNG CHA của tuần (quy ước cần sếp chốt):
   'END'      tuần thuộc tháng chứa ngày CUỐI tuần (Chủ nhật)   <- mặc định
   'START'    tuần thuộc tháng chứa ngày ĐẦU tuần (thứ Hai)
   'MAJORITY' tuần thuộc tháng chứa thứ Năm (chuẩn ISO: tháng có >= 4 ngày của tuần)
 Đổi quy ước = chạy lại proc với tham số mới, parent_id của mọi tuần được gắn lại. Tuần ISO vẫn thuộc năm ISO (period_year).*/
CREATE OR ALTER PROCEDURE dbo.usp_period_generate @year INT, @week_anchor VARCHAR(8) = 'END', @with_days BIT = 0
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF @week_anchor NOT IN ('END','START','MAJORITY') THROW 50200, N'week_anchor phải là END, START hoặc MAJORITY.', 1;
  DECLARE @j4 DATE = DATEFROMPARTS(@year,1,4), @j4n DATE = DATEFROMPARTS(@year+1,1,4);
  -- 1900-01-01 là thứ Hai => (DATEDIFF % 7) = số ngày lùi về thứ Hai, không phụ thuộc DATEFIRST
  DECLARE @w1  DATE = DATEADD(DAY, -(DATEDIFF(DAY,'19000101',@j4)  % 7), @j4);
  DECLARE @w1n DATE = DATEADD(DAY, -(DATEDIFF(DAY,'19000101',@j4n) % 7), @j4n);
  DECLARE @weeks INT = DATEDIFF(DAY,@w1,@w1n) / 7;
  DECLARE @jan1 DATE = DATEFROMPARTS(@year,1,1), @days INT = DATEDIFF(DAY, DATEFROMPARTS(@year,1,1), DATEFROMPARTS(@year,12,31)) + 1;

  BEGIN TRAN;
  INSERT dbo.period (period_type,period_year,period_no,code,name,start_date,end_date)
  SELECT 'YEAR',@year,1,CAST(@year AS NVARCHAR(20)),CONCAT(N'Năm ',@year),@jan1,DATEFROMPARTS(@year,12,31)
  WHERE NOT EXISTS (SELECT 1 FROM dbo.period WHERE code = CAST(@year AS NVARCHAR(20)));

  ;WITH nums(n) AS (SELECT TOP (4) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects)
  INSERT dbo.period (period_type,period_year,period_no,code,name,start_date,end_date)
  SELECT 'QUARTER',@year,n,CONCAT(@year,'-Q',n),CONCAT(N'Quý ',n,N'/',@year),
         DATEFROMPARTS(@year,(n-1)*3+1,1), EOMONTH(DATEFROMPARTS(@year,n*3,1))
  FROM nums WHERE NOT EXISTS (SELECT 1 FROM dbo.period p WHERE p.code = CONCAT(@year,'-Q',n));

  ;WITH nums(n) AS (SELECT TOP (12) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects)
  INSERT dbo.period (period_type,period_year,period_no,code,name,start_date,end_date)
  SELECT 'MONTH',@year,n,CONCAT(@year,'-M',RIGHT(CONCAT('0',n),2)),CONCAT(N'Tháng ',n,N'/',@year),
         DATEFROMPARTS(@year,n,1), EOMONTH(DATEFROMPARTS(@year,n,1))
  FROM nums WHERE NOT EXISTS (SELECT 1 FROM dbo.period p WHERE p.code = CONCAT(@year,'-M',RIGHT(CONCAT('0',n),2)));

  ;WITH nums(n) AS (SELECT TOP (@weeks) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects)
  INSERT dbo.period (period_type,period_year,period_no,code,name,start_date,end_date)
  SELECT 'WEEK',@year,n,CONCAT(@year,'-W',RIGHT(CONCAT('0',n),2)),CONCAT(N'Tuần ',n,N'/',@year),
         DATEADD(DAY,(n-1)*7,@w1), DATEADD(DAY,(n-1)*7+6,@w1)
  FROM nums WHERE NOT EXISTS (SELECT 1 FROM dbo.period p WHERE p.code = CONCAT(@year,'-W',RIGHT(CONCAT('0',n),2)));

  IF @with_days = 1
  BEGIN
    ;WITH nums(n) AS (SELECT TOP (@days) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) FROM sys.all_objects a CROSS JOIN sys.all_objects b)
    INSERT dbo.period (period_type,period_year,period_no,code,name,start_date,end_date)
    SELECT 'DAY',@year,n,CONVERT(NVARCHAR(10),DATEADD(DAY,n-1,@jan1),23),CONVERT(NVARCHAR(10),DATEADD(DAY,n-1,@jan1),103),
           DATEADD(DAY,n-1,@jan1), DATEADD(DAY,n-1,@jan1)
    FROM nums WHERE NOT EXISTS (SELECT 1 FROM dbo.period p WHERE p.code = CONVERT(NVARCHAR(10),DATEADD(DAY,n-1,@jan1),23));
  END

  -- gắn lại parent_id cho toàn bộ kỳ (tuần vắt qua năm cần tháng của năm kế, nên chạy lại khi sinh thêm năm)
  UPDATE q SET parent_id = y.id FROM dbo.period q
  JOIN dbo.period y ON y.period_type = 'YEAR' AND y.period_year = q.period_year
  WHERE q.period_type = 'QUARTER' AND (q.parent_id IS NULL OR q.parent_id <> y.id);

  UPDATE m SET parent_id = q.id FROM dbo.period m
  JOIN dbo.period q ON q.period_type = 'QUARTER' AND q.period_year = m.period_year AND q.period_no = (m.period_no - 1) / 3 + 1
  WHERE m.period_type = 'MONTH' AND (m.parent_id IS NULL OR m.parent_id <> q.id);

  UPDATE w SET parent_id = m.id FROM dbo.period w
  JOIN dbo.period m ON m.period_type = 'MONTH'
   AND (CASE @week_anchor WHEN 'END' THEN w.end_date WHEN 'START' THEN w.start_date ELSE DATEADD(DAY,3,w.start_date) END) BETWEEN m.start_date AND m.end_date
  WHERE w.period_type = 'WEEK' AND (w.parent_id IS NULL OR w.parent_id <> m.id);

  UPDATE d SET parent_id = w.id FROM dbo.period d
  JOIN dbo.period w ON w.period_type = 'WEEK' AND d.start_date BETWEEN w.start_date AND w.end_date
  WHERE d.period_type = 'DAY' AND (d.parent_id IS NULL OR d.parent_id <> w.id);
  COMMIT;
END
GO
/*------------------ DỰNG LẠI BẢNG total CHO 1 TUẦN ------------------*/
CREATE OR ALTER PROCEDURE dbo.usp_total_refresh @period_id INT
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @type VARCHAR(7), @year SMALLINT, @no SMALLINT, @py INT, @yp INT;
  SELECT @type = period_type, @year = period_year, @no = period_no FROM dbo.period WHERE id = @period_id;
  IF @type IS NULL THROW 50210, N'Không tìm thấy kỳ.', 1;
  IF @type <> 'WEEK' THROW 50211, N'Chỉ tổng hợp theo kỳ TUẦN.', 1;
  SELECT @py = id FROM dbo.period WHERE period_type = 'WEEK' AND period_year = @year - 1 AND period_no = @no;   -- cùng kỳ năm trước
  SELECT @yp = id FROM dbo.period WHERE period_type = 'YEAR' AND period_year = @year;

  CREATE TABLE #src (org_unit_id INT NOT NULL, item_key INT NOT NULL, channel_key INT NOT NULL, measure_id INT NOT NULL, basis CHAR(2) NOT NULL, val DECIMAL(38,6) NULL);
  INSERT #src SELECT org_unit_id, item_key, channel_key, measure_id, 'WK', SUM(num_value)
              FROM dbo.vw_fact WHERE period_id = @period_id AND value_kind = 'ACTUAL'
              GROUP BY org_unit_id, item_key, channel_key, measure_id;
  INSERT #src SELECT org_unit_id, item_key, channel_key, measure_id, 'YT', ytd_value FROM dbo.fn_ytd(@period_id);
  IF @py IS NOT NULL
    INSERT #src SELECT org_unit_id, item_key, channel_key, measure_id, 'PY', ytd_value FROM dbo.fn_ytd(@py);
  IF @yp IS NOT NULL
    INSERT #src SELECT org_unit_id, item_key, channel_key, measure_id, 'PL', SUM(num_value)
                FROM dbo.vw_fact WHERE period_id = @yp AND value_kind = 'PLAN'
                GROUP BY org_unit_id, item_key, channel_key, measure_id;

  -- bao đóng cây: (tổ tiên, hậu duệ, độ sâu). item dùng chung cho cả hàng hóa lẫn kênh; id 0 = "không có"
  CREATE TABLE #oc (anc INT NOT NULL, des INT NOT NULL, depth INT NOT NULL);
  CREATE TABLE #ic (anc INT NOT NULL, des INT NOT NULL, depth INT NOT NULL);
  ;WITH c AS (SELECT id AS anc, id AS des, 0 AS depth FROM dbo.org_unit
              UNION ALL SELECT c.anc, u.id, c.depth + 1 FROM c JOIN dbo.org_unit u ON u.parent_id = c.des)
  INSERT #oc SELECT anc, des, depth FROM c;
  ;WITH c AS (SELECT id AS anc, id AS des, 0 AS depth FROM dbo.item
              UNION ALL SELECT c.anc, i.id, c.depth + 1 FROM c JOIN dbo.item i ON i.parent_id = c.des)
  INSERT #ic SELECT anc, des, depth FROM c;
  INSERT #ic VALUES (0, 0, 0);
  INSERT #ic SELECT 0, id, 99 FROM dbo.item WHERE kind = 'COMMODITY';   -- dòng "tất cả hàng hóa" (item_id NULL) = tổng mọi mặt hàng, dùng cho dashboard

  BEGIN TRAN;
    DELETE FROM dbo.total WHERE period_id = @period_id;
    INSERT dbo.total (period_id, org_unit_id, item_id, channel_id, measure_id, period_value, ytd_value, py_ytd_value, plan_value)
    SELECT @period_id, oc.anc, NULLIF(ic.anc,0), NULLIF(cc.anc,0), s.measure_id,
           SUM(CASE WHEN s.basis = 'WK' THEN s.val END), SUM(CASE WHEN s.basis = 'YT' THEN s.val END),
           SUM(CASE WHEN s.basis = 'PY' THEN s.val END), SUM(CASE WHEN s.basis = 'PL' THEN s.val END)
    FROM #src s
    JOIN dbo.measure m ON m.id = s.measure_id
    JOIN #oc oc ON oc.des = s.org_unit_id
    JOIN #ic ic ON ic.des = s.item_key
    JOIN #ic cc ON cc.des = s.channel_key
    WHERE m.value_nature <> 'RATIO' OR (oc.depth = 0 AND ic.depth = 0 AND cc.depth = 0)   -- tỷ lệ/tỷ giá không cộng lên cha
    GROUP BY oc.anc, ic.anc, cc.anc, s.measure_id;
  COMMIT;
END
GO
CREATE OR ALTER PROCEDURE dbo.usp_total_refresh_year @year INT
AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @id INT;
  DECLARE cur CURSOR LOCAL FAST_FORWARD FOR SELECT id FROM dbo.period WHERE period_type = 'WEEK' AND period_year = @year ORDER BY period_no;
  OPEN cur; FETCH NEXT FROM cur INTO @id;
  WHILE @@FETCH_STATUS = 0 BEGIN EXEC dbo.usp_total_refresh @id; FETCH NEXT FROM cur INTO @id; END
  CLOSE cur; DEALLOCATE cur;
END
GO
/*------------------ ADMIN GIAO VIỆC ------------------*/
CREATE OR ALTER PROCEDURE dbo.usp_task_assign @template_code NVARCHAR(50), @period_code NVARCHAR(20), @due_at DATETIME2(0), @actor NVARCHAR(100), @unit_code NVARCHAR(30) = NULL
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @tpl INT, @tpt VARCHAR(7), @org INT, @pid INT, @pp VARCHAR(7), @n INT, @target_unit INT;
  SELECT @tpl = id, @tpt = period_type, @org = org_unit_id FROM dbo.form_template WHERE code = @template_code AND status = 'ACTIVE';
  IF @tpl IS NULL THROW 50220, N'Không tìm thấy biểu mẫu đang ACTIVE.', 1;
  SELECT @pid = id, @pp = period_type FROM dbo.period WHERE code = @period_code;
  IF @pid IS NULL THROW 50221, N'Không tìm thấy kỳ.', 1;
  IF @pp <> @tpt THROW 50222, N'Loại kỳ không khớp với biểu mẫu.', 1;
  IF @unit_code IS NOT NULL
  BEGIN
    SELECT @target_unit = id FROM dbo.org_unit WHERE code = @unit_code AND is_reporting = 1 AND is_active = 1;
    IF @target_unit IS NULL THROW 50223, N'Đơn vị nhận không tồn tại hoặc không phải đơn vị báo cáo đang hoạt động.', 1;
    IF @org IS NOT NULL AND @org <> @target_unit THROW 50224, N'Biểu mẫu chỉ được giao cho đơn vị đã gắn với biểu mẫu.', 1;
  END
  DECLARE @created TABLE (id INT NOT NULL);
  INSERT dbo.task (template_id, org_unit_id, period_id, due_at, assigned_by)
  OUTPUT inserted.id INTO @created
  SELECT @tpl, u.id, @pid, @due_at, @actor FROM dbo.org_unit u
  WHERE u.is_reporting = 1 AND u.is_active = 1 AND (@org IS NULL OR u.id = @org)
    AND (@target_unit IS NULL OR u.id = @target_unit)
    AND NOT EXISTS (SELECT 1 FROM dbo.task t WHERE t.template_id = @tpl AND t.org_unit_id = u.id AND t.period_id = @pid);
  SELECT @n = COUNT(*) FROM @created;
  INSERT dbo.task_log (task_id, action, from_status, to_status, actor)
  SELECT id, 'ASSIGN', NULL, 'ASSIGNED', @actor FROM @created;
  SELECT @n AS tasks_created;
END
GO
/*------------------ ĐỔI TRẠNG THÁI ------------------*/
CREATE OR ALTER PROCEDURE dbo.usp_task_change_status @task_id INT, @to_status VARCHAR(9), @actor NVARCHAR(100), @reason NVARCHAR(500) = NULL
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @from VARCHAR(9), @tpl INT, @period INT, @closed BIT, @tpt VARCHAR(7), @year SMALLINT, @missing INT = 0, @msg NVARCHAR(200);
  SELECT @from = t.status, @tpl = t.template_id, @period = t.period_id, @closed = p.is_closed, @tpt = f.period_type, @year = p.period_year
  FROM dbo.task t JOIN dbo.period p ON p.id = t.period_id JOIN dbo.form_template f ON f.id = t.template_id
  WHERE t.id = @task_id;
  IF @from IS NULL THROW 50230, N'Không tìm thấy task.', 1;

  IF NOT ( (@from = 'ASSIGNED' AND @to_status = 'DRAFT')
        OR (@from IN ('ASSIGNED','DRAFT','RETURNED') AND @to_status = 'SUBMITTED')
        OR (@from = 'SUBMITTED' AND @to_status IN ('COMPLETED','RETURNED'))
        OR (@from = 'COMPLETED' AND @to_status = 'RETURNED') )
    THROW 50231, N'Chuyển trạng thái không hợp lệ.', 1;

  IF @to_status = 'SUBMITTED'
  BEGIN
    IF @closed = 1 THROW 50232, N'Kỳ báo cáo đã khóa.', 1;
    SELECT @missing =
      (SELECT COUNT(*) FROM dbo.form_field f
        WHERE f.template_id = @tpl AND f.field_kind = 'CELL' AND f.is_required = 1 AND f.period_rel = 'SELF'
          AND NOT EXISTS (SELECT 1 FROM dbo.entry e
                          WHERE e.task_id = @task_id AND e.measure_id = f.measure_id AND e.item_key = f.item_key
                            AND e.channel_key = f.channel_key AND e.value_kind = f.value_kind AND e.period_id = @period))
    + (SELECT COUNT(*) FROM dbo.form_field f
        WHERE f.template_id = @tpl AND f.field_kind = 'LIST' AND f.is_required = 1
          AND NOT EXISTS (SELECT 1 FROM dbo.record r WHERE r.task_id = @task_id AND r.form_field_id = f.id));
    IF @missing > 0
    BEGIN
      SET @msg = CONCAT(N'Còn ', @missing, N' mục bắt buộc chưa nhập.');
      THROW 50233, @msg, 1;
    END
  END

  BEGIN TRAN;
    UPDATE dbo.task SET status = @to_status, status_changed_at = SYSUTCDATETIME(),
           submitted_by = CASE WHEN @to_status = 'SUBMITTED' THEN @actor ELSE submitted_by END,
           submitted_at = CASE WHEN @to_status = 'SUBMITTED' THEN SYSUTCDATETIME() ELSE submitted_at END,
           completed_by = CASE WHEN @to_status = 'COMPLETED' THEN @actor ELSE completed_by END,
           completed_at = CASE WHEN @to_status = 'COMPLETED' THEN SYSUTCDATETIME() ELSE completed_at END,
           return_reason = CASE WHEN @to_status = 'RETURNED' THEN @reason WHEN @to_status = 'SUBMITTED' THEN NULL ELSE return_reason END
    WHERE id = @task_id;

    INSERT dbo.task_log (task_id, action, from_status, to_status, actor, note)
    VALUES (@task_id,
            CASE @to_status WHEN 'DRAFT' THEN 'START' WHEN 'SUBMITTED' THEN 'SUBMIT' WHEN 'COMPLETED' THEN 'COMPLETE' ELSE 'RETURN' END,
            @from, @to_status, @actor, CASE WHEN @to_status = 'RETURNED' THEN @reason ELSE NULL END);

    -- chỉ SUBMITTED / RETURNED làm thay đổi tập số liệu hợp lệ => làm mới total
    IF @to_status IN ('SUBMITTED','RETURNED')
    BEGIN
      IF @tpt = 'WEEK'
      BEGIN
        EXEC dbo.usp_total_refresh @period;
      END
      ELSE IF @tpt = 'YEAR'
      BEGIN
        EXEC dbo.usp_total_refresh_year @year;   -- kế hoạch năm đổi -> cập nhật plan_value mọi tuần của năm
      END
    END
  COMMIT;
END
GO
PRINT N'11_Procedures: xong.';
GO

-- ===== 12_Seed.sql =====
/*=====================================================================
 12_Seed.sql — SQL Server — chạy sau 10, 11 (database VDU). Chạy lại nhiều lần vẫn an toàn.
 Dữ liệu đơn vị / danh mục / kế hoạch 2026 giữ nguyên từ 05_Seed_Master.sql cũ:
   Chỉ tiêu -> measure; sản phẩm -> item (COMMODITY); loại hình kinh doanh -> item (CHANNEL)
   Dữ liệu kế hoạch/kinh doanh mẫu không được nạp; dashboard chỉ tổng hợp entry đã gửi/duyệt
   Bộ chỉ tiêu BMT -> form_template WEEKLY-BMT + form_field
=====================================================================*/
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
GO

-- ===== 13_Seed_Zip_Updates.sql =====
/*=====================================================================
 13_Seed_Zip_Updates.sql — phần bổ sung tương thích SQL Server từ files (4).zip
 Chạy sau 12_Seed.sql. Có thể chạy lại an toàn; không xóa task/entry của người dùng.
 Chỉ chuyển cấu hình và kế hoạch năm 2026; các procedure MySQL không chạy trên SQL Server.
=====================================================================*/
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
GO

-- ===== 20_Meta_Report.sql =====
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
GO

-- ===== 21_Seed_Report_Master.sql =====
/*=====================================================================
 21_Seed_Report_Master.sql — chạy sau 20_Meta_Report.sql. Chạy lại an toàn (không ghi đè nếu báo cáo MASTER đã tồn tại,
 vì admin có thể đã chỉnh trên giao diện "Thiết kế dashboard").
 Dựng lại sheet "Bao cao" của vdu_excel.xlsx bằng DỮ LIỆU cấu hình:
   Khối 1 = mục "1. Số liệu tổng hợp các đơn vị, phòng ban"  (kim ngạch XNK, doanh thu: tuần / lũy kế / KH năm / % KH / cùng kỳ)
   Khối 2 = mục "2. PAKD phát sinh và thực tế thực hiện"      (lợi nhuận PAKD, lợi nhuận sau chi phí, % KH)
   Khối 3 = bảng "HÀNG HÓA (tấn)" theo mặt hàng x loại hình
 Muốn thêm cột / khối mới: vào giao diện admin, KHÔNG cần sửa SQL hay code.
=====================================================================*/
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
GO
