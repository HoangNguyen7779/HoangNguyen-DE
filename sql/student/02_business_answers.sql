-- Buổi 2 - Phần 1.4: 5 business questions (đề MD01-B2)
-- Đáp án + nhận xét: docs/answers_02.md
-- Quy ước: tiền (revenue, chi tiêu, AOV) chỉ tính đơn completed;
--          đếm số đơn tính mọi đơn đã đặt.

SET TIME ZONE 'Asia/Ho_Chi_Minh';

-- B1: Total revenue tháng 7/2026 là bao nhiêu?
SELECT COUNT(*)                      AS completed_orders,
       COALESCE(SUM(order_total), 0) AS revenue_2026_07
FROM core.orders
WHERE status = 'completed'
  AND order_date >= '2026-07-01' AND order_date < '2026-08-01';

-- B1 (kiểm tra): dữ liệu có đến tháng 7 không?
SELECT MIN(order_date) AS first_order, MAX(order_date) AS last_order
FROM core.orders;

-- B2: Customer nào có tổng chi tiêu cao nhất (id + tên + số tiền)?
SELECT c.customer_id, c.full_name,
       COUNT(*)           AS completed_orders,
       SUM(o.order_total) AS total_spent
FROM core.orders o
JOIN core.customers c ON c.customer_id = o.customer_id
WHERE o.status = 'completed'
GROUP BY c.customer_id, c.full_name
ORDER BY total_spent DESC
LIMIT 1;

-- B2 (đối chiếu): nếu tính cả đơn chưa hoàn tất/đã huỷ thì ai đứng đầu?
SELECT c.customer_id, c.full_name,
       COUNT(*)                                             AS all_orders,
       SUM(o.order_total)                                   AS total_all_status,
       SUM(o.order_total) FILTER (WHERE o.status = 'completed') AS total_completed
FROM core.orders o
JOIN core.customers c ON c.customer_id = o.customer_id
GROUP BY c.customer_id, c.full_name
ORDER BY total_all_status DESC
LIMIT 1;

-- B3: Category nào có số lượng orders cao nhất?
--     1 đơn có thể có nhiều sản phẩm cùng category -> phải COUNT(DISTINCT order_id).
SELECT c.category_name,
       COUNT(DISTINCT o.order_id)                                          AS orders,
       COUNT(DISTINCT o.order_id) FILTER (WHERE o.status = 'completed')    AS completed_orders,
       COUNT(*)                                                            AS order_lines
FROM core.order_items oi
JOIN core.orders     o ON o.order_id    = oi.order_id
JOIN core.products   p ON p.product_id  = oi.product_id
JOIN core.categories c ON c.category_id = p.category_id
GROUP BY c.category_name
ORDER BY orders DESC
LIMIT 3;

-- B4: Average order value (AOV) là bao nhiêu?
SELECT COUNT(*)                   AS completed_orders,
       SUM(order_total)           AS revenue,
       ROUND(AVG(order_total), 2) AS aov
FROM core.orders
WHERE status = 'completed';

-- B5: Có bao nhiêu customers có hơn 3 orders?
SELECT
    (SELECT COUNT(*) FROM (SELECT customer_id FROM core.orders
                           GROUP BY customer_id HAVING COUNT(*) > 3) x) AS customers_gt3_orders,
    (SELECT COUNT(*) FROM (SELECT customer_id FROM core.orders
                           WHERE status = 'completed'
                           GROUP BY customer_id HAVING COUNT(*) > 3) x) AS customers_gt3_completed;
