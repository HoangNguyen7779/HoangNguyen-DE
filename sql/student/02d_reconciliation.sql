-- Lab 02 - Bước 5: Đối soát kết quả
-- Mỗi kiểm tra in ra 1 dòng: check | expected | actual | result.
-- Kỳ vọng: toàn bộ result = OK (trừ mục "phát hiện" ở cuối, chỉ để báo cáo).

SET TIME ZONE 'Asia/Ho_Chi_Minh';

WITH completed AS (
    SELECT * FROM core.orders WHERE status = 'completed'
),
totals AS (
    SELECT
        (SELECT SUM(order_total) FROM completed)                                  AS rev_total,
        (SELECT SUM(r) FROM (SELECT SUM(order_total) r FROM completed
                             GROUP BY DATE_TRUNC('month', order_date)) x)          AS rev_by_month,
        (SELECT SUM(r) FROM (SELECT SUM(order_total) r FROM completed
                             GROUP BY channel) x)                                  AS rev_by_channel,
        (SELECT SUM(r) FROM (SELECT SUM(order_total) r FROM completed
                             GROUP BY customer_id) x)                              AS rev_by_customer,
        (SELECT SUM(oi.line_amount) FROM core.order_items oi
                JOIN completed o USING (order_id))                                 AS rev_by_items,
        (SELECT COUNT(*) FROM core.customers WHERE status = 'active')              AS active_total,
        (SELECT SUM(n) FROM (SELECT COUNT(*) n FROM core.customers
                             WHERE status = 'active' GROUP BY city) x)             AS active_by_city,
        (SELECT COUNT(*) FROM core.orders)                                         AS orders_total,
        (SELECT SUM(n) FROM (SELECT COUNT(*) n FROM core.orders
                             GROUP BY order_date::date, status) x)                 AS orders_by_day_status
)
SELECT * FROM (
    -- (A) Các câu business phải cộng lại khớp nhau
    SELECT 'A1 revenue: theo tháng (TODO 4) = tổng'    AS check_name, rev_total::text AS expected, rev_by_month::text    AS actual FROM totals UNION ALL
    SELECT 'A2 revenue: theo channel (TODO 9) = tổng',  rev_total::text, rev_by_channel::text  FROM totals UNION ALL
    SELECT 'A3 revenue: theo customer (TODO 6) = tổng', rev_total::text, rev_by_customer::text FROM totals UNION ALL
    SELECT 'A4 revenue: theo item/category (TODO 5) = tổng', rev_total::text, rev_by_items::text FROM totals UNION ALL
    SELECT 'A5 active customers theo city (TODO 1) = tổng', active_total::text, active_by_city::text FROM totals UNION ALL
    SELECT 'A6 đơn theo ngày+status (TODO 3) = tổng đơn', orders_total::text, orders_by_day_status::text FROM totals UNION ALL

    -- (B) Toàn vẹn dữ liệu giữa các bảng
    SELECT 'B1 đơn có order_total <> SUM(line_amount)', '0',
           (SELECT COUNT(*)::text FROM core.orders o
            WHERE o.order_total <> (SELECT COALESCE(SUM(line_amount), 0)
                                    FROM core.order_items i WHERE i.order_id = o.order_id)) UNION ALL
    SELECT 'B2 đơn không có order_item nào', '0',
           (SELECT COUNT(*)::text FROM core.orders o
            WHERE NOT EXISTS (SELECT 1 FROM core.order_items i WHERE i.order_id = o.order_id)) UNION ALL
    SELECT 'B3 payment.amount <> order_total', '0',
           (SELECT COUNT(*)::text FROM core.payments p
            JOIN core.orders o USING (order_id) WHERE p.amount <> o.order_total) UNION ALL
    SELECT 'B4 payment_date < order_date (rule 7)', '0',
           (SELECT COUNT(*)::text FROM core.payments p
            JOIN core.orders o USING (order_id) WHERE p.payment_date < o.order_date) UNION ALL
    SELECT 'B5 đơn có > 1 payment', '0',
           (SELECT COUNT(*)::text FROM (SELECT order_id FROM core.payments
                                        GROUP BY order_id HAVING COUNT(*) > 1) x) UNION ALL
    SELECT 'B6 order_item.unit_price <> products.unit_price', '0',
           (SELECT COUNT(*)::text FROM core.order_items i
            JOIN core.products p USING (product_id) WHERE i.unit_price <> p.unit_price)
) checks
CROSS JOIN LATERAL (SELECT CASE WHEN expected = actual THEN 'OK' ELSE 'SAI' END AS result) r;

-- (C) Phát hiện để báo cáo (không phải lỗi load, mà là đặc điểm dữ liệu nguồn)

-- C1: đơn chưa có payment, theo status
SELECT o.status, COUNT(*) AS orders_without_payment
FROM core.orders o
LEFT JOIN core.payments p ON p.order_id = o.order_id
WHERE p.payment_id IS NULL
GROUP BY o.status
ORDER BY orders_without_payment DESC;

-- C2: đối chiếu trạng thái đơn với trạng thái payment
--     (vd: đơn completed nhưng payment failed/refunded, đơn cancelled nhưng payment success)
SELECT o.status                                AS order_status,
       COALESCE(p.payment_status, '(no payment)') AS payment_status,
       COUNT(*)                                AS orders
FROM core.orders o
LEFT JOIN core.payments p ON p.order_id = o.order_id
GROUP BY o.status, p.payment_status
ORDER BY o.status, orders DESC;
