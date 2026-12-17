-- Lab 04 - Bonus 2.2: cùng 1 KPI chạy trên OLTP (schema core) và trên Mart (schema mart).
-- Đo bằng scripts/perf_04.sh (mỗi query: 1 lần làm nóng + 7 lần EXPLAIN ANALYZE, lấy trung vị).
-- Kết quả + nhận xét: docs/mart_performance/04-perf.md
--
-- Cả 2 phía lọc đơn completed và tính revenue ở mức dòng hàng (line_amount = revenue), nên kết quả
-- phải giống hệt nhau (kiểm ở phần [CHECK]).
SET TIME ZONE 'Asia/Ho_Chi_Minh';


-- [P1.OLTP] Revenue by month - OLTP: orders JOIN order_items, tháng tính bằng DATE_TRUNC trên từng dòng
EXPLAIN (ANALYZE, BUFFERS)
SELECT DATE_TRUNC('month', o.order_date) AS month,
       SUM(oi.line_amount)              AS revenue
FROM core.orders o
JOIN core.order_items oi ON oi.order_id = o.order_id
WHERE o.status = 'completed'
GROUP BY 1
ORDER BY 1;

-- [P1.MART] Revenue by month - Mart: fact JOIN dim_date (+ dim_order_status để lọc completed)
EXPLAIN (ANALYZE, BUFFERS)
SELECT d.year_month,
       SUM(f.revenue) AS revenue
FROM mart.fact_sales f
JOIN mart.dim_date d         ON d.date_key         = f.date_key
JOIN mart.dim_order_status s ON s.order_status_key = f.order_status_key
WHERE s.is_revenue
GROUP BY d.year_month
ORDER BY d.year_month;

-- [P2.OLTP] Revenue by month x category - OLTP: 4 bảng (orders -> order_items -> products -> categories)
EXPLAIN (ANALYZE, BUFFERS)
SELECT DATE_TRUNC('month', o.order_date) AS month,
       c.category_name,
       SUM(oi.line_amount)              AS revenue
FROM core.orders o
JOIN core.order_items oi ON oi.order_id    = o.order_id
JOIN core.products p     ON p.product_id   = oi.product_id
JOIN core.categories c   ON c.category_id  = p.category_id
WHERE o.status = 'completed'
GROUP BY 1, 2
ORDER BY 1, 2;

-- [P2.MART] Revenue by month x category - Mart: star join, category đã nằm sẵn trong dim_product
EXPLAIN (ANALYZE, BUFFERS)
SELECT d.year_month,
       p.category,
       SUM(f.revenue) AS revenue
FROM mart.fact_sales f
JOIN mart.dim_date d         ON d.date_key         = f.date_key
JOIN mart.dim_product p      ON p.product_key      = f.product_key
JOIN mart.dim_order_status s ON s.order_status_key = f.order_status_key
WHERE s.is_revenue
GROUP BY d.year_month, p.category
ORDER BY d.year_month, p.category;


-- [CHECK] 2 phía trả về cùng kết quả (EXCEPT 2 chiều = 0 dòng)
WITH oltp AS (
    SELECT TO_CHAR(o.order_date, 'YYYY-MM') AS ym, c.category_name AS category, SUM(oi.line_amount) AS revenue
    FROM core.orders o
    JOIN core.order_items oi ON oi.order_id   = o.order_id
    JOIN core.products p     ON p.product_id  = oi.product_id
    JOIN core.categories c   ON c.category_id = p.category_id
    WHERE o.status = 'completed'
    GROUP BY 1, 2
),
mart AS (
    SELECT d.year_month AS ym, p.category, SUM(f.revenue) AS revenue
    FROM mart.fact_sales f
    JOIN mart.dim_date d         ON d.date_key         = f.date_key
    JOIN mart.dim_product p      ON p.product_key      = f.product_key
    JOIN mart.dim_order_status s ON s.order_status_key = f.order_status_key
    WHERE s.is_revenue
    GROUP BY 1, 2
)
SELECT (SELECT COUNT(*) FROM oltp)                                  AS oltp_rows,
       (SELECT COUNT(*) FROM mart)                                  AS mart_rows,
       (SELECT COUNT(*) FROM (SELECT * FROM oltp EXCEPT SELECT * FROM mart) x) AS only_in_oltp,
       (SELECT COUNT(*) FROM (SELECT * FROM mart EXCEPT SELECT * FROM oltp) x) AS only_in_mart;
