# Bonus 2.2 – Performance: INDEX và EXPLAIN ANALYZE

SQL: phần `-- [2.2]` trong [`sql/student/03_exercises_advanced.sql`](../../sql/student/03_exercises_advanced.sql).
Log chạy đầy đủ: [`02-explain-raw.txt`](02-explain-raw.txt).

## Vì sao cần INDEX cho cột dùng trong WHERE/JOIN

Không có index, PostgreSQL phải **đọc toàn bộ bảng** (Seq Scan) rồi lọc từng dòng, nên chi phí tăng theo
kích thước bảng. Index B-tree trên `order_items.order_id` giống như mục lục đã sắp xếp: DB tìm thẳng tới vài
dòng cần lấy (Index Scan), số trang phải đọc gần như không đổi dù bảng lớn lên. `order_id` vừa là khoá
JOIN (orders ↔ order_items, dùng ở Q12, Q13, Q15) vừa là điều kiện lọc khi xem chi tiết một đơn, nên rất
hay được dùng. Ngoài ra PostgreSQL **không tự tạo index cho FK** (chỉ tạo cho PK/UNIQUE), vì vậy
`01_create_oltp.sql` phải tạo `idx_order_items_order_id` thủ công. Đổi lại, index làm INSERT/UPDATE chậm
hơn một chút và tốn thêm dung lượng, nên chỉ tạo cho cột thực sự hay được dùng để lọc hoặc JOIN.

## Câu lệnh đo

Query lấy từ Q12 (order_items JOIN products), lọc cho một đơn (màn hình "chi tiết đơn hàng"):

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT oi.order_item_id, oi.order_id, p.product_name,
       oi.unit_price AS price, oi.quantity, oi.line_amount
FROM core.order_items oi
JOIN core.products p ON p.product_id = oi.product_id
WHERE oi.order_id = 'ORD002732';
```

Quy trình: làm nóng cache → `DROP INDEX core.idx_order_items_order_id` → đo (A) →
`CREATE INDEX ... ON core.order_items (order_id)` → `ANALYZE` → đo (B).

## (A) Trước khi có index

```
 Nested Loop  (cost=0.27..352.57 rows=2 width=55) (actual time=1.132..2.036 rows=1 loops=1)
   Buffers: shared hit=180
   ->  Seq Scan on order_items oi  (cost=0.00..335.96 rows=2 width=47) (actual time=1.102..2.004 rows=1 loops=1)
         Filter: ((order_id)::text = 'ORD002732'::text)
         Rows Removed by Filter: 12716
         Buffers: shared hit=177
   ->  Index Scan using products_pkey on products p  (cost=0.27..8.29 rows=1 width=28) (actual time=0.023..0.023 rows=1 loops=1)
         Index Cond: ((product_id)::text = (oi.product_id)::text)
         Buffers: shared hit=3
 Planning:
   Buffers: shared hit=181
 Planning Time: 1.073 ms
 Execution Time: 2.143 ms
```

## (B) Sau khi có index

```
 Hash Join  (cost=8.35..23.87 rows=2 width=55) (actual time=0.076..0.230 rows=1 loops=1)
   Hash Cond: ((p.product_id)::text = (oi.product_id)::text)
   Buffers: shared hit=9 read=2
   ->  Seq Scan on products p  (cost=0.00..13.00 rows=500 width=28) (actual time=0.010..0.089 rows=500 loops=1)
         Buffers: shared hit=8
   ->  Hash  (cost=8.32..8.32 rows=2 width=47) (actual time=0.040..0.041 rows=1 loops=1)
         Buckets: 1024  Batches: 1  Memory Usage: 9kB
         Buffers: shared hit=1 read=2
         ->  Index Scan using idx_order_items_order_id on order_items oi  (cost=0.29..8.32 rows=2 width=47) (actual time=0.035..0.036 rows=1 loops=1)
               Index Cond: ((order_id)::text = 'ORD002732'::text)
               Buffers: shared hit=1 read=2
 Planning:
   Buffers: shared hit=47 read=1
 Planning Time: 0.959 ms
 Execution Time: 0.261 ms
```

## So sánh và nhận xét

| | (A) Không index | (B) Có index |
|---|---|---|
| Cách đọc `order_items` | Seq Scan, bỏ 12.716 dòng | Index Scan, đọc thẳng 1 dòng |
| Trang đọc trên `order_items` | 177 | 3 |
| Cost ước lượng | 352,57 | 23,87 |
| **Execution Time** | **2,143 ms** | **0,261 ms** (~8,2 lần nhanh hơn) |

- Đã chạy nhiều lần: (A) luôn khoảng 1,9–2,8 ms, (B) khoảng 0,26–0,6 ms, tức nhanh hơn khoảng 4–8 lần. Con
  số tuyệt đối khác nhau giữa các máy và các lần chạy, nhưng lần nào có index cũng nhanh hơn rõ rệt.
- Lợi ích thật nằm ở cột Buffers: 177 → 3 trang. Bảng chỉ có 12.717 dòng nên mới chênh vài mili giây; nếu
  bảng có hàng triệu dòng, Seq Scan tăng tuyến tính còn Index Scan gần như giữ nguyên.
- Sau khi có index, planner đổi sang Hash Join và quét `products` (500 dòng, chỉ 8 trang) vì như thế còn rẻ
  hơn tra index 1 lần. Planner tự chọn kế hoạch theo cost, không phải lúc nào có index là dùng.
- Câu tổng hợp toàn bảng (Q6, Q9) **không** được lợi từ index này vì đằng nào cũng phải đọc mọi dòng.
