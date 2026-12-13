-- Buổi 3: SQL nâng cao - Customer Analytics & Cohort (đề MD01-B3)
--   Phần [1.1] CTE1-CTE5      CTE refactoring
--   Phần [1.2] W1-W5          Window functions
--   Phần [1.3] RFM            Recency / Frequency / Monetary
--   Phần [1.4] Cohort         Retention theo tháng
--   Phần [2.1] Bonus RFM      Score 1-5, rfm_segment, LTV
--   Phần [2.2] Bonus timeseries  MoM growth, moving average 7/30 ngày
--
-- Tên cột: đề dùng total_amount -> schema core dùng orders.order_total.
--
-- Quy ước dùng chung (giống buổi 2, theo docs/business_requirements.md):
--   Tiền (spending, AOV, revenue, monetary): chỉ tính đơn status = 'completed'.
--   "Khách mua" trong RFM / cohort: cũng chỉ tính đơn completed
--     (đơn cancelled/pending chưa phải giao dịch thật).
--   Đếm số đơn đã đặt (CTE3): tính mọi status.
--   Ngày/tháng theo giờ Việt Nam.
--   Dữ liệu: đơn từ 01/2026 đến 06/2026 -> 6 cohort tháng (M0..M5).

SET TIME ZONE 'Asia/Ho_Chi_Minh';

-- [1.1] ==================== CTE REFACTORING (CTE1-CTE5) ====================

-- CTE1: Top 10 khách chi tiêu nhiều nhất.
--   CTE customer_spending tính tổng tiền mỗi khách; SELECT ngoài sắp xếp + lấy 10.
WITH customer_spending AS (
    SELECT customer_id,
           SUM(order_total) AS total_spending
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
)
SELECT customer_id, total_spending
FROM customer_spending
ORDER BY total_spending DESC
LIMIT 10;

-- CTE2: Phân tầng Low / Medium / High bằng CASE WHEN trên CTE.
--   Ngưỡng trong đề (500 / 2000) là USD; dữ liệu tính bằng VND nên quy đổi
--   1 USD ~ 25.000 VND: Low < 12,5 triệu, Medium 12,5-50 triệu, High > 50 triệu.
--   (Nếu giữ nguyên 500k / 2tr VND thì 968/973 khách rơi vào High -> vô nghĩa.)
WITH customer_spending AS (
    SELECT customer_id,
           SUM(order_total) AS total_spending
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
),
tiered AS (
    SELECT customer_id,
           total_spending,
           CASE WHEN total_spending <  12500000 THEN 'Low'
                WHEN total_spending <= 50000000 THEN 'Medium'
                ELSE 'High'
           END AS spending_tier
    FROM customer_spending
)
SELECT spending_tier,
       COUNT(*)                       AS customers,
       MIN(total_spending)            AS min_spending,
       MAX(total_spending)            AS max_spending,
       ROUND(AVG(total_spending), 0)  AS avg_spending
FROM tiered
GROUP BY spending_tier
ORDER BY MIN(total_spending);

-- CTE3: Nested CTEs (CTE sau đọc từ CTE trước).
--   orders_per_customer: đếm số đơn đã đặt (mọi status) của mỗi khách
--   -> customer_stats: MAX / AVG / MIN số đơn trên toàn bộ khách.
WITH orders_per_customer AS (
    SELECT customer_id,
           COUNT(order_id) AS order_count
    FROM core.orders
    GROUP BY customer_id
),
customer_stats AS (
    SELECT COUNT(*)                     AS customers,
           MAX(order_count)             AS max_orders,
           ROUND(AVG(order_count), 2)   AS avg_orders,
           MIN(order_count)             AS min_orders
    FROM orders_per_customer
)
SELECT *
FROM customer_stats;

-- CTE4: AOV (Average Order Value) mỗi khách = total_spending / order_count.
--   Cả tử và mẫu đều trên đơn completed để AOV đúng nghĩa "giá trị TB mỗi đơn đã mua".
WITH customer_orders AS (
    SELECT customer_id,
           SUM(order_total) AS total_spending,
           COUNT(order_id)  AS order_count
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
)
SELECT customer_id,
       total_spending,
       order_count,
       ROUND(total_spending / order_count, 0) AS aov
FROM customer_orders
ORDER BY aov DESC;

-- CTE5: Retention đơn giản - % khách quay lại mua ở tháng ngay sau tháng mua đầu.
--   cohort: tháng mua đầu tiên của mỗi khách
--   returned_next_month: khách có đơn ở tháng cohort + 1
--   Cohort 2026-06 chưa có tháng sau trong dữ liệu -> retention_pct = NULL.
WITH cohort AS (
    SELECT customer_id,
           DATE_TRUNC('month', MIN(order_date))::date AS cohort_month
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
),
returned_next_month AS (
    SELECT DISTINCT c.customer_id
    FROM cohort c
    JOIN core.orders o
      ON o.customer_id = c.customer_id
     AND o.status = 'completed'
     AND DATE_TRUNC('month', o.order_date)::date = (c.cohort_month + INTERVAL '1 month')::date
),
last_month AS (
    SELECT DATE_TRUNC('month', MAX(order_date))::date AS max_month
    FROM core.orders
)
SELECT c.cohort_month,
       COUNT(*)              AS cohort_size,
       COUNT(r.customer_id)  AS returned_next_month,
       CASE WHEN c.cohort_month < lm.max_month
            THEN ROUND(100.0 * COUNT(r.customer_id) / COUNT(*), 2)
       END                   AS retention_pct
FROM cohort c
CROSS JOIN last_month lm
LEFT JOIN returned_next_month r ON r.customer_id = c.customer_id
GROUP BY c.cohort_month, lm.max_month
ORDER BY c.cohort_month;

-- [1.2] ==================== WINDOW FUNCTIONS (W1-W5) ====================

-- W1: ROW_NUMBER() - xếp hạng khách theo tổng chi tiêu.
--   ROW_NUMBER luôn cho số liên tục 1,2,3... kể cả khi bằng nhau.
WITH customer_spending AS (
    SELECT customer_id, SUM(order_total) AS total_spending
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
)
SELECT ROW_NUMBER() OVER (ORDER BY total_spending DESC) AS row_num,
       customer_id,
       total_spending
FROM customer_spending
ORDER BY row_num;

-- W2: RANK() vs DENSE_RANK() - top 3 khách.
--   Khác biệt khi có ĐỒNG HẠNG:
--     RANK       : các dòng bằng nhau cùng hạng, hạng kế tiếp bị NHẢY SỐ (có gap)
--                  -> 1, 2, 2, 4  (không có hạng 3)
--     DENSE_RANK : cùng hạng nhưng hạng kế tiếp KHÔNG nhảy (không gap)
--                  -> 1, 2, 2, 3
--   Tổng chi tiêu hầu như không trùng nhau nên W2a cho RANK = DENSE_RANK.
--   W2b xếp theo SỐ ĐƠN completed (rất hay trùng) để thấy rõ gap.

-- W2a: top 3 theo tổng chi tiêu.
WITH customer_spending AS (
    SELECT customer_id, SUM(order_total) AS total_spending
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
),
ranked AS (
    SELECT customer_id,
           total_spending,
           RANK()       OVER (ORDER BY total_spending DESC) AS rnk,
           DENSE_RANK() OVER (ORDER BY total_spending DESC) AS dense_rnk
    FROM customer_spending
)
SELECT *
FROM ranked
WHERE rnk <= 3
ORDER BY rnk;

-- W2b: xếp hạng theo số đơn completed - minh hoạ gap.
--   Mỗi dòng là 1 mức order_count; customers = số khách đồng hạng ở mức đó.
--   Kết quả thật: 12 đơn -> hạng 1 (1 khách), 11 đơn -> hạng 2 (1 khách),
--   10 đơn -> hạng 3 (4 khách ĐỒNG HẠNG) => top 3 thực chất là 6 khách.
--   Mức 9 đơn: RANK = 7 (nhảy qua 4,5,6 vì 4 khách đã chiếm hạng 3)
--              DENSE_RANK = 4 (không nhảy số).
--   Lấy thêm hạng 4 (dense_rnk <= 4) để thấy gap ngay sau nhóm top 3.
WITH customer_orders AS (
    SELECT customer_id, COUNT(order_id) AS order_count
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
),
ranked AS (
    SELECT customer_id,
           order_count,
           RANK()       OVER (ORDER BY order_count DESC) AS rnk,
           DENSE_RANK() OVER (ORDER BY order_count DESC) AS dense_rnk
    FROM customer_orders
)
SELECT order_count,
       rnk,
       dense_rnk,
       COUNT(*)                                     AS customers,
       STRING_AGG(customer_id, ', ' ORDER BY customer_id) AS customer_ids
FROM ranked
WHERE dense_rnk <= 4
GROUP BY order_count, rnk, dense_rnk
ORDER BY rnk;

-- W3: ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_date)
--   = số thứ tự đơn của từng khách (đơn đầu tiên = 1). Tính trên mọi đơn đã đặt.
SELECT customer_id,
       order_id,
       order_date,
       status,
       ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_date, order_id) AS order_seq
FROM core.orders
ORDER BY customer_id, order_seq;

-- W4: LAG() / LEAD() - so sánh giá trị đơn với đơn trước / sau của cùng khách.
--   diff_vs_prev = đơn hiện tại - đơn trước (NULL ở đơn đầu tiên).
SELECT customer_id,
       order_id,
       order_date,
       order_total                                                               AS total_amount,
       LAG(order_total)  OVER w                                                  AS prev_amount,
       LEAD(order_total) OVER w                                                  AS next_amount,
       order_total - LAG(order_total) OVER w                                     AS diff_vs_prev,
       LEAD(order_total) OVER w - order_total                                    AS diff_to_next
FROM core.orders
WHERE status = 'completed'
WINDOW w AS (PARTITION BY customer_id ORDER BY order_date, order_id)
ORDER BY customer_id, order_date;

-- W5: SUM() OVER (ORDER BY order_date) - doanh thu cộng dồn theo thời gian.
--   Khung mặc định khi có ORDER BY là RANGE UNBOUNDED PRECEDING -> CURRENT ROW;
--   ghi rõ ROWS + order_id để 2 đơn cùng giờ vẫn cộng dồn từng dòng.
SELECT order_id,
       order_date,
       order_total AS total_amount,
       SUM(order_total) OVER (ORDER BY order_date, order_id
                              ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_revenue
FROM core.orders
WHERE status = 'completed'
ORDER BY order_date, order_id;

-- [1.3] ==================== RFM ====================

-- RFM: 1 bảng customer_id, recency_days, frequency, monetary.
--   Recency   = số ngày từ đơn completed cuối tới hôm nay (CURRENT_DATE - MAX(order_date)).
--   Frequency = COUNT(order_id) đơn completed.
--   Monetary  = SUM(order_total) đơn completed.
--   Cách chọn: dùng 1 GROUP BY duy nhất thay vì 3 CTE rồi JOIN, vì cả 3 chỉ số
--   cùng lấy từ core.orders, cùng mức chi tiết (1 dòng / khách) và cùng điều kiện
--   lọc -> quét bảng 1 lần, không cần JOIN. Khách không có đơn completed sẽ không
--   xuất hiện, nên frequency/monetary không bao giờ NULL; recency luôn >= 0.
SELECT customer_id,
       (CURRENT_DATE - MAX(order_date)::date) AS recency_days,
       COUNT(order_id)                        AS frequency,
       SUM(order_total)                       AS monetary
FROM core.orders
WHERE status = 'completed'
GROUP BY customer_id
ORDER BY customer_id;

-- [1.4] ==================== COHORT ====================

-- Cohort: retention theo tháng, hàng = cohort tháng, cột = M0..M5, giá trị = %.
--   cohort       : tháng mua (completed) đầu tiên của khách
--   activity     : mỗi tháng khách có mua -> month_idx = số tháng kể từ cohort
--   cohort_size  : số khách của cohort (= số khách hoạt động ở M0)
--   Ô nào nằm sau tháng cuối của dữ liệu (06/2026) thì chưa quan sát được -> NULL
--   (để trống trong CSV), khác với 0% = quan sát được nhưng không ai quay lại.
WITH cohort AS (
    SELECT customer_id,
           DATE_TRUNC('month', MIN(order_date))::date AS cohort_month
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
),
activity AS (
    SELECT DISTINCT
           c.customer_id,
           c.cohort_month,
           ( (EXTRACT(YEAR  FROM o.order_date) - EXTRACT(YEAR  FROM c.cohort_month)) * 12
           +  EXTRACT(MONTH FROM o.order_date) - EXTRACT(MONTH FROM c.cohort_month) )::int AS month_idx
    FROM cohort c
    JOIN core.orders o
      ON o.customer_id = c.customer_id
     AND o.status = 'completed'
),
cohort_size AS (
    SELECT cohort_month, COUNT(*) AS size
    FROM cohort
    GROUP BY cohort_month
),
last_month AS (
    SELECT DATE_TRUNC('month', MAX(order_date))::date AS max_month
    FROM core.orders
),
retention AS (
    SELECT a.cohort_month,
           a.month_idx,
           ROUND(100.0 * COUNT(DISTINCT a.customer_id) / s.size, 2) AS pct
    FROM activity a
    JOIN cohort_size s ON s.cohort_month = a.cohort_month
    GROUP BY a.cohort_month, a.month_idx, s.size
),
grid AS (
    -- Lưới đủ cohort x M0..M5 để tháng không ai mua vẫn hiện 0 thay vì mất cột.
    SELECT s.cohort_month,
           s.size,
           m.month_idx,
           CASE WHEN (s.cohort_month + make_interval(months => m.month_idx))::date <= lm.max_month
                THEN COALESCE(r.pct, 0)
           END AS pct
    FROM cohort_size s
    CROSS JOIN generate_series(0, 5) AS m(month_idx)
    CROSS JOIN last_month lm
    LEFT JOIN retention r
      ON r.cohort_month = s.cohort_month AND r.month_idx = m.month_idx
)
SELECT TO_CHAR(cohort_month, 'YYYY-MM')              AS cohort_month,
       size                                          AS cohort_size,
       MAX(pct) FILTER (WHERE month_idx = 0)         AS m0,
       MAX(pct) FILTER (WHERE month_idx = 1)         AS m1,
       MAX(pct) FILTER (WHERE month_idx = 2)         AS m2,
       MAX(pct) FILTER (WHERE month_idx = 3)         AS m3,
       MAX(pct) FILTER (WHERE month_idx = 4)         AS m4,
       MAX(pct) FILTER (WHERE month_idx = 5)         AS m5
FROM grid
GROUP BY cohort_month, size
ORDER BY cohort_month;

-- [2.1] ==================== BONUS RFM ====================

-- Bonus RFM: score 1-5 cho R/F/M bằng NTILE(5) -> rfm_segment (VD 555, 111) + LTV.
--   R: recency nhỏ (mua gần đây) là tốt -> ORDER BY recency_days DESC để nhóm
--      gần đây nhất rơi vào bucket 5.
--   F, M: lớn là tốt -> ORDER BY ASC, nhóm lớn nhất là bucket 5.
--   LTV đơn giản = AOV x frequency (= monetary trong 6 tháng dữ liệu).
--   segment_label: gom 125 mã thành vài nhóm dễ đọc cho marketing.
WITH rfm AS (
    SELECT customer_id,
           (CURRENT_DATE - MAX(order_date)::date) AS recency_days,
           COUNT(order_id)                        AS frequency,
           SUM(order_total)                       AS monetary
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY customer_id
),
scored AS (
    SELECT customer_id,
           recency_days,
           frequency,
           monetary,
           NTILE(5) OVER (ORDER BY recency_days DESC, customer_id) AS r_score,
           NTILE(5) OVER (ORDER BY frequency    ASC,  customer_id) AS f_score,
           NTILE(5) OVER (ORDER BY monetary     ASC,  customer_id) AS m_score
    FROM rfm
)
SELECT customer_id,
       recency_days,
       frequency,
       monetary,
       r_score,
       f_score,
       m_score,
       CONCAT(r_score, f_score, m_score)               AS rfm_segment,
       ROUND(monetary / frequency, 0)                  AS aov,
       ROUND(monetary / frequency * frequency, 0)      AS ltv,
       CASE WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
            WHEN r_score >= 3 AND f_score >= 3                  THEN 'Loyal'
            WHEN r_score >= 4 AND f_score <= 2                  THEN 'New / Promising'
            WHEN r_score <= 2 AND f_score >= 3                  THEN 'At Risk'
            WHEN r_score <= 2 AND f_score <= 2                  THEN 'Hibernating'
            ELSE 'Need Attention'
       END                                             AS segment_label
FROM scored
ORDER BY customer_id;

-- [2.2] ==================== BONUS TIMESERIES ====================

-- Bonus timeseries (a): doanh thu theo tháng + MoM growth = (this - prev) / prev.
WITH monthly AS (
    SELECT DATE_TRUNC('month', order_date)::date AS month,
           SUM(order_total)                      AS revenue
    FROM core.orders
    WHERE status = 'completed'
    GROUP BY month
)
SELECT TO_CHAR(month, 'YYYY-MM')                               AS month,
       revenue,
       LAG(revenue) OVER (ORDER BY month)                      AS prev_revenue,
       ROUND(100.0 * (revenue - LAG(revenue) OVER (ORDER BY month))
             / LAG(revenue) OVER (ORDER BY month), 2)          AS mom_growth_pct
FROM monthly
ORDER BY month;

-- Bonus timeseries (b): doanh thu theo ngày + moving average 7 ngày / 30 ngày.
--   generate_series lấp các ngày không có đơn bằng 0, để "7 dòng" đúng là 7 ngày lịch.
--   Những ngày đầu chưa đủ 7/30 ngày thì trung bình trên số ngày hiện có
--   (days_in_ma30 cho biết cửa sổ đã đủ 30 ngày chưa).
WITH bounds AS (
    SELECT MIN(order_date)::date AS d0, MAX(order_date)::date AS d1
    FROM core.orders
    WHERE status = 'completed'
),
days AS (
    SELECT generate_series(d0, d1, INTERVAL '1 day')::date AS day
    FROM bounds
),
daily AS (
    SELECT d.day,
           COALESCE(SUM(o.order_total), 0) AS revenue
    FROM days d
    LEFT JOIN core.orders o
      ON o.order_date::date = d.day
     AND o.status = 'completed'
    GROUP BY d.day
)
SELECT day,
       revenue,
       ROUND(AVG(revenue) OVER (ORDER BY day ROWS BETWEEN 6  PRECEDING AND CURRENT ROW), 0) AS ma_7d,
       ROUND(AVG(revenue) OVER (ORDER BY day ROWS BETWEEN 29 PRECEDING AND CURRENT ROW), 0) AS ma_30d,
       COUNT(*)            OVER (ORDER BY day ROWS BETWEEN 29 PRECEDING AND CURRENT ROW)    AS days_in_ma30
FROM daily
ORDER BY day;
