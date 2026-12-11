-- Buổi 2 - Phần 1.2: xuất docs/query_results.csv (2 bảng: tháng-doanh thu, category-doanh thu)
-- Chạy với psql --csv -q. Cột table_name cho biết dòng thuộc bảng nào.
-- Doanh thu: đơn completed (giống Q6 và Q9 trong 02_exercises_basic.sql).

SET TIME ZONE 'Asia/Ho_Chi_Minh';

WITH monthly AS (
    SELECT 'monthly_revenue'                         AS table_name,
           TO_CHAR(order_date, 'YYYY-MM')            AS dimension,
           COUNT(*)                                  AS completed_orders,
           SUM(order_total)                          AS revenue
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY TO_CHAR(order_date, 'YYYY-MM')
), by_category AS (
    SELECT 'category_revenue'                        AS table_name,
           c.category_name                           AS dimension,
           COUNT(DISTINCT o.order_id)                AS completed_orders,
           SUM(oi.line_amount)                       AS revenue
    FROM core.order_items oi
    JOIN core.orders     o ON o.order_id    = oi.order_id
    JOIN core.products   p ON p.product_id  = oi.product_id
    JOIN core.categories c ON c.category_id = p.category_id
    WHERE o.status = 'completed'
    GROUP BY c.category_name
)
SELECT table_name, dimension, completed_orders, revenue
FROM (
    SELECT *, 1 AS t FROM monthly
    UNION ALL
    SELECT *, 2 AS t FROM by_category
) x
ORDER BY t,                                    -- bảng tháng trước, category sau
         CASE WHEN t = 1 THEN dimension END,   -- tháng: theo thời gian
         revenue DESC;                         -- category: doanh thu giảm dần
