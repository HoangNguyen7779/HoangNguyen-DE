-- Lab 04 - Bonus 2.1 (a): SCD Type 2 cho mart.dim_product
-- Chạy SAU 04_data_mart.sql. Output demo: docs/evidence/04-scd.txt
--
--   scripts/run_sql.sh sql/student/04_bonus_scd.sql docs/evidence/04-scd.txt
--
-- Ý tưởng: khi thuộc tính "theo dõi lịch sử" của sản phẩm đổi (unit_price, cost_price, category_id,
-- product_status), KHÔNG ghi đè dòng cũ mà:
--   1. đóng phiên bản hiện tại: valid_to = ngày hiệu lực - 1, is_current = false
--   2. thêm phiên bản mới: product_key mới, valid_from = ngày hiệu lực, valid_to = 9999-12-31, is_current = true
-- Fact cũ vẫn trỏ product_key cũ -> báo cáo quá khứ giữ đúng thuộc tính lúc bán;
-- fact mới lookup theo (product_id, ngày bán BETWEEN valid_from AND valid_to).
-- product_name sửa chính tả thì ghi đè (Type 1) - không cần lịch sử.
--
-- Demo: PRD000297 (top 1 revenue ở KPI3) tăng giá 7.950.000 -> 8.745.000 (+10%) từ 01/07/2026,
-- tức ngay sau ngày cuối của dữ liệu (29/06/2026), nên mọi fact hiện có thuộc phiên bản cũ.
-- Thay đổi được giả lập ở bảng staging (bản trích xuất products ngày 01/07), KHÔNG sửa core.products
-- để OLTP giữ nguyên (các đối soát Lab 02 vẫn đúng).
--
-- Chạy lại được: bước merge chỉ tác động khi giá trong staging khác phiên bản hiện tại,
-- nên lần chạy thứ 2 không tạo thêm phiên bản (xem bước 5).
-- Lưu ý: [LOAD] của 04_data_mart.sql là full refresh -> chạy lại sẽ xoá lịch sử, cần chạy lại file này.
SET TIME ZONE 'Asia/Ho_Chi_Minh';


-- [SCD.DDL] ==================================================================
-- Thêm 3 cột SCD2. Dòng đang có trở thành phiên bản đầu tiên: hiệu lực "từ đầu" (1900-01-01) tới "mãi mãi".
ALTER TABLE mart.dim_product
    ADD COLUMN IF NOT EXISTS valid_from DATE    NOT NULL DEFAULT DATE '1900-01-01',
    ADD COLUMN IF NOT EXISTS valid_to   DATE    NOT NULL DEFAULT DATE '9999-12-31',
    ADD COLUMN IF NOT EXISTS is_current BOOLEAN NOT NULL DEFAULT TRUE;

-- product_id không còn UNIQUE (1 sản phẩm nhiều phiên bản) -> thay bằng:
--   UNIQUE (product_id, valid_from)       : mỗi phiên bản bắt đầu 1 ngày khác nhau
--   UNIQUE (product_id) WHERE is_current  : mỗi sản phẩm đúng 1 phiên bản hiện tại
ALTER TABLE mart.dim_product DROP CONSTRAINT IF EXISTS dim_product_product_id_key;
ALTER TABLE mart.dim_product DROP CONSTRAINT IF EXISTS uq_dim_product_version;
ALTER TABLE mart.dim_product ADD CONSTRAINT uq_dim_product_version UNIQUE (product_id, valid_from);
ALTER TABLE mart.dim_product DROP CONSTRAINT IF EXISTS ck_dim_product_valid_range;
ALTER TABLE mart.dim_product ADD CONSTRAINT ck_dim_product_valid_range CHECK (valid_from <= valid_to);
CREATE UNIQUE INDEX IF NOT EXISTS uq_dim_product_current
    ON mart.dim_product (product_id) WHERE is_current;

\d mart.dim_product


-- [SCD.DEMO] =================================================================
-- Bước 1: TRƯỚC khi đổi giá - 1 phiên bản, toàn bộ fact của PRD000297 trỏ về key này.
SELECT product_key, product_id, unit_price, valid_from, valid_to, is_current
FROM mart.dim_product WHERE product_id = 'PRD000297' ORDER BY valid_from;

SELECT f.product_key, COUNT(*) AS fact_rows, SUM(f.revenue) AS revenue_all_status
FROM mart.fact_sales f
JOIN mart.dim_product p ON p.product_key = f.product_key
WHERE p.product_id = 'PRD000297'
GROUP BY f.product_key;

-- Bước 2: staging = bản trích xuất products ngày 01/07/2026 (giả lập PRD000297 đã tăng giá ở nguồn).
CREATE TEMP TABLE stg_product AS
SELECT p.product_id, p.product_name, p.category_id,
       c.category_name                         AS category,
       COALESCE(pc.category_name, c.category_name) AS parent_category,
       p.unit_price, p.cost_price, p.status    AS product_status,
       DATE '2026-07-01'                       AS effective_date
FROM core.products p
JOIN core.categories c       ON c.category_id  = p.category_id
LEFT JOIN core.categories pc ON pc.category_id = c.parent_category_id;

UPDATE stg_product SET unit_price = 8745000.00 WHERE product_id = 'PRD000297';

-- Bước 3: SCD2 merge (logic dùng chung cho mọi sản phẩm, không hard-code PRD000297).
--   3a. Đóng phiên bản hiện tại của các sản phẩm có thuộc tính Type 2 thay đổi.
UPDATE mart.dim_product d
SET valid_to   = s.effective_date - 1,
    is_current = FALSE
FROM stg_product s
WHERE d.product_id = s.product_id
  AND d.is_current
  AND (d.unit_price, d.cost_price, d.category_id, d.product_status)
      IS DISTINCT FROM (s.unit_price, s.cost_price, s.category_id, s.product_status);

--   3b. Thêm phiên bản mới cho sản phẩm không còn dòng is_current (vừa bị đóng ở 3a, hoặc sản phẩm mới).
INSERT INTO mart.dim_product
       (product_id, product_name, category_id, category, parent_category,
        unit_price, cost_price, product_status, valid_from, valid_to, is_current)
SELECT s.product_id, s.product_name, s.category_id, s.category, s.parent_category,
       s.unit_price, s.cost_price, s.product_status,
       CASE WHEN EXISTS (SELECT 1 FROM mart.dim_product d WHERE d.product_id = s.product_id)
            THEN s.effective_date ELSE DATE '1900-01-01' END,
       DATE '9999-12-31', TRUE
FROM stg_product s
WHERE NOT EXISTS (SELECT 1 FROM mart.dim_product d
                  WHERE d.product_id = s.product_id AND d.is_current);

-- Bước 4: SAU khi đổi giá - 2 phiên bản liền mạch (valid_to cũ + 1 = valid_from mới), chỉ 1 dòng current.
SELECT product_key, product_id, unit_price, valid_from, valid_to, is_current
FROM mart.dim_product WHERE product_id = 'PRD000297' ORDER BY valid_from;

SELECT COUNT(*) AS dim_rows,
       COUNT(*) FILTER (WHERE is_current) AS current_rows,
       COUNT(DISTINCT product_id)         AS products
FROM mart.dim_product;

-- Fact lịch sử KHÔNG đổi: vẫn trỏ product_key cũ (giá lúc bán 7.950.000).
SELECT f.product_key, p.unit_price AS dim_price, p.is_current,
       COUNT(*) AS fact_rows, MIN(f.unit_price) AS sold_price, SUM(f.revenue) AS revenue_all_status
FROM mart.fact_sales f
JOIN mart.dim_product p ON p.product_key = f.product_key
WHERE p.product_id = 'PRD000297'
GROUP BY f.product_key, p.unit_price, p.is_current;

-- Point-in-time lookup: dòng fact mới sẽ lấy product_key nào? (đây là JOIN dùng khi load fact incremental)
SELECT x.sale_date, p.product_key, p.unit_price, p.is_current
FROM (VALUES (DATE '2026-03-15'), (DATE '2026-06-30'), (DATE '2026-07-01'), (DATE '2026-07-05')) AS x(sale_date)
JOIN mart.dim_product p
  ON p.product_id = 'PRD000297'
 AND x.sale_date BETWEEN p.valid_from AND p.valid_to
ORDER BY x.sale_date;

-- KPI theo sản phẩm vẫn đúng khi GROUP BY natural key (gộp mọi phiên bản): khớp KPI3 = 302.895.000.
SELECT p.product_id, COUNT(DISTINCT p.product_key) AS versions, SUM(f.revenue) AS revenue_completed
FROM mart.fact_sales f
JOIN mart.dim_product p      ON p.product_key      = f.product_key
JOIN mart.dim_order_status s ON s.order_status_key = f.order_status_key
WHERE s.is_revenue AND p.product_id = 'PRD000297'
GROUP BY p.product_id;

-- Bước 5: chạy lại merge với cùng staging -> 0 dòng bị đóng, 0 dòng thêm (idempotent).
UPDATE mart.dim_product d
SET valid_to = s.effective_date - 1, is_current = FALSE
FROM stg_product s
WHERE d.product_id = s.product_id AND d.is_current
  AND (d.unit_price, d.cost_price, d.category_id, d.product_status)
      IS DISTINCT FROM (s.unit_price, s.cost_price, s.category_id, s.product_status);

SELECT COUNT(*) AS dim_rows_after_rerun FROM mart.dim_product;
