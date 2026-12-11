-- Lab 02 - Bước 5: xuất KPI từ DB dạng key,value để so với scripts/kpi_from_csv.py
-- Chạy với psql -At -F, (không header, ngăn cách bằng dấu phẩy).
-- Số tiền làm tròn 2 chữ số để trùng định dạng bên Python.

SET TIME ZONE 'Asia/Ho_Chi_Minh';

WITH completed AS (
    SELECT * FROM core.orders WHERE status = 'completed'
), kpi(key, value) AS (
              SELECT 'rows.categories',  COUNT(*)::text FROM core.categories
    UNION ALL SELECT 'rows.customers',   COUNT(*)::text FROM core.customers
    UNION ALL SELECT 'rows.products',    COUNT(*)::text FROM core.products
    UNION ALL SELECT 'rows.orders',      COUNT(*)::text FROM core.orders
    UNION ALL SELECT 'rows.order_items', COUNT(*)::text FROM core.order_items
    UNION ALL SELECT 'rows.payments',    COUNT(*)::text FROM core.payments
    UNION ALL SELECT 'customers.active', COUNT(*)::text FROM core.customers WHERE status = 'active'
    UNION ALL SELECT 'orders.completed', COUNT(*)::text FROM completed
    UNION ALL SELECT 'revenue.total',    ROUND(SUM(order_total), 2)::text FROM completed
    UNION ALL SELECT 'revenue.aov',      ROUND(AVG(order_total), 2)::text FROM completed
    UNION ALL SELECT 'revenue.month.' || TO_CHAR(order_date, 'YYYY-MM'), ROUND(SUM(order_total), 2)::text
              FROM completed GROUP BY TO_CHAR(order_date, 'YYYY-MM')
    UNION ALL SELECT 'revenue.channel.' || channel, ROUND(SUM(order_total), 2)::text
              FROM completed GROUP BY channel
    UNION ALL SELECT 'payments.success_rate_pct',
              ROUND(100.0 * COUNT(*) FILTER (WHERE payment_status = 'success') / COUNT(*), 2)::text
              FROM core.payments
    UNION ALL SELECT 'reconcile.sum_order_total', ROUND(SUM(order_total), 2)::text FROM core.orders
    UNION ALL SELECT 'reconcile.sum_item_net',    ROUND(SUM(line_amount), 2)::text FROM core.order_items
)
SELECT key || ',' || value FROM kpi ORDER BY key COLLATE "C";
