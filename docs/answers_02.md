# Buổi 2 – Phần 1.4: Business Questions

SQL chạy được: [`sql/student/02_business_answers.sql`](../sql/student/02_business_answers.sql).
Output: [`docs/evidence/02-business-results.txt`](evidence/02-business-results.txt).
Ảnh DBeaver: `docs/evidence/02-business-b1.png` … `02-business-b5.png`, kèm `02-business-b1-check.png` (khoảng ngày của dữ liệu) và `02-business-b2-check.png` (đối chiếu khi tính mọi status).

**Quy ước** (theo `docs/business_requirements.md`):
- Tiền (revenue, chi tiêu, AOV): chỉ tính đơn `status = 'completed'`.
- Đếm số đơn: tính mọi đơn đã đặt.
- Ngày/tháng theo giờ Việt Nam (`SET TIME ZONE 'Asia/Ho_Chi_Minh'`).
- Đơn vị tiền: VND.

---

## 1. Total revenue tháng 7/2026 là bao nhiêu?

```sql
SELECT COUNT(*)                      AS completed_orders,
       COALESCE(SUM(order_total), 0) AS revenue_2026_07
FROM core.orders
WHERE status = 'completed'
  AND order_date >= '2026-07-01' AND order_date < '2026-08-01';
```

**Đáp án: 0 VND** (0 đơn completed).

Nhận xét: dữ liệu chỉ có từ 01/01/2026 đến 29/06/2026 (`MAX(order_date) = 2026-06-29 22:51+07`), nên
chưa có tháng 7. `COALESCE` cần thiết vì `SUM` trên 0 dòng trả về `NULL` chứ không phải 0. Tháng gần nhất
có dữ liệu là 6/2026: 7.756.301.000 VND.

## 2. Customer nào có tổng chi tiêu cao nhất?

```sql
SELECT c.customer_id, c.full_name,
       COUNT(*)           AS completed_orders,
       SUM(o.order_total) AS total_spent
FROM core.orders o
JOIN core.customers c ON c.customer_id = o.customer_id
WHERE o.status = 'completed'
GROUP BY c.customer_id, c.full_name
ORDER BY total_spent DESC
LIMIT 1;
```

**Đáp án: CUS000736 – Gordon Rogers – 173.654.000 VND** (10 đơn completed).

Nhận xét: nếu cộng cả đơn pending/confirmed/shipped/cancelled thì người đứng đầu là CUS000575 – Jessica
Marquez (209.701.000 VND, 15 đơn), nhưng phần completed của khách này chỉ có 148.920.000. Đáp án phụ
thuộc vào định nghĩa "chi tiêu", nên phải thống nhất định nghĩa trước khi báo cáo.

## 3. Category nào có số lượng orders cao nhất?

```sql
SELECT c.category_name,
       COUNT(DISTINCT o.order_id) AS orders,
       COUNT(DISTINCT o.order_id) FILTER (WHERE o.status = 'completed') AS completed_orders
FROM core.order_items oi
JOIN core.orders     o ON o.order_id    = oi.order_id
JOIN core.products   p ON p.product_id  = oi.product_id
JOIN core.categories c ON c.category_id = p.category_id
GROUP BY c.category_name
ORDER BY orders DESC
LIMIT 3;
```

**Đáp án: Kitchen – 1.046 đơn.**

Nhận xét: Skincare bám rất sát (1.039 đơn), và nếu chỉ đếm đơn completed thì Skincare dẫn đầu
(824 so với 813). Phải dùng `COUNT(DISTINCT order_id)` vì một đơn có thể có nhiều dòng cùng category;
`COUNT(*)` sẽ đếm dòng hàng (Kitchen 1.143, Skincare 1.144) chứ không phải đơn.

## 4. Average order value (AOV) là bao nhiêu?

```sql
SELECT COUNT(*)                   AS completed_orders,
       SUM(order_total)           AS revenue,
       ROUND(AVG(order_total), 2) AS aov
FROM core.orders
WHERE status = 'completed';
```

**Đáp án: AOV = 12.391.222,68 VND** (48.077.944.000 / 3.880 đơn completed).

Nhận xét: AOV theo tháng khá ổn định, khoảng 11,96–12,64 triệu (xem Q6 và TODO 4). Con số này khớp với giá
trị tính độc lập từ CSV (`docs/evidence/02-5-kpi-compare.txt`).

## 5. Có bao nhiêu customers có hơn 3 orders?

```sql
SELECT COUNT(*) AS customers_gt3_orders
FROM (SELECT customer_id
      FROM core.orders
      GROUP BY customer_id
      HAVING COUNT(*) > 3) x;
```

**Đáp án: 719 khách hàng** (72% tổng số 1.000 khách).

Nhận xét: "hơn 3" nghĩa là `> 3`, tức từ 4 đơn trở lên. Nếu chỉ đếm đơn completed thì còn 530 khách.
Đây là nhóm khách quay lại mua nhiều lần, nên ưu tiên cho chương trình loyalty.
