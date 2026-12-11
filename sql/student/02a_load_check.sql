-- Lab 02 - Bước 1: kiểm tra seed data đã nạp đủ
-- Chạy SAU scripts/bootstrap.sh.
-- Số dòng kỳ vọng = số dòng file CSV trừ dòng header.

SET TIME ZONE 'Asia/Ho_Chi_Minh';

-- (1) Số dòng từng bảng so với CSV
WITH expected(table_name, expected_rows) AS (
    VALUES ('categories', 20), ('customers', 1000), ('products', 500),
           ('orders', 5000), ('order_items', 12717), ('payments', 4517)
), actual AS (
    SELECT 'categories'  AS table_name, COUNT(*) AS actual_rows FROM core.categories  UNION ALL
    SELECT 'customers',                 COUNT(*)               FROM core.customers   UNION ALL
    SELECT 'products',                  COUNT(*)               FROM core.products    UNION ALL
    SELECT 'orders',                    COUNT(*)               FROM core.orders      UNION ALL
    SELECT 'order_items',               COUNT(*)               FROM core.order_items UNION ALL
    SELECT 'payments',                  COUNT(*)               FROM core.payments
)
SELECT e.table_name, e.expected_rows, a.actual_rows,
       CASE WHEN e.expected_rows = a.actual_rows THEN 'OK' ELSE 'SAI' END AS result
FROM expected e
JOIN actual a USING (table_name)
ORDER BY e.table_name;

-- (2) Khoảng thời gian dữ liệu đơn hàng (giờ Việt Nam)
SELECT MIN(order_date) AS first_order, MAX(order_date) AS last_order
FROM core.orders;

-- (3) Bảng tham chiếu order_status vẫn đủ 5 trạng thái
SELECT status_code, status_name FROM core.order_status ORDER BY sort_order;
