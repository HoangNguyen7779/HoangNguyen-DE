# Buổi 4 – Phần 1.4: KPI Queries từ Sales Data Mart

SQL: [`sql/student/04_kpi_from_mart.sql`](../sql/student/04_kpi_from_mart.sql) (comment `-- [KPI1]` … `-- [KPI5]`).
Output đầy đủ: [`docs/evidence/04-kpi-results.txt`](evidence/04-kpi-results.txt).

Cả 5 query **chỉ đọc schema `mart`** (`fact_sales` JOIN `dim_*`), không JOIN bảng `core.*`.

**Quy ước** (giống Lab 02):
- Revenue chỉ tính đơn `completed`, lọc bằng cờ `dim_order_status.is_revenue`.
- Ngày/tháng theo giờ Việt Nam, đã quy đổi lúc load (`date_key`).
- Đơn vị tiền: VND.

Đối chiếu: tổng revenue completed từ mart = **48.077.944.000**, khớp OLTP (xem `docs/evidence/04-rowcounts.txt`) và
khớp đáp án Lab 02.

---

## KPI1. Total revenue by month

```sql
SELECT d.year, d.month, d.year_month,
       COUNT(DISTINCT f.order_id) AS completed_orders,
       SUM(f.revenue)             AS revenue
FROM mart.fact_sales f
JOIN mart.dim_date d          ON d.date_key          = f.date_key
JOIN mart.dim_order_status s  ON s.order_status_key  = f.order_status_key
WHERE s.is_revenue
GROUP BY d.year, d.month, d.year_month
ORDER BY d.year, d.month;
```

**Đáp án:**

| Tháng | Đơn completed | Revenue (VND) |
|---|---:|---:|
| 2026-01 | 654 | 8.231.711.000 |
| 2026-02 | 590 | 7.058.655.000 |
| 2026-03 | 712 | 8.998.721.500 |
| 2026-04 | 623 | 7.801.828.500 |
| 2026-05 | 675 | 8.230.727.000 |
| 2026-06 | 626 | 7.756.301.000 |
| **Tổng** | **3.880** | **48.077.944.000** |

Nhận xét: tháng 3 cao nhất (≈ 9,0 tỷ), tháng 2 thấp nhất (≈ 7,06 tỷ, ít ngày và trùng Tết). Không cần
`DATE_TRUNC` vì `dim_date` đã có sẵn `year`/`month`.

## KPI2. Revenue by category

```sql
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
```

**Đáp án** (15 category, 5 dòng đầu và dòng cuối):

| Category cha | Category | Units | Revenue (VND) | % |
|---|---|---:|---:|---:|
| Beauty | Skincare | 1.217 | 4.776.238.500 | 9,93 |
| Home & Living | Kitchen | 1.163 | 4.192.039.000 | 8,72 |
| Electronics | Phones | 967 | 3.818.082.500 | 7,94 |
| Sports | Fitness | 819 | 3.648.597.000 | 7,59 |
| Beauty | Personal Care | 818 | 3.518.033.500 | 7,32 |
| … | … | … | … | … |
| Books | Lifestyle | 566 | 2.304.143.500 | 4,79 |

Nhận xét: **Skincare dẫn đầu (≈ 4,78 tỷ, 9,9%)**. Doanh thu khá dàn đều, không category nào quá 10%. Gộp
theo category cha thì Beauty lớn nhất (Skincare + Personal Care + Makeup ≈ 11,3 tỷ). Chỉ cần 1 JOIN vì category
đã được denormalize vào `dim_product`.

## KPI3. Top 10 products theo revenue

```sql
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
```

**Đáp án:**

| # | Product | Category | Units | Revenue (VND) |
|---:|---|---|---:|---:|
| 1 | PRD000297 – Product 297 Cell | Skincare | 40 | 302.895.000 |
| 2 | PRD000309 – Product 309 Ability | Home Decor | 43 | 297.192.000 |
| 3 | PRD000203 – Product 203 Environment | Phones | 36 | 260.936.000 |
| 4 | PRD000300 – Product 300 Term | Sportswear | 35 | 259.776.000 |
| 5 | PRD000173 – Product 173 Trade | Skincare | 35 | 248.452.500 |
| 6 | PRD000268 – Product 268 Stuff | Accessories | 33 | 247.468.500 |
| 7 | PRD000204 – Product 204 Realize | Phones | 34 | 238.183.000 |
| 8 | PRD000126 – Product 126 One | Personal Care | 35 | 236.880.000 |
| 9 | PRD000238 – Product 238 Character | Fitness | 33 | 233.859.500 |
| 10 | PRD000084 – Product 084 Job | Home Decor | 32 | 233.227.500 |

Nhận xét: **PRD000297 (Skincare) đứng đầu với ≈ 303 triệu**. Top 10 chỉ chiếm ≈ 5,3% doanh thu nên doanh thu không
phụ thuộc vào vài sản phẩm; không có đồng hạng ở vị trí 10.

## KPI4. AOV

```sql
SELECT SUM(f.revenue)                                         AS revenue,
       COUNT(DISTINCT f.order_id)                             AS completed_orders,
       ROUND(SUM(f.revenue) / COUNT(DISTINCT f.order_id), 2)  AS aov
FROM mart.fact_sales f
JOIN mart.dim_order_status s  ON s.order_status_key  = f.order_status_key
WHERE s.is_revenue;
```

**Đáp án: AOV = 12.391.222,68 VND** (48.077.944.000 / 3.880 đơn completed).

Nhận xét: khớp đáp án AOV ở Lab 02 (tính từ `core.orders`). Vì grain là order_item, mẫu số phải là
`COUNT(DISTINCT order_id)`. Nếu dùng `COUNT(*)` sẽ ra giá trị trung bình 1 dòng hàng, nhỏ hơn AOV thật khoảng 2,5 lần.

## KPI5. Customer count by region / segment

`dim_customer.region` được suy ra từ `city` lúc load:
- Miền Bắc: Hà Nội, Hải Phòng, Quảng Ninh, Bắc Ninh
- Miền Trung: Vinh, Huế, Đà Nẵng, Nha Trang
- Miền Nam: TP.HCM, Cần Thơ

```sql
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
```

**Đáp án** (khách đã mua = có ít nhất 1 đơn completed):

| Region | Standard | Silver | Gold | Platinum | **Tổng khách** | Revenue (VND) |
|---|---:|---:|---:|---:|---:|---:|
| Miền Bắc | 207 | 97 | 59 | 18 | **381** | 18.360.105.500 |
| Miền Trung | 230 | 91 | 52 | 16 | **389** | 19.527.339.500 |
| Miền Nam | 112 | 45 | 36 | 10 | **203** | 10.190.499.000 |
| **Tổng** | | | | | **973** | 48.077.944.000 |

Nhận xét: **có 973 khách đã mua** (khớp 973 khách trong RFM ở Lab 03). Miền Trung nhiều khách nhất (389) vì
có 4 thành phố. Miền Nam ít nhất vì chỉ có 2 thành phố trong dữ liệu. Segment Standard chiếm hơn một nửa
số khách ở cả 3 miền.
