-- Lab 04 - 1.4: 5 KPI chỉ đọc từ mart (fact_sales JOIN dim_*), KHÔNG JOIN bảng core.*.
-- Chạy sau 04_data_mart.sql. Đáp án + nhận xét: docs/answers_04.md
--
--   scripts/run_sql.sh sql/student/04_kpi_from_mart.sql docs/evidence/04-kpi-results.txt
--
-- Quy ước (giống Lab 02): revenue chỉ tính đơn completed -> lọc dim_order_status.is_revenue.
-- Ngày/tháng đã quy về giờ VN lúc load (date_key), nên không cần SET TIME ZONE ở đây.


-- [KPI1] Total revenue by month (dim_date.year/month)
SELECT d.year, d.month, d.year_month,
       COUNT(DISTINCT f.order_id) AS completed_orders,
       SUM(f.revenue)             AS revenue
FROM mart.fact_sales f
JOIN mart.dim_date d          ON d.date_key          = f.date_key
JOIN mart.dim_order_status s  ON s.order_status_key  = f.order_status_key
WHERE s.is_revenue
GROUP BY d.year, d.month, d.year_month
ORDER BY d.year, d.month;


-- [KPI2] Revenue by category (dim_product.category, kèm category cha)
SELECT p.parent_category, p.category,
       SUM(f.quantity) AS units,
       SUM(f.revenue)  AS revenue,
       ROUND(100.0 * SUM(f.revenue) / SUM(SUM(f.revenue)) OVER (), 2) AS pct_revenue
FROM mart.fact_sales f
JOIN mart.dim_product p       ON p.product_key       = f.product_key
JOIN mart.dim_order_status s  ON s.order_status_key  = f.order_status_key
WHERE s.is_revenue
GROUP BY p.parent_category, p.category
ORDER BY revenue DESC;


-- [KPI3] Top 10 products theo revenue
SELECT RANK() OVER (ORDER BY SUM(f.revenue) DESC) AS rnk,
       p.product_id, p.product_name, p.category,
       SUM(f.quantity) AS units,
       SUM(f.revenue)  AS revenue
FROM mart.fact_sales f
JOIN mart.dim_product p       ON p.product_key       = f.product_key
JOIN mart.dim_order_status s  ON s.order_status_key  = f.order_status_key
WHERE s.is_revenue
GROUP BY p.product_id, p.product_name, p.category
ORDER BY revenue DESC, p.product_id
LIMIT 10;


-- [KPI4] AOV = SUM(revenue) / COUNT(DISTINCT order_id)
--   order_id là degenerate dimension: 1 đơn có nhiều dòng fact nên phải COUNT DISTINCT.
SELECT SUM(f.revenue)                                         AS revenue,
       COUNT(DISTINCT f.order_id)                             AS completed_orders,
       ROUND(SUM(f.revenue) / COUNT(DISTINCT f.order_id), 2)  AS aov
FROM mart.fact_sales f
JOIN mart.dim_order_status s  ON s.order_status_key  = f.order_status_key
WHERE s.is_revenue;


-- [KPI5] Customer count by region/segment
--   region được derive từ city lúc load dim_customer (Mien Bac/Trung/Nam).
--   Đếm khách ĐÃ MUA (có ít nhất 1 đơn completed), ROLLUP cho thêm dòng tổng theo region và tổng chung.
SELECT COALESCE(c.region, 'TOTAL')              AS region,
       COALESCE(c.customer_segment, '(all)')    AS customer_segment,
       COUNT(DISTINCT f.customer_key)           AS customers,
       SUM(f.revenue)                           AS revenue
FROM mart.fact_sales f
JOIN mart.dim_customer c      ON c.customer_key      = f.customer_key
JOIN mart.dim_order_status s  ON s.order_status_key  = f.order_status_key
WHERE s.is_revenue
GROUP BY ROLLUP (c.region, c.customer_segment)
ORDER BY c.region NULLS LAST, c.customer_segment NULLS LAST;
