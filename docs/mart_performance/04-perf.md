# Bonus 2.2 – Performance: OLTP và Sales Data Mart

SQL: [`sql/student/04_perf.sql`](../../sql/student/04_perf.sql). Script đo: [`scripts/perf_04.sh`](../../scripts/perf_04.sh).
Plan đầy đủ của lần đo: [`04-explain-raw.txt`](04-explain-raw.txt).

## Cách đo

- Môi trường: PostgreSQL 16.16 trong Docker Desktop (Windows 11). Dữ liệu: `core.order_items` 12.717 dòng,
  `mart.fact_sales` 12.717 dòng. Doanh thu tính trên 9.933 dòng hàng của 3.880 đơn completed.
- Mỗi query: chạy 1 lần làm nóng cache, sau đó 7 lần `EXPLAIN (ANALYZE, BUFFERS)`. Lấy **trung vị** của
  `Execution Time` để giảm nhiễu. Mọi lần chạy đều có `shared hit` toàn bộ, tức đọc từ RAM, không đọc đĩa.
- Đo cùng một KPI ở hai phía, cả hai đều lọc đơn completed và cộng revenue ở mức dòng hàng.
  Phần `[CHECK]` cho thấy kết quả giống hệt nhau: 90 dòng tháng × category, `EXCEPT` hai chiều đều ra 0 dòng.
- Index: OLTP đã có index FK từ Lab 01 (`idx_order_items_order_id`, `idx_orders_status`...). Mart có index cho
  mọi FK của fact (`idx_fact_sales_*_key`), tạo trong phần `[DDL]` của `04_data_mart.sql`, nên không cần thêm index.

## Test 1 – Revenue by month (KPI1)

**OLTP**: `orders` JOIN `order_items`, tháng tính bằng `DATE_TRUNC` trên từng dòng.

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT DATE_TRUNC('month', o.order_date) AS month,
       SUM(oi.line_amount)              AS revenue
FROM core.orders o
JOIN core.order_items oi ON oi.order_id = o.order_id
WHERE o.status = 'completed'
GROUP BY 1
ORDER BY 1;
```

```
                                                             QUERY PLAN                                                              
-------------------------------------------------------------------------------------------------------------------------------------
 Sort  (cost=886.97..896.58 rows=3842 width=40) (actual time=18.201..18.222 rows=6 loops=1)
   Sort Key: (date_trunc('month'::text, o.order_date))
   Sort Method: quicksort  Memory: 25kB
   Buffers: shared hit=258
   ->  HashAggregate  (cost=600.60..658.23 rows=3842 width=40) (actual time=18.115..18.145 rows=6 loops=1)
         Group Key: date_trunc('month'::text, o.order_date)
         Batches: 1  Memory Usage: 217kB
         Buffers: shared hit=255
         ->  Hash Join  (cost=189.00..551.26 rows=9868 width=14) (actual time=3.027..14.617 rows=9933 loops=1)
               Hash Cond: ((oi.order_id)::text = (o.order_id)::text)
               Buffers: shared hit=255
               ->  Seq Scan on order_items oi  (cost=0.00..304.17 rows=12717 width=16) (actual time=0.006..2.107 rows=12717 loops=1)
                     Buffers: shared hit=177
               ->  Hash  (cost=140.50..140.50 rows=3880 width=18) (actual time=2.950..2.951 rows=3880 loops=1)
                     Buckets: 4096  Batches: 1  Memory Usage: 222kB
                     Buffers: shared hit=78
                     ->  Seq Scan on orders o  (cost=0.00..140.50 rows=3880 width=18) (actual time=0.006..1.481 rows=3880 loops=1)
                           Filter: ((status)::text = 'completed'::text)
                           Rows Removed by Filter: 1120
                           Buffers: shared hit=78
 Planning:
   Buffers: shared hit=296
 Planning Time: 2.209 ms
 Execution Time: 18.823 ms
(24 rows)
```

**Mart**: star join `fact_sales` → `dim_date`, lọc completed qua `dim_order_status`.

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT d.year_month,
       SUM(f.revenue) AS revenue
FROM mart.fact_sales f
JOIN mart.dim_date d         ON d.date_key         = f.date_key
JOIN mart.dim_order_status s ON s.order_status_key = f.order_status_key
WHERE s.is_revenue
GROUP BY d.year_month
ORDER BY d.year_month;
```

```
                                                                           QUERY PLAN                                                                            
-----------------------------------------------------------------------------------------------------------------------------------------------------------------
 Sort  (cost=286.01..286.02 rows=6 width=40) (actual time=12.760..12.777 rows=6 loops=1)
   Sort Key: d.year_month
   Sort Method: quicksort  Memory: 25kB
   Buffers: shared hit=185
   ->  HashAggregate  (cost=285.86..285.93 rows=6 width=40) (actual time=12.695..12.702 rows=6 loops=1)
         Group Key: d.year_month
         Batches: 1  Memory Usage: 24kB
         Buffers: shared hit=182
         ->  Hash Join  (cost=38.04..273.14 rows=2543 width=14) (actual time=0.872..8.686 rows=9933 loops=1)
               Hash Cond: (f.date_key = d.date_key)
               Buffers: shared hit=182
               ->  Nested Loop  (cost=31.99..260.26 rows=2543 width=10) (actual time=0.646..5.485 rows=9933 loops=1)
                     Buffers: shared hit=180
                     ->  Seq Scan on dim_order_status s  (cost=0.00..1.05 rows=1 width=4) (actual time=0.014..0.017 rows=1 loops=1)
                           Filter: is_revenue
                           Rows Removed by Filter: 4
                           Buffers: shared hit=1
                     ->  Bitmap Heap Scan on fact_sales f  (cost=31.99..233.78 rows=2543 width=14) (actual time=0.627..2.823 rows=9933 loops=1)
                           Recheck Cond: (order_status_key = s.order_status_key)
                           Heap Blocks: exact=170
                           Buffers: shared hit=179
                           ->  Bitmap Index Scan on idx_fact_sales_status_key  (cost=0.00..31.36 rows=2543 width=0) (actual time=0.577..0.577 rows=9933 loops=1)
                                 Index Cond: (order_status_key = s.order_status_key)
                                 Buffers: shared hit=9
               ->  Hash  (cost=3.80..3.80 rows=180 width=12) (actual time=0.195..0.195 rows=180 loops=1)
                     Buckets: 1024  Batches: 1  Memory Usage: 16kB
                     Buffers: shared hit=2
                     ->  Seq Scan on dim_date d  (cost=0.00..3.80 rows=180 width=12) (actual time=0.007..0.045 rows=180 loops=1)
                           Buffers: shared hit=2
 Planning:
   Buffers: shared hit=420
 Planning Time: 2.668 ms
 Execution Time: 13.084 ms
(33 rows)
```

## Test 2 – Revenue by month × category (thêm JOIN)

**OLTP**: 4 bảng, `orders → order_items → products → categories`.

```sql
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
```

```
                                                                   QUERY PLAN                                                                    
-------------------------------------------------------------------------------------------------------------------------------------------------
 GroupAggregate  (cost=1291.68..1538.38 rows=9868 width=258) (actual time=32.345..36.573 rows=90 loops=1)
   Group Key: (date_trunc('month'::text, o.order_date)), c.category_name
   Buffers: shared hit=270
   ->  Sort  (cost=1291.68..1316.35 rows=9868 width=232) (actual time=32.289..33.266 rows=9933 loops=1)
         Sort Key: (date_trunc('month'::text, o.order_date)), c.category_name
         Sort Method: quicksort  Memory: 876kB
         Buffers: shared hit=270
         ->  Hash Join  (cost=222.07..637.01 rows=9868 width=232) (actual time=3.142..23.692 rows=9933 loops=1)
               Hash Cond: ((p.category_id)::text = (c.category_id)::text)
               Buffers: shared hit=264
               ->  Hash Join  (cost=208.25..571.96 rows=9868 width=21) (actual time=3.068..16.937 rows=9933 loops=1)
                     Hash Cond: ((oi.product_id)::text = (p.product_id)::text)
                     Buffers: shared hit=263
                     ->  Hash Join  (cost=189.00..526.59 rows=9868 width=24) (actual time=2.763..12.231 rows=9933 loops=1)
                           Hash Cond: ((oi.order_id)::text = (o.order_id)::text)
                           Buffers: shared hit=255
                           ->  Seq Scan on order_items oi  (cost=0.00..304.17 rows=12717 width=26) (actual time=0.002..2.260 rows=12717 loops=1)
                                 Buffers: shared hit=177
                           ->  Hash  (cost=140.50..140.50 rows=3880 width=18) (actual time=2.684..2.685 rows=3880 loops=1)
                                 Buckets: 4096  Batches: 1  Memory Usage: 222kB
                                 Buffers: shared hit=78
                                 ->  Seq Scan on orders o  (cost=0.00..140.50 rows=3880 width=18) (actual time=0.004..1.408 rows=3880 loops=1)
                                       Filter: ((status)::text = 'completed'::text)
                                       Rows Removed by Filter: 1120
                                       Buffers: shared hit=78
                     ->  Hash  (cost=13.00..13.00 rows=500 width=17) (actual time=0.266..0.267 rows=500 loops=1)
                           Buckets: 1024  Batches: 1  Memory Usage: 32kB
                           Buffers: shared hit=8
                           ->  Seq Scan on products p  (cost=0.00..13.00 rows=500 width=17) (actual time=0.005..0.101 rows=500 loops=1)
                                 Buffers: shared hit=8
               ->  Hash  (cost=11.70..11.70 rows=170 width=256) (actual time=0.025..0.025 rows=20 loops=1)
                     Buckets: 1024  Batches: 1  Memory Usage: 9kB
                     Buffers: shared hit=1
                     ->  Seq Scan on categories c  (cost=0.00..11.70 rows=170 width=256) (actual time=0.008..0.011 rows=20 loops=1)
                           Buffers: shared hit=1
 Planning:
   Buffers: shared hit=381
 Planning Time: 2.449 ms
 Execution Time: 37.112 ms
(39 rows)
```

**Mart**: category đã có sẵn trong `dim_product`, nên chỉ cần thêm 1 JOIN.

```sql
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
```

```
                                                                              QUERY PLAN                                                                               
-----------------------------------------------------------------------------------------------------------------------------------------------------------------------
 Sort  (cost=321.24..321.47 rows=90 width=49) (actual time=17.574..17.601 rows=90 loops=1)
   Sort Key: d.year_month, p.category
   Sort Method: quicksort  Memory: 29kB
   Buffers: shared hit=195
   ->  HashAggregate  (cost=317.20..318.32 rows=90 width=49) (actual time=17.150..17.196 rows=90 loops=1)
         Group Key: d.year_month, p.category
         Batches: 1  Memory Usage: 80kB
         Buffers: shared hit=189
         ->  Hash Join  (cost=56.29..298.12 rows=2543 width=23) (actual time=1.064..11.698 rows=9933 loops=1)
               Hash Cond: (f.product_key = p.product_key)
               Buffers: shared hit=189
               ->  Hash Join  (cost=38.04..273.14 rows=2543 width=18) (actual time=0.753..8.354 rows=9933 loops=1)
                     Hash Cond: (f.date_key = d.date_key)
                     Buffers: shared hit=182
                     ->  Nested Loop  (cost=31.99..260.26 rows=2543 width=14) (actual time=0.554..5.178 rows=9933 loops=1)
                           Buffers: shared hit=180
                           ->  Seq Scan on dim_order_status s  (cost=0.00..1.05 rows=1 width=4) (actual time=0.006..0.010 rows=1 loops=1)
                                 Filter: is_revenue
                                 Rows Removed by Filter: 4
                                 Buffers: shared hit=1
                           ->  Bitmap Heap Scan on fact_sales f  (cost=31.99..233.78 rows=2543 width=18) (actual time=0.542..2.550 rows=9933 loops=1)
                                 Recheck Cond: (order_status_key = s.order_status_key)
                                 Heap Blocks: exact=170
                                 Buffers: shared hit=179
                                 ->  Bitmap Index Scan on idx_fact_sales_status_key  (cost=0.00..31.36 rows=2543 width=0) (actual time=0.486..0.486 rows=9933 loops=1)
                                       Index Cond: (order_status_key = s.order_status_key)
                                       Buffers: shared hit=9
                     ->  Hash  (cost=3.80..3.80 rows=180 width=12) (actual time=0.158..0.159 rows=180 loops=1)
                           Buckets: 1024  Batches: 1  Memory Usage: 16kB
                           Buffers: shared hit=2
                           ->  Seq Scan on dim_date d  (cost=0.00..3.80 rows=180 width=12) (actual time=0.019..0.081 rows=180 loops=1)
                                 Buffers: shared hit=2
               ->  Hash  (cost=12.00..12.00 rows=500 width=13) (actual time=0.259..0.260 rows=501 loops=1)
                     Buckets: 1024  Batches: 1  Memory Usage: 31kB
                     Buffers: shared hit=7
                     ->  Seq Scan on dim_product p  (cost=0.00..12.00 rows=500 width=13) (actual time=0.009..0.110 rows=501 loops=1)
                           Buffers: shared hit=7
 Planning:
   Buffers: shared hit=503
 Planning Time: 2.606 ms
 Execution Time: 17.970 ms
(41 rows)
```

## Bảng so sánh Execution Time (ms, 7 lần đo)

| KPI | OLTP trung vị (min–max) | Mart trung vị (min–max) | Chênh lệch | Mart nhanh hơn |
|---|---:|---:|---:|---:|
| Revenue by month | 17,96 (16,29–24,48) | 11,99 (11,86–13,19) | −5,97 ms (−33%) | **1,5 lần** |
| Revenue by month × category | 35,09 (33,96–37,44) | 17,81 (17,48–24,73) | −17,28 ms (−49%) | **2,0 lần** |

Output của `scripts/perf_04.sh`:

```
section           min     median        max   (ms, 7 lần)
P1.OLTP        16.288     17.959     24.485   all: 16.288 16.342 16.495 17.959 19.983 23.729 24.485 
P1.MART        11.864     11.989     13.188   all: 11.864 11.918 11.952 11.989 12.190 12.223 13.188 
P2.OLTP        33.959     35.092     37.442   all: 33.959 34.121 34.715 35.092 35.718 36.202 37.442 
P2.MART        17.484     17.809     24.726   all: 17.484 17.629 17.655 17.809 17.944 18.349 24.726 

[CHECK] kết quả 2 phía giống nhau:
 oltp_rows | mart_rows | only_in_oltp | only_in_mart 
-----------+-----------+--------------+--------------
        90 |        90 |            0 |            0
(1 row)
```

## Nhận xét

**Kết luận: mart nhanh hơn ở cả hai KPI: 1,5 lần với revenue theo tháng và 2,0 lần với tháng × category.**
Khi OLTP càng phải JOIN nhiều bảng thì mart càng có lợi. Nguyên nhân đọc được từ plan:

1. **Không tính lại thuộc tính ngày.** OLTP gọi `DATE_TRUNC('month', order_date)` cho cả 9.933 dòng rồi mới
   group. Mart chỉ JOIN `dim_date` (180 dòng) và lấy `year_month` đã tính sẵn lúc load.
2. **Ít JOIN hơn vì category đã denormalize.** OLTP cần 3 Hash Join (`orders`, `products`, `categories`).
   Mart chỉ cần 1 JOIN `dim_product`, vì category nằm sẵn trong dim.
3. **Khoá JOIN là INTEGER thay vì VARCHAR.** Hash và so sánh số nguyên rẻ hơn so sánh chuỗi `ORD000123`/`PRD000045`.
4. **Hàng trung gian hẹp hơn.** Ở Test 2, phía OLTP phải `Sort` 9.933 dòng rộng 232 byte (876 kB, do cột
   `VARCHAR(100)` của category) rồi mới `GroupAggregate`. Phía mart dùng `HashAggregate` trực tiếp, không cần
   sort trước. Đây là phần chênh lớn nhất (≈ 9 ms trong lần đo đầy đủ).
5. **Index FK của fact được dùng.** Mart lọc completed bằng `Bitmap Index Scan on idx_fact_sales_status_key`.
   Phía OLTP, `idx_orders_status` không được dùng vì 78% đơn là completed nên `Seq Scan` rẻ hơn. Đây đúng là
   lựa chọn của planner, không cần thêm index.

**Giới hạn của phép đo này (data nhỏ):**
- Dữ liệu chỉ ~12,7 nghìn dòng và nằm hết trong RAM, nên chênh lệch tuyệt đối chỉ khoảng 6–17 ms. Người dùng
  không cảm nhận được khác biệt này. Lợi ích của mart sẽ rõ hơn khi fact lên hàng triệu dòng: OLTP phải JOIN
  bảng lớn với bảng lớn (`orders` ⋈ `order_items`), còn star join chỉ JOIN bảng fact lớn với các dim nhỏ.
- `EXPLAIN ANALYZE` đo thời gian ở từng node nên tự nó cộng thêm overhead. Thời gian thực khi chạy query thường
  sẽ nhỏ hơn số ở trên, nhưng hai phía bị cộng như nhau nên vẫn so sánh được.
- Planner ở phía mart ước lượng `rows=2543` trong khi thực tế là 9.933, vì không biết `is_revenue` tương ứng
  status nào. Với data lớn hơn có thể lọc thẳng bằng `order_status_key = 4`, hoặc partition fact theo
  `date_key` (theo tip của đề) để chỉ quét các tháng cần.
- Mart còn một lợi ích không thể hiện trong bảng ms: query KPI ngắn và dễ đọc hơn, ít chỗ để viết sai logic
  (quy đổi timezone, lọc status) vì các phần này đã xử lý một lần lúc load.
