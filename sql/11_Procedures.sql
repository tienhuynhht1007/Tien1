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
USE VDU;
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
