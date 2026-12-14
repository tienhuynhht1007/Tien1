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
IF DB_ID(N'VDU') IS NULL CREATE DATABASE VDU COLLATE Vietnamese_100_CI_AS;
GO
USE VDU;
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
