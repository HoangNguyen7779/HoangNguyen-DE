-- GRAIN: one row per order_item (1 dòng fact = 1 sản phẩm trong 1 đơn hàng).
--   Chọn grain thấp nhất của OLTP (core.order_items) vì revenue cần cắt theo product/category,
--   mà ở mức order thì 1 đơn có nhiều sản phẩm -> không chia được revenue theo product.
--   Từ grain này cộng lên được mọi mức cao hơn: ngày/tháng, category, khách, đơn (order_id).
--   Lấy TẤT CẢ đơn (mọi status); KPI tiền lọc qua dim_order_status.is_revenue (= completed).
--
-- Lab 04 - Sales Data Mart (Star Schema), schema mart, PostgreSQL 16
-- Nguồn: schema core (OLTP, 01_create_oltp.sql). Sơ đồ: docs/evidence/04-star-schema.png
--
--   dim_date ─┐
--   dim_customer ─┤
--   dim_product ──┼──< fact_sales (order_id, order_item_id = degenerate dimensions)
--   dim_payment_method ─┤
--   dim_order_status ───┘
--
-- Thứ tự chạy: [DDL] -> [LOAD] -> [VERIFY]. Cả file chạy lại được nhiều lần:
--   DDL dùng IF NOT EXISTS, LOAD là full refresh (TRUNCATE rồi nạp lại).
--
-- Chạy (Git Bash, thư mục gốc repo):
--   scripts/run_sql.sh -s DDL    sql/student/04_data_mart.sql docs/evidence/04-ddl-log.txt --echo-errors
--   scripts/run_sql.sh -s LOAD   sql/student/04_data_mart.sql /tmp/04-load.txt
--   scripts/run_sql.sh -s VERIFY sql/student/04_data_mart.sql docs/evidence/04-rowcounts.txt
--
-- Ngày/tháng theo giờ Việt Nam (order_date trong OLTP là TIMESTAMPTZ).
SET TIME ZONE 'Asia/Ho_Chi_Minh';


-- [DDL] ======================================================================
-- Khoá chính:
--   * dim_date dùng smart key INT dạng YYYYMMDD (20260131): đọc được ngay, ổn định,
--     tiện lọc/partition theo khoảng ngày; ngày không bao giờ đổi nên không cần surrogate.
--   * 4 dim còn lại dùng surrogate key SERIAL, giữ natural key OLTP ở cột *_id/_code (UNIQUE):
--     JOIN bằng INT nhanh hơn VARCHAR, mart không phụ thuộc mã nguồn, và để sẵn chỗ cho
--     SCD Type 2 (1 natural key có nhiều phiên bản - xem 04_bonus_scd.sql).
-- Tiền: NUMERIC(12,2) (tối đa 9.999.999.999,99 VND, đủ cho 1 dòng item; lớn nhất hiện tại 23.970.000).
-- Ngày: DATE.

CREATE SCHEMA IF NOT EXISTS mart;

-- 1. dim_date - lịch, mỗi dòng 1 ngày
--    Nguồn: sinh bằng generate_series từ MIN đến MAX(core.orders.order_date) theo giờ VN.
--    Transform: tách sẵn year/quarter/month/week/day_of_week để KPI chỉ GROUP BY, không phải
--    gọi DATE_TRUNC/EXTRACT trên từng dòng fact.
CREATE TABLE IF NOT EXISTS mart.dim_date (
    date_key      INTEGER     PRIMARY KEY,               -- 20260131
    full_date     DATE        NOT NULL UNIQUE,
    year          SMALLINT    NOT NULL,
    quarter       SMALLINT    NOT NULL CHECK (quarter BETWEEN 1 AND 4),
    month         SMALLINT    NOT NULL CHECK (month BETWEEN 1 AND 12),
    month_name    VARCHAR(10) NOT NULL,                  -- January
    year_month    CHAR(7)     NOT NULL,                  -- 2026-01, dùng để sort/hiển thị
    week_of_year  SMALLINT    NOT NULL,                  -- ISO week
    day_of_month  SMALLINT    NOT NULL,
    day_of_week   SMALLINT    NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),  -- ISO: 1 = Thứ 2
    day_name      VARCHAR(10) NOT NULL,
    is_weekend    BOOLEAN     NOT NULL
);

-- 2. dim_customer - khách hàng (SCD Type 1: ghi đè, không giữ lịch sử)
--    Nguồn: core.customers, 1 dòng / customer_id.
--    Transform: city -> region (Mien Bac/Trung/Nam) để báo cáo theo vùng;
--               created_at -> created_date (giờ VN). Bỏ email/phone (PII, không dùng để phân tích).
CREATE TABLE IF NOT EXISTS mart.dim_customer (
    customer_key      SERIAL       PRIMARY KEY,
    customer_id       VARCHAR(10)  NOT NULL UNIQUE,      -- natural key: core.customers.customer_id
    full_name         VARCHAR(150) NOT NULL,
    city              VARCHAR(100),
    region            VARCHAR(20)  NOT NULL,             -- derived từ city
    customer_segment  VARCHAR(30)  NOT NULL,             -- Standard/Silver/Gold/Platinum
    status            VARCHAR(20)  NOT NULL,             -- active/inactive
    created_date      DATE
);

-- 3. dim_product - sản phẩm, đã denormalize category (snowflake -> star)
--    Nguồn: core.products JOIN core.categories (category lá) LEFT JOIN core.categories (cha).
--    Transform: gắn category_name + parent_category_name vào thẳng dòng product để KPI theo
--               category chỉ cần 1 JOIN. unit_price/cost_price = giá HIỆN TẠI (giá lúc bán nằm ở fact).
CREATE TABLE IF NOT EXISTS mart.dim_product (
    product_key           SERIAL        PRIMARY KEY,
    product_id            VARCHAR(10)   NOT NULL UNIQUE, -- natural key: core.products.product_id
    product_name          VARCHAR(200)  NOT NULL,
    category_id           VARCHAR(10)   NOT NULL,
    category              VARCHAR(100)  NOT NULL,        -- category lá: Phones, Skincare...
    parent_category       VARCHAR(100)  NOT NULL,        -- category gốc: Electronics, Beauty...
    unit_price            NUMERIC(12,2) NOT NULL,
    cost_price            NUMERIC(12,2) NOT NULL,
    product_status        VARCHAR(20)   NOT NULL         -- active/inactive/discontinued
);

-- 4. dim_payment_method - phương thức thanh toán
--    Nguồn: DISTINCT core.payments.payment_method + 1 dòng 'unknown' (key = 0).
--    Lý do có 'unknown': 483/5000 đơn chưa có payment; fact vẫn phải có FK NOT NULL
--    nên trỏ về dòng 0 thay vì để NULL (NULL làm mất dòng khi INNER JOIN).
--    Transform: thêm method_name dễ đọc và is_cashless (cash vs không dùng tiền mặt).
CREATE TABLE IF NOT EXISTS mart.dim_payment_method (
    payment_method_key  SERIAL      PRIMARY KEY,
    payment_method      VARCHAR(20) NOT NULL UNIQUE,     -- natural key: cash, card, ..., unknown
    method_name         VARCHAR(50) NOT NULL,
    is_cashless         BOOLEAN                          -- NULL cho 'unknown'
);

-- 5. dim_order_status - trạng thái đơn
--    Nguồn: core.order_status (bảng tra cứu 5 dòng).
--    Transform: thêm cờ is_revenue (chỉ completed được tính doanh thu - quy ước từ Lab 02)
--               và is_final (completed/cancelled: đơn đã kết thúc vòng đời).
CREATE TABLE IF NOT EXISTS mart.dim_order_status (
    order_status_key  SERIAL      PRIMARY KEY,
    status_code       VARCHAR(20) NOT NULL UNIQUE,       -- natural key: core.order_status.status_code
    status_name       VARCHAR(50) NOT NULL,
    sort_order        SMALLINT    NOT NULL,
    is_revenue        BOOLEAN     NOT NULL,
    is_final          BOOLEAN     NOT NULL
);

-- 6. fact_sales - doanh số, GRAIN = 1 order_item
--    Nguồn: core.order_items JOIN core.orders (ngày, khách, status) JOIN core.products
--           LEFT JOIN core.payments (phương thức; mỗi đơn tối đa 1 payment - đã kiểm ở Lab 02).
--    Transform: natural key -> surrogate key qua lookup 5 dim; order_date -> date_key (giờ VN);
--               payment NULL -> key 0 ('unknown').
--    Measures (additive):
--      quantity, unit_price (giá lúc bán, non-additive - chỉ để tham chiếu),
--      gross_amount = quantity * unit_price,
--      discount     = core.order_items.discount_amount,
--      revenue      = gross_amount - discount (= core.order_items.line_amount).
--    Degenerate dimensions: order_id (đếm đơn, tính AOV), order_item_id (truy vết về OLTP).
CREATE TABLE IF NOT EXISTS mart.fact_sales (
    sales_key           BIGSERIAL     PRIMARY KEY,
    date_key            INTEGER       NOT NULL REFERENCES mart.dim_date (date_key),
    customer_key        INTEGER       NOT NULL REFERENCES mart.dim_customer (customer_key),
    product_key         INTEGER       NOT NULL REFERENCES mart.dim_product (product_key),
    payment_method_key  INTEGER       NOT NULL REFERENCES mart.dim_payment_method (payment_method_key),
    order_status_key    INTEGER       NOT NULL REFERENCES mart.dim_order_status (order_status_key),
    order_id            VARCHAR(10)   NOT NULL,          -- degenerate dimension
    order_item_id       VARCHAR(12)   NOT NULL UNIQUE,   -- degenerate dimension, 1-1 với grain
    quantity            INTEGER       NOT NULL CHECK (quantity > 0),
    unit_price          NUMERIC(12,2) NOT NULL CHECK (unit_price >= 0),
    gross_amount        NUMERIC(12,2) NOT NULL,
    discount            NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (discount >= 0),
    revenue             NUMERIC(12,2) NOT NULL,
    CHECK (gross_amount = quantity * unit_price),
    CHECK (revenue = gross_amount - discount)
);

-- Index cho cột FK của fact (PostgreSQL không tự tạo) + order_id để COUNT DISTINCT / tra đơn.
-- Dim đã có index qua PK + UNIQUE natural key (dùng khi lookup lúc load).
CREATE INDEX IF NOT EXISTS idx_fact_sales_date_key     ON mart.fact_sales (date_key);
CREATE INDEX IF NOT EXISTS idx_fact_sales_customer_key ON mart.fact_sales (customer_key);
CREATE INDEX IF NOT EXISTS idx_fact_sales_product_key  ON mart.fact_sales (product_key);
CREATE INDEX IF NOT EXISTS idx_fact_sales_payment_key  ON mart.fact_sales (payment_method_key);
CREATE INDEX IF NOT EXISTS idx_fact_sales_status_key   ON mart.fact_sales (order_status_key);
CREATE INDEX IF NOT EXISTS idx_fact_sales_order_id     ON mart.fact_sales (order_id);
CREATE INDEX IF NOT EXISTS idx_dim_date_year_month     ON mart.dim_date (year, month);
CREATE INDEX IF NOT EXISTS idx_dim_product_category    ON mart.dim_product (category);

COMMENT ON TABLE mart.fact_sales IS 'GRAIN: one row per order_item. Nguon: core.order_items + orders + products + payments';


-- [LOAD] =====================================================================
-- Full refresh: xoá fact + dim rồi nạp lại từ OLTP, reset SERIAL để key ổn định giữa các lần chạy.
-- Thứ tự: 5 dim trước, fact sau (fact cần key của dim). Cả khối chạy trong 1 transaction.
BEGIN;

TRUNCATE mart.fact_sales, mart.dim_date, mart.dim_customer, mart.dim_product,
         mart.dim_payment_method, mart.dim_order_status RESTART IDENTITY;

-- LOAD 1: dim_date - mỗi ngày trong khoảng MIN..MAX(order_date) theo giờ VN (kể cả ngày không có đơn,
-- để báo cáo theo ngày không bị "lủng").
INSERT INTO mart.dim_date
SELECT TO_CHAR(d, 'YYYYMMDD')::INT             AS date_key,
       d::DATE                                 AS full_date,
       EXTRACT(YEAR    FROM d)                 AS year,
       EXTRACT(QUARTER FROM d)                 AS quarter,
       EXTRACT(MONTH   FROM d)                 AS month,
       TRIM(TO_CHAR(d, 'Month'))               AS month_name,
       TO_CHAR(d, 'YYYY-MM')                   AS year_month,
       EXTRACT(WEEK    FROM d)                 AS week_of_year,
       EXTRACT(DAY     FROM d)                 AS day_of_month,
       EXTRACT(ISODOW  FROM d)                 AS day_of_week,
       TRIM(TO_CHAR(d, 'Day'))                 AS day_name,
       EXTRACT(ISODOW  FROM d) IN (6, 7)       AS is_weekend
FROM generate_series(
         (SELECT MIN((order_date AT TIME ZONE 'Asia/Ho_Chi_Minh')::DATE) FROM core.orders),
         (SELECT MAX((order_date AT TIME ZONE 'Asia/Ho_Chi_Minh')::DATE) FROM core.orders),
         INTERVAL '1 day') AS g(d);

-- LOAD 2: dim_customer - map city -> region.
INSERT INTO mart.dim_customer
       (customer_id, full_name, city, region, customer_segment, status, created_date)
SELECT customer_id, full_name, city,
       CASE
           WHEN city IN ('Hanoi', 'Hai Phong', 'Quang Ninh', 'Bac Ninh') THEN 'Mien Bac'
           WHEN city IN ('Vinh', 'Hue', 'Da Nang', 'Nha Trang')          THEN 'Mien Trung'
           WHEN city IN ('Ho Chi Minh City', 'Can Tho')                  THEN 'Mien Nam'
           ELSE 'Unknown'                                  -- city mới/NULL: không làm hỏng load
       END,
       COALESCE(customer_segment, 'Unknown'),
       status,
       (created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::DATE
FROM core.customers
ORDER BY customer_id;

-- LOAD 3: dim_product - denormalize category lá + category cha.
INSERT INTO mart.dim_product
       (product_id, product_name, category_id, category, parent_category,
        unit_price, cost_price, product_status)
SELECT p.product_id, p.product_name, p.category_id,
       c.category_name,
       COALESCE(pc.category_name, c.category_name),   -- category gốc thì cha = chính nó
       p.unit_price, p.cost_price, p.status
FROM core.products p
JOIN core.categories c       ON c.category_id  = p.category_id
LEFT JOIN core.categories pc ON pc.category_id = c.parent_category_id
ORDER BY p.product_id;

-- LOAD 4a: dim_payment_method - dòng 0 = 'unknown' (đơn chưa có payment), rồi các method thực tế.
INSERT INTO mart.dim_payment_method (payment_method_key, payment_method, method_name, is_cashless)
VALUES (0, 'unknown', 'Chua thanh toan', NULL);

INSERT INTO mart.dim_payment_method (payment_method, method_name, is_cashless)
SELECT payment_method,
       CASE payment_method
           WHEN 'cash'          THEN 'Tien mat (COD)'
           WHEN 'bank_transfer' THEN 'Chuyen khoan'
           WHEN 'card'          THEN 'The'
           WHEN 'e_wallet'      THEN 'Vi dien tu'
           ELSE payment_method
       END,
       payment_method <> 'cash'
FROM (SELECT DISTINCT payment_method FROM core.payments) m
ORDER BY m.payment_method;

-- LOAD 4b: dim_order_status - thêm cờ nghiệp vụ.
INSERT INTO mart.dim_order_status (status_code, status_name, sort_order, is_revenue, is_final)
SELECT status_code, status_name, sort_order,
       status_code = 'completed',
       status_code IN ('completed', 'cancelled')
FROM core.order_status
ORDER BY sort_order;

-- LOAD 5: fact_sales - orders -> order_items -> products -> payments, rồi lookup surrogate key.
-- INNER JOIN tới dim là cố ý: thiếu dim nào thì dòng đó không vào fact -> bị bắt ở [VERIFY] (row count).
INSERT INTO mart.fact_sales
       (date_key, customer_key, product_key, payment_method_key, order_status_key,
        order_id, order_item_id, quantity, unit_price, gross_amount, discount, revenue)
SELECT TO_CHAR(o.order_date AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYYMMDD')::INT,
       dc.customer_key,
       dp.product_key,
       COALESCE(dpm.payment_method_key, 0),
       ds.order_status_key,
       o.order_id,
       oi.order_item_id,
       oi.quantity,
       oi.unit_price,
       oi.quantity * oi.unit_price,
       oi.discount_amount,
       oi.quantity * oi.unit_price - oi.discount_amount
FROM core.orders o
JOIN core.order_items oi            ON oi.order_id         = o.order_id
JOIN core.products pr               ON pr.product_id       = oi.product_id
LEFT JOIN core.payments pay         ON pay.order_id        = o.order_id
JOIN mart.dim_customer dc           ON dc.customer_id      = o.customer_id
JOIN mart.dim_product dp            ON dp.product_id       = pr.product_id
JOIN mart.dim_order_status ds       ON ds.status_code      = o.status
LEFT JOIN mart.dim_payment_method dpm ON dpm.payment_method = pay.payment_method
ORDER BY o.order_date, oi.order_item_id;

COMMIT;

ANALYZE mart.dim_date, mart.dim_customer, mart.dim_product,
        mart.dim_payment_method, mart.dim_order_status, mart.fact_sales;


-- [VERIFY] ===================================================================
-- (1) Row count từng bảng mart, so với nguồn OLTP.
SELECT 'dim_date'           AS table_name, COUNT(*) AS mart_rows,
       (SELECT MAX((order_date AT TIME ZONE 'Asia/Ho_Chi_Minh')::DATE)
             - MIN((order_date AT TIME ZONE 'Asia/Ho_Chi_Minh')::DATE) + 1 FROM core.orders) AS oltp_rows,
       'so ngay MIN..MAX(order_date)' AS oltp_source
FROM mart.dim_date
UNION ALL
SELECT 'dim_customer',       COUNT(*), (SELECT COUNT(*) FROM core.customers),  'core.customers'
FROM mart.dim_customer
UNION ALL
SELECT 'dim_product',        COUNT(*), (SELECT COUNT(*) FROM core.products),   'core.products'
FROM mart.dim_product
UNION ALL
SELECT 'dim_payment_method', COUNT(*), (SELECT COUNT(DISTINCT payment_method) + 1 FROM core.payments),
       'DISTINCT payments.payment_method + unknown'
FROM mart.dim_payment_method
UNION ALL
SELECT 'dim_order_status',   COUNT(*), (SELECT COUNT(*) FROM core.order_status), 'core.order_status'
FROM mart.dim_order_status
UNION ALL
SELECT 'fact_sales',         COUNT(*), (SELECT COUNT(*) FROM core.order_items), 'core.order_items'
FROM mart.fact_sales;

-- (2) Đối soát revenue OLTP <-> Mart, tách theo status (mọi status + riêng completed).
WITH oltp AS (
    SELECT status, COUNT(*) AS orders, SUM(order_total) AS oltp_revenue
    FROM core.orders GROUP BY status
),
mart AS (
    SELECT ds.status_code AS status, COUNT(DISTINCT f.order_id) AS orders,
           SUM(f.revenue) AS mart_revenue
    FROM mart.fact_sales f
    JOIN mart.dim_order_status ds ON ds.order_status_key = f.order_status_key
    GROUP BY ds.status_code
)
SELECT COALESCE(o.status, 'TOTAL')        AS status,
       SUM(o.orders)                      AS oltp_orders,
       SUM(m.orders)                      AS mart_orders,
       SUM(o.oltp_revenue)                AS oltp_revenue,
       SUM(m.mart_revenue)                AS mart_revenue,
       SUM(m.mart_revenue) - SUM(o.oltp_revenue) AS diff
FROM oltp o
FULL JOIN mart m ON m.status = o.status
GROUP BY ROLLUP (o.status)
ORDER BY o.status NULLS LAST;

-- (3) Giải thích các con số "trông như lệch": gross vs revenue (discount), payments vs orders.
SELECT 'mart gross_amount (chua tru discount)' AS item, SUM(gross_amount) AS amount FROM mart.fact_sales
UNION ALL
SELECT 'mart discount',                          SUM(discount)     FROM mart.fact_sales
UNION ALL
SELECT 'mart revenue = gross - discount',        SUM(revenue)      FROM mart.fact_sales
UNION ALL
SELECT 'oltp SUM(orders.order_total)',           SUM(order_total)  FROM core.orders
UNION ALL
SELECT 'oltp SUM(payments.amount) status=success', SUM(amount)     FROM core.payments WHERE payment_status = 'success'
UNION ALL
SELECT 'mart revenue cua don payment_method = unknown', SUM(f.revenue)
FROM mart.fact_sales f WHERE f.payment_method_key = 0;

-- (4) Kiểm tra toàn vẹn: không có FK mồ côi, không trùng grain, measure khớp từng dòng với OLTP.
SELECT 'fact rows khong khop dim_date'              AS check_name,
       COUNT(*) AS bad_rows
FROM mart.fact_sales f LEFT JOIN mart.dim_date d USING (date_key) WHERE d.date_key IS NULL
UNION ALL
SELECT 'order_item_id trung trong fact',
       COUNT(*) - COUNT(DISTINCT order_item_id) FROM mart.fact_sales
UNION ALL
SELECT 'order_item OLTP chua load vao fact',
       COUNT(*) FROM core.order_items oi
       WHERE NOT EXISTS (SELECT 1 FROM mart.fact_sales f WHERE f.order_item_id = oi.order_item_id)
UNION ALL
SELECT 'fact.revenue <> order_items.line_amount',
       COUNT(*) FROM mart.fact_sales f
       JOIN core.order_items oi ON oi.order_item_id = f.order_item_id
       WHERE f.revenue <> oi.line_amount;
