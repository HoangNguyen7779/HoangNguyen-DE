-- Buổi 2 - Phần 2: Nâng cao (đề MD01-B2)
--   [2.1] Advanced analytics: window functions + churn
--   [2.2] Performance: EXPLAIN ANALYZE trước/sau khi có index
--         (giải thích + output: docs/explain_output/02-explain.md)
-- Quy ước: doanh thu = đơn completed; giờ Việt Nam.

SET TIME ZONE 'Asia/Ho_Chi_Minh';

-- [2.1] ==================== Bonus 2.1: ADVANCED ANALYTICS ====================

-- Bonus 2.1.1: Cumulative revenue theo tháng
--   SUM(...) OVER (ORDER BY month) = cộng dồn từ tháng đầu đến tháng hiện tại.
WITH monthly AS (
    SELECT DATE_TRUNC('month', order_date)::date AS order_month,
           SUM(order_total)                      AS revenue
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY order_month
)
SELECT order_month,
       revenue,
       SUM(revenue) OVER (ORDER BY order_month) AS cumulative_revenue,
       ROUND(100.0 * (revenue - LAG(revenue) OVER (ORDER BY order_month))
             / LAG(revenue) OVER (ORDER BY order_month), 2) AS mom_growth_pct
FROM monthly
ORDER BY order_month;

-- Bonus 2.1.2: Tỷ trọng doanh thu từng category
--   SUM(revenue) OVER () = tổng của cả kết quả -> chia ra % từng dòng.
WITH by_category AS (
    SELECT c.category_name, SUM(oi.line_amount) AS revenue
    FROM core.order_items oi
    JOIN core.orders     o ON o.order_id    = oi.order_id
    JOIN core.products   p ON p.product_id  = oi.product_id
    JOIN core.categories c ON c.category_id = p.category_id
    WHERE o.status = 'completed'
    GROUP BY c.category_name
)
SELECT category_name,
       revenue,
       ROUND(revenue / SUM(revenue) OVER () * 100, 2)                       AS revenue_pct,
       ROUND(SUM(revenue) OVER (ORDER BY revenue DESC) / SUM(revenue) OVER () * 100, 2)
                                                                            AS cumulative_pct
FROM by_category
ORDER BY revenue DESC;

-- Bonus 2.1.3: Customers "churn" - không có order nào trong 30 ngày tính đến MAX(order_date).
--   Mốc = đơn cuối cùng của toàn bộ dữ liệu (2026-06-29 22:51+07), không dùng NOW()
--   vì dữ liệu là lịch sử; dùng NOW() thì mọi khách đều thành churn.
--   Chỉ xét khách đã từng đặt đơn (khách chưa từng mua: xem Q2).
WITH ref AS (
    SELECT MAX(order_date) AS ref_date FROM core.orders
), last_order AS (
    SELECT customer_id, MAX(order_date) AS last_order_date, COUNT(*) AS orders
    FROM core.orders
    GROUP BY customer_id
)
SELECT l.customer_id, c.full_name, c.customer_segment, l.orders,
       l.last_order_date,
       EXTRACT(DAY FROM r.ref_date - l.last_order_date)::int AS days_since_last_order
FROM last_order l
CROSS JOIN ref r
JOIN core.customers c ON c.customer_id = l.customer_id
WHERE l.last_order_date < r.ref_date - INTERVAL '30 days'
ORDER BY days_since_last_order DESC, l.customer_id;

-- Bonus 2.1.3 (tổng hợp): tỷ lệ churn trên số khách đã từng mua
WITH ref AS (
    SELECT MAX(order_date) AS ref_date FROM core.orders
), last_order AS (
    SELECT customer_id, MAX(order_date) AS last_order_date
    FROM core.orders
    GROUP BY customer_id
)
SELECT COUNT(*)                                                             AS customers_with_orders,
       COUNT(*) FILTER (WHERE last_order_date < ref_date - INTERVAL '30 days') AS churned,
       ROUND(100.0 * COUNT(*) FILTER (WHERE last_order_date < ref_date - INTERVAL '30 days')
             / COUNT(*), 2)                                                 AS churn_rate_pct
FROM last_order CROSS JOIN ref;

-- [2.2] ==================== Bonus 2.2: EXPLAIN ANALYZE ====================
-- Query ví dụ: Q12 lọc cho 1 đơn hàng (màn hình "chi tiết đơn hàng").
-- Xoá index -> đo -> tạo lại index -> đo. Cuối script index được tạo lại
-- như trong 01_create_oltp.sql.

-- Làm nóng cache để 2 lần đo công bằng (đọc toàn bộ bảng vào bộ nhớ)
SELECT COUNT(*) AS warm_up_rows FROM core.order_items;

-- (A) TRƯỚC: không có index trên order_items.order_id
DROP INDEX IF EXISTS core.idx_order_items_order_id;
ANALYZE core.order_items;

EXPLAIN (ANALYZE, BUFFERS)
SELECT oi.order_item_id, oi.order_id, p.product_name,
       oi.unit_price AS price, oi.quantity, oi.line_amount
FROM core.order_items oi
JOIN core.products p ON p.product_id = oi.product_id
WHERE oi.order_id = 'ORD002732';

-- (B) SAU: tạo lại index
CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON core.order_items (order_id);
ANALYZE core.order_items;

EXPLAIN (ANALYZE, BUFFERS)
SELECT oi.order_item_id, oi.order_id, p.product_name,
       oi.unit_price AS price, oi.quantity, oi.line_amount
FROM core.order_items oi
JOIN core.products p ON p.product_id = oi.product_id
WHERE oi.order_id = 'ORD002732';
