-- Buổi 2: SQL Fundamentals & Business Analytics
--   Phần [1.1] Q1-Q5   Basic queries        (đề MD01-B2)
--   Phần [1.2] Q6-Q10  Aggregate & grouping (đề MD01-B2)
--   Phần [1.3] Q11-Q15 JOIN operations      (đề MD01-B2)
--   Phần [TODO] 10 business questions của template lab (labs/session_02.md)
--
-- Tên cột trong đề -> tên cột trong schema core:
--   orders.total_amount -> order_total     orders.id / order_items.id -> order_id / order_item_id
--   order_status        -> orders.status   price -> order_items.unit_price
--   customer_name       -> customers.full_name   customer_email -> customers.email
--
-- Quy ước dùng chung (theo docs/business_requirements.md):
--   Tiền (revenue, chi tiêu, AOV): chỉ tính đơn status = 'completed'.
--   Đếm số đơn: tính mọi đơn đã đặt (mọi status), trừ khi ghi khác.
--   Ngày/tháng theo giờ Việt Nam -> SET TIME ZONE bên dưới.
--   (Container Postgres mặc định UTC: đơn lúc 2026-03-01 06:00+07 sẽ bị tính
--    sang ngày 28/02 nếu quên dòng này.)

SET TIME ZONE 'Asia/Ho_Chi_Minh';

-- [1.1] ==================== BASIC QUERIES (Q1-Q5) ====================

-- Q1: SELECT with filtering - tất cả orders có total_amount > 100.
--     Đơn vị là VND, đơn nhỏ nhất 90.000 nên cả 5000 đơn đều thoả.
SELECT order_id, customer_id, order_date, status, order_total
FROM core.orders
WHERE order_total > 100
ORDER BY order_id;

-- Q2: NULL handling - customers chưa có order nào.
--     LEFT JOIN giữ mọi customer; customer không khớp order nào có o.order_id = NULL.
SELECT c.customer_id, c.full_name, c.city, c.status, c.created_at
FROM core.customers c
LEFT JOIN core.orders o ON o.customer_id = c.customer_id
WHERE o.order_id IS NULL
ORDER BY c.customer_id;

-- Q3: ORDER BY - top 10 customers theo tổng chi tiêu (đơn completed).
SELECT o.customer_id, c.full_name,
       COUNT(*)           AS completed_orders,
       SUM(o.order_total) AS total_spent
FROM core.orders o
JOIN core.customers c ON c.customer_id = o.customer_id
WHERE o.status = 'completed'
GROUP BY o.customer_id, c.full_name
ORDER BY total_spent DESC, o.customer_id
LIMIT 10;

-- Q4: COUNT/DISTINCT - số customers khác nhau có đơn hàng.
--     COUNT(*) đếm đơn, COUNT(DISTINCT customer_id) đếm khách.
SELECT COUNT(*)                    AS total_orders,
       COUNT(DISTINCT customer_id) AS customers_with_orders
FROM core.orders;

-- Q5: LIMIT - 5 orders mới nhất theo order_date.
SELECT order_id, customer_id, order_date, status, order_total
FROM core.orders
ORDER BY order_date DESC, order_id DESC
LIMIT 5;

-- [1.2] ==================== AGGREGATE & GROUPING (Q6-Q10) ====================

-- Q6: Tổng doanh thu theo từng tháng (đơn completed).
SELECT DATE_TRUNC('month', order_date)::date AS order_month,
       COUNT(*)                              AS completed_orders,
       SUM(order_total)                      AS revenue
FROM core.orders
WHERE status = 'completed'
GROUP BY order_month
ORDER BY order_month;

-- Q7: Trung bình giá trị đơn hàng theo từng customer (đơn completed).
SELECT customer_id,
       COUNT(*)                   AS completed_orders,
       ROUND(AVG(order_total), 0) AS avg_order_value
FROM core.orders
WHERE status = 'completed'
GROUP BY customer_id
ORDER BY avg_order_value DESC, customer_id;

-- Q8: Số lượng đơn hàng theo từng order_status.
SELECT status AS order_status, COUNT(*) AS orders
FROM core.orders
GROUP BY status
ORDER BY orders DESC;

-- Q9: Tổng doanh thu theo category (order_items -> products -> categories).
--     Doanh thu dòng = line_amount (quantity * unit_price - discount), chỉ đơn completed.
SELECT c.category_id, c.category_name,
       SUM(oi.line_amount) AS revenue
FROM core.order_items oi
JOIN core.orders     o ON o.order_id    = oi.order_id
JOIN core.products   p ON p.product_id  = oi.product_id
JOIN core.categories c ON c.category_id = p.category_id
WHERE o.status = 'completed'
GROUP BY c.category_id, c.category_name
ORDER BY revenue DESC;

-- Q10: HAVING - categories có tổng doanh thu > 1000.
--      Đơn vị VND nên cả 15 category đều thoả (nhỏ nhất ~2,3 tỷ).
--      WHERE lọc từng dòng trước khi gộp, HAVING lọc nhóm sau khi gộp.
SELECT c.category_id, c.category_name,
       SUM(oi.line_amount) AS revenue
FROM core.order_items oi
JOIN core.orders     o ON o.order_id    = oi.order_id
JOIN core.products   p ON p.product_id  = oi.product_id
JOIN core.categories c ON c.category_id = p.category_id
WHERE o.status = 'completed'
GROUP BY c.category_id, c.category_name
HAVING SUM(oi.line_amount) > 1000
ORDER BY revenue DESC;

-- [1.3] ==================== JOIN OPERATIONS (Q11-Q15) ====================

-- Q11: Liệt kê orders kèm customer_name, customer_email (orders JOIN customers).
SELECT o.order_id, o.order_date, o.status,
       c.full_name AS customer_name,
       c.email     AS customer_email,
       o.order_total
FROM core.orders o
JOIN core.customers c ON c.customer_id = o.customer_id
ORDER BY o.order_id;

-- Q12: Chi tiết từng order_item kèm product_name, price (order_items JOIN products).
--      price = giá tại thời điểm mua (order_items.unit_price), không phải giá hiện tại.
SELECT oi.order_item_id, oi.order_id, oi.product_id, p.product_name,
       oi.unit_price AS price, oi.quantity, oi.discount_amount, oi.line_amount
FROM core.order_items oi
JOIN core.products p ON p.product_id = oi.product_id
ORDER BY oi.order_item_id;

-- Q13: Orders có payments nhưng chưa có order_items, và ngược lại (LEFT JOIN + IS NULL).
--      Kết quả: 0 đơn có payment mà thiếu item; 483 đơn có item mà chưa có payment.
SELECT 'có payment, chưa có order_items' AS issue, o.order_id, o.status, o.order_total
FROM core.orders o
JOIN core.payments p          ON p.order_id = o.order_id
LEFT JOIN core.order_items oi ON oi.order_id = o.order_id
WHERE oi.order_item_id IS NULL
UNION ALL
SELECT 'có order_items, chưa có payment', o.order_id, o.status, o.order_total
FROM core.orders o
LEFT JOIN core.payments p ON p.order_id = o.order_id
WHERE p.payment_id IS NULL
  AND EXISTS (SELECT 1 FROM core.order_items oi WHERE oi.order_id = o.order_id)
ORDER BY issue, order_id;

-- Q14: Products chưa từng được bán (products LEFT JOIN order_items ... IS NULL).
--      Kết quả 0 dòng: cả 500 sản phẩm đều xuất hiện trong ít nhất 1 order_item.
SELECT p.product_id, p.product_name, p.status
FROM core.products p
LEFT JOIN core.order_items oi ON oi.product_id = p.product_id
WHERE oi.order_item_id IS NULL
ORDER BY p.product_id;

-- [1.3.Q15] ---- (marker con: chạy riêng Q15 bằng -s 1.3.Q15) ----

-- Q15: Đối soát total order value = SUM(quantity * price) theo từng order,
--      so với orders.total_amount (order_total).
--      check_qty_x_price : so đúng công thức của đề (chưa trừ discount)
--      check_net         : so sau khi trừ discount_amount
WITH items AS (
    SELECT order_id,
           SUM(quantity * unit_price) AS items_qty_x_price,
           SUM(discount_amount)       AS items_discount,
           SUM(line_amount)           AS items_net
    FROM core.order_items
    GROUP BY order_id
)
SELECT o.order_id, o.order_total, i.items_qty_x_price, i.items_discount,
       o.order_total - i.items_qty_x_price                                    AS diff_qty_x_price,
       CASE WHEN o.order_total = i.items_qty_x_price THEN 'MATCH' ELSE 'DIFF' END AS check_qty_x_price,
       CASE WHEN o.order_total = i.items_net         THEN 'MATCH' ELSE 'DIFF' END AS check_net
FROM core.orders o
LEFT JOIN items i ON i.order_id = o.order_id
ORDER BY o.order_id;

-- Q15 (tổng hợp): đếm số đơn MATCH/DIFF theo 2 cách so.
WITH items AS (
    SELECT order_id,
           SUM(quantity * unit_price) AS items_qty_x_price,
           SUM(discount_amount)       AS items_discount,
           SUM(line_amount)           AS items_net
    FROM core.order_items
    GROUP BY order_id
)
SELECT COUNT(*)                                                         AS orders,
       COUNT(*) FILTER (WHERE o.order_total =  i.items_qty_x_price)     AS match_qty_x_price,
       COUNT(*) FILTER (WHERE o.order_total <> i.items_qty_x_price)     AS diff_qty_x_price,
       COUNT(*) FILTER (WHERE o.order_total <> i.items_qty_x_price
                          AND o.order_total =  i.items_net)             AS diff_explained_by_discount,
       COUNT(*) FILTER (WHERE o.order_total =  i.items_net)             AS match_net,
       COUNT(*) FILTER (WHERE o.order_total <> i.items_net
                           OR i.order_id IS NULL)                       AS diff_net
FROM core.orders o
LEFT JOIN items i ON i.order_id = o.order_id;

-- Nhận xét Q15:
--   DIFF khi so với SUM(quantity * price): 4227/5000 đơn lệch, vì đề bỏ qua discount.
--   Toàn bộ 4227 đơn lệch đều có chênh lệch đúng bằng SUM(discount_amount) của đơn.
--   MATCH khi so với SUM(quantity * price - discount_amount): 5000/5000 đơn khớp.
--   => order_total là giá trị NET (sau giảm giá); dữ liệu nhất quán.

-- [TODO] ==================== 10 BUSINESS QUESTIONS (template lab) ====================

-- TODO 1: Tổng số khách hàng active theo city
SELECT city,
       COUNT(*) AS active_customers
FROM core.customers
WHERE status = 'active'
GROUP BY city
ORDER BY active_customers DESC, city;

-- TODO 2: Top 10 sản phẩm có unit_price cao nhất
--   WITH TIES: nếu sản phẩm thứ 11 trùng giá thứ 10 thì vẫn được hiện ra.
SELECT p.product_id, p.product_name, c.category_name, p.unit_price, p.status
FROM core.products p
JOIN core.categories c ON c.category_id = p.category_id
ORDER BY p.unit_price DESC
FETCH FIRST 10 ROWS WITH TIES;

-- TODO 3: Số đơn theo ngày và status
--   Mỗi ngày 1 dòng, mỗi status 1 cột (pivot bằng FILTER).
SELECT order_date::date                                 AS order_day,
       COUNT(*) FILTER (WHERE status = 'pending')       AS pending,
       COUNT(*) FILTER (WHERE status = 'confirmed')     AS confirmed,
       COUNT(*) FILTER (WHERE status = 'shipped')       AS shipped,
       COUNT(*) FILTER (WHERE status = 'completed')     AS completed,
       COUNT(*) FILTER (WHERE status = 'cancelled')     AS cancelled,
       COUNT(*)                                         AS total_orders
FROM core.orders
GROUP BY order_day
ORDER BY order_day;

-- TODO 4: Revenue/AOV của completed orders theo tháng
SELECT DATE_TRUNC('month', order_date)::date AS order_month,
       COUNT(*)                              AS completed_orders,
       SUM(order_total)                      AS revenue,
       ROUND(AVG(order_total), 0)            AS aov
FROM core.orders
WHERE status = 'completed'
GROUP BY order_month
ORDER BY order_month;

-- TODO 5: Revenue theo category
--   Revenue cấp dòng = order_items.line_amount (qty * price - discount),
--   chỉ lấy dòng thuộc đơn completed. Kèm danh mục cha để đọc dễ hơn.
SELECT parent.category_name                  AS parent_category,
       c.category_name,
       SUM(oi.quantity)                      AS units_sold,
       SUM(oi.line_amount)                   AS revenue,
       ROUND(100.0 * SUM(oi.line_amount) / SUM(SUM(oi.line_amount)) OVER (), 2) AS revenue_pct
FROM core.order_items oi
JOIN core.orders     o      ON o.order_id     = oi.order_id
JOIN core.products   p      ON p.product_id   = oi.product_id
JOIN core.categories c      ON c.category_id  = p.category_id
LEFT JOIN core.categories parent ON parent.category_id = c.parent_category_id
WHERE o.status = 'completed'
GROUP BY parent.category_name, c.category_name
ORDER BY revenue DESC;

-- TODO 6: Top 10 customers theo revenue
SELECT cu.customer_id, cu.full_name, cu.customer_segment, cu.city,
       COUNT(*)           AS completed_orders,
       SUM(o.order_total) AS revenue
FROM core.orders o
JOIN core.customers cu ON cu.customer_id = o.customer_id
WHERE o.status = 'completed'
GROUP BY cu.customer_id, cu.full_name, cu.customer_segment, cu.city
ORDER BY revenue DESC, cu.customer_id
LIMIT 10;

-- TODO 7: Top 10 products theo quantity (đơn completed)
SELECT p.product_id, p.product_name, c.category_name,
       SUM(oi.quantity)    AS units_sold,
       SUM(oi.line_amount) AS revenue
FROM core.order_items oi
JOIN core.orders     o ON o.order_id    = oi.order_id
JOIN core.products   p ON p.product_id  = oi.product_id
JOIN core.categories c ON c.category_id = p.category_id
WHERE o.status = 'completed'
GROUP BY p.product_id, p.product_name, c.category_name
ORDER BY units_sold DESC, revenue DESC, p.product_id
LIMIT 10;

-- TODO 8: Payment success rate
--   = số payment success / tổng số payment (mọi trạng thái).
--   ROLLUP thêm dòng tổng (payment_method = NULL -> hiển thị 'ALL').
SELECT COALESCE(payment_method, 'ALL')                       AS payment_method,
       COUNT(*)                                              AS payments,
       COUNT(*) FILTER (WHERE payment_status = 'success')    AS success,
       ROUND(100.0 * COUNT(*) FILTER (WHERE payment_status = 'success')
             / COUNT(*), 2)                                  AS success_rate_pct
FROM core.payments
GROUP BY ROLLUP (payment_method)
ORDER BY (payment_method IS NULL), success_rate_pct DESC;

-- TODO 9: Revenue theo channel
SELECT channel,
       COUNT(*)                   AS completed_orders,
       SUM(order_total)           AS revenue,
       ROUND(AVG(order_total), 0) AS aov,
       ROUND(100.0 * SUM(order_total) / SUM(SUM(order_total)) OVER (), 2) AS revenue_pct
FROM core.orders
WHERE status = 'completed'
GROUP BY channel
ORDER BY revenue DESC;

-- TODO 10: Đối soát SUM(order_total) với tổng item net amount
--   Tổng toàn bộ đơn (mọi status) + số đơn lệch. Kỳ vọng: diff = 0, mismatched = 0.
WITH item_net AS (
    SELECT order_id, SUM(line_amount) AS items_net
    FROM core.order_items
    GROUP BY order_id
)
SELECT SUM(o.order_total)                              AS sum_order_total,
       SUM(COALESCE(i.items_net, 0))                   AS sum_item_net,
       SUM(o.order_total) - SUM(COALESCE(i.items_net, 0)) AS diff,
       COUNT(*) FILTER (WHERE o.order_total <> COALESCE(i.items_net, 0)) AS mismatched_orders,
       COUNT(*) FILTER (WHERE i.order_id IS NULL)      AS orders_without_items
FROM core.orders o
LEFT JOIN item_net i ON i.order_id = o.order_id;
