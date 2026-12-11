# Buổi 2 – Hướng dẫn làm từng bước

Bài tập: **MD01-B2 – SQL Fundamentals & Business Analytics** (Q1–Q15, 5 business questions, bonus)
kết hợp `labs/session_02.md` (nạp seed, 10 TODO, đối soát).

Mọi lệnh chạy trong **PowerShell** tại thư mục gốc repo (`D:\md1-bk`). Mỗi bước gồm: chạy lệnh → mở
file bằng chứng, so với **kết quả kỳ vọng** → commit.

## Bước 0 – Chuẩn bị (làm 1 lần mỗi khi mở máy)

1. Mở **Docker Desktop**, chờ đến khi báo *Engine running*.
2. Khai báo đường dẫn Git Bash. Gõ `bash` trong PowerShell sẽ mở **WSL**, không phải Git Bash:

   ```powershell
   $gitbash = "C:\Program Files\Git\bin\bash.exe"
   ```

3. Khởi động Postgres:

   ```powershell
   docker compose up -d postgres
   ```

### Hai script dùng xuyên suốt

| Script | Việc làm |
|---|---|
| `scripts/bootstrap.sh` | Xoá schema `core`, tạo lại từ `01_create_oltp.sql`, nạp 6 file CSV |
| `scripts/run_sql.sh [-s PHẦN] [-n SỐ_DÒNG] <file.sql> <log.txt>` | Chạy SQL, lưu cả câu lệnh lẫn kết quả vào log (UTF-8) |

- `-s 1.1`: chỉ chạy phần có dòng `-- [1.1]` trong file SQL (các phần đánh dấu `[1.1]`, `[1.2]`, `[1.3]`, `[1.3.Q15]`, `[TODO]`, `[2.1]`, `[2.2]`).
- `-n 5`: mỗi bảng kết quả chỉ giữ 5 dòng đầu, vẫn giữ dòng `(N rows)`. Đề yêu cầu "3–5 dòng đầu + row count".

### Tên cột trong đề → tên cột trong schema

Đề dùng tên cột chung chung; schema của mình (khớp seed data) dùng tên khác:

| Trong đề | Trong `core` |
|---|---|
| `orders.total_amount` | `orders.order_total` |
| `orders.id`, `order_items.id` | `order_id`, `order_item_id` |
| `order_status` | `orders.status` |
| `price` | `order_items.unit_price` (giá lúc mua) |
| `customer_name`, `customer_email` | `customers.full_name`, `customers.email` |

### Quy ước tính toán (ghi ở đầu mọi file SQL)

- **Tiền** (revenue, chi tiêu, AOV): chỉ tính đơn `status = 'completed'` (theo `docs/business_requirements.md`).
- **Đếm số đơn**: tính mọi đơn đã đặt.
- **Ngày/tháng**: theo giờ Việt Nam, `SET TIME ZONE 'Asia/Ho_Chi_Minh'`. Container mặc định chạy UTC, nên
  đơn lúc 06:00 ngày 01/03 (+07) sẽ bị tính sang ngày 28/02 nếu quên dòng này.

---

## Bước 1 – Nạp seed data và kiểm tra số dòng

### 1a. Sửa schema cho khớp seed (đã làm sẵn trong `01_create_oltp.sql`)

Chạy bootstrap với schema buổi 1 sẽ lỗi:
`ERROR: column "parent_category_id" of relation "categories" does not exist`.
Lý do: `\copy` nạp theo **tên cột của CSV**. Các chỗ đã sửa:

| Bảng | Schema buổi 1 | Sau khi sửa |
|---|---|---|
| categories | (không có) | `parent_category_id` + FK tự tham chiếu |
| customers | `segment`, `registered_at NOT NULL` | `customer_segment`; bỏ `registered_at` |
| orders | `gross_amount`, `discount_amount`, `net_amount` | `order_total`, `shipping_city` |
| order_items | `line_amount NOT NULL` | `line_amount GENERATED ALWAYS AS (quantity*unit_price - discount_amount)` |
| payments | `status` | `payment_status` |

### 1b. Chạy

```powershell
& $gitbash -c "scripts/bootstrap.sh > docs/evidence/02-1-bootstrap-log.txt 2>&1"
```

```powershell
& $gitbash scripts/run_sql.sh sql/student/02a_load_check.sql docs/evidence/02-1-load-check.txt
```

**Kỳ vọng:** cuối `02-1-bootstrap-log.txt` có `COPY 20 / 1000 / 500 / 5000 / 12717 / 4517` và
`STUDENT CORE READY`; trong `02-1-load-check.txt` cả 6 bảng đều `OK`.

(Tuỳ chọn) kiểm tra lại bonus test buổi 1 trên schema mới. Phải có `ON_ERROR_STOP=0` vì script **cố ý** gây lỗi:

```powershell
& $gitbash scripts/run_sql.sh sql/student/01_bonus_test.sql docs/evidence/01-bonus-test-log.txt -a -v ON_ERROR_STOP=0
```

Kỳ vọng: 4 dòng `ERROR: ... violates ... constraint`, cuối file có 2 dòng `DELETE 1`.

```powershell
git add HUONG_DAN_GIAO_LAB.md labs/session_02.md data/seed scripts/bootstrap.sh scripts/run_sql.sh sql/README.md database/ecommerce_oltp.dbml sql/student/01_create_oltp.sql sql/student/01_bonus_test.sql sql/student/02a_load_check.sql docs/evidence/02-1-*.txt docs/evidence/01-bonus-test-log.txt
```

```powershell
git commit -m "session-02: align schema with seed data and load seed"
```

---

## Bước 2 – Phần 1.1: Basic queries (Q1–Q5)

File: `sql/student/02_exercises_basic.sql`, phần `-- [1.1]`.

```powershell
& $gitbash scripts/run_sql.sh -s 1.1 -n 5 sql/student/02_exercises_basic.sql docs/evidence/02-basic-results.txt
```

| Query | Ý chính | Kết quả kỳ vọng |
|---|---|---|
| Q1 `order_total > 100` | Đơn vị VND, đơn nhỏ nhất 90.000 nên mọi đơn đều thoả | `(5000 rows)` |
| Q2 LEFT JOIN … `IS NULL` | Khách không khớp đơn nào thì `o.order_id` là NULL | `(6 rows)`, đầu tiên CUS000048 |
| Q3 top 10 chi tiêu | `GROUP BY` + `ORDER BY ... DESC LIMIT 10` | CUS000736 – 173.654.000 |
| Q4 `COUNT(DISTINCT)` | Đếm khách, không phải đếm đơn | 5000 đơn / **994** khách |
| Q5 5 đơn mới nhất | Thêm `order_id DESC` để thứ tự ổn định khi trùng giờ | ORD000412 – 2026-06-29 22:51 |

```powershell
git add sql/student/02_exercises_basic.sql docs/evidence/02-basic-results.txt
```

```powershell
git commit -m "session-02: basic queries Q1-Q5"
```

---

## Bước 3 – Phần 1.2: Aggregate & Grouping (Q6–Q10) + `query_results.csv`

```powershell
& $gitbash scripts/run_sql.sh -s 1.2 -n 10 sql/student/02_exercises_basic.sql docs/evidence/02-agg-results.txt
```

```powershell
& $gitbash scripts/run_sql.sh sql/student/02_export_query_results.sql docs/query_results.csv --csv -q
```

| Query | Kết quả kỳ vọng |
|---|---|
| Q6 doanh thu theo tháng | 6 tháng (T1–T6/2026), cao nhất T3: 8.998.721.500 |
| Q7 AVG theo customer | `(973 rows)`: số khách có ít nhất 1 đơn completed |
| Q8 đơn theo status | completed 3880, shipped 461, confirmed 266, cancelled 246, pending 147 |
| Q9 doanh thu theo category | Skincare đứng đầu: 4.776.238.500 |
| Q10 HAVING > 1000 | Cả 15 category (đơn vị VND, nhỏ nhất ~2,3 tỷ) |

`docs/query_results.csv` có 2 bảng trong 1 file, phân biệt bằng cột `table_name`: `monthly_revenue`
(6 dòng) và `category_revenue` (15 dòng).

Ghi nhớ: `WHERE` lọc **từng dòng trước** khi gộp, `HAVING` lọc **nhóm sau** khi gộp.

```powershell
git add sql/student/02_exercises_basic.sql sql/student/02_export_query_results.sql docs/evidence/02-agg-results.txt docs/query_results.csv
```

```powershell
git commit -m "session-02: aggregate queries Q6-Q10 and query_results.csv"
```

---

## Bước 4 – Phần 1.3: JOIN operations (Q11–Q15)

```powershell
& $gitbash scripts/run_sql.sh -s 1.3 -n 5 sql/student/02_exercises_basic.sql docs/evidence/02-join-results.txt
```

```powershell
& $gitbash scripts/run_sql.sh -s 1.3.Q15 -n 10 sql/student/02_exercises_basic.sql docs/evidence/02-join-q5.txt
```

| Query | Kết quả kỳ vọng |
|---|---|
| Q11 orders + customer | `(5000 rows)` |
| Q12 order_items + product | `(12717 rows)` |
| Q13 lệch payment/item | 0 đơn có payment mà thiếu item; **483** đơn có item mà chưa có payment |
| Q14 sản phẩm chưa bán | `(0 rows)`: cả 500 sản phẩm đều đã bán |
| Q15 đối soát | xem bên dưới |

**Q15 (`02-join-q5.txt`), kết luận DIFF hay MATCH:**
- So theo đúng công thức của đề `SUM(quantity * price)`: **DIFF** ở 4227/5000 đơn, vì công thức chưa trừ
  `discount_amount`. Cả 4227 đơn đều lệch đúng bằng tiền giảm giá (`diff_explained_by_discount = 4227`).
- So với `SUM(quantity * price - discount_amount)`: **MATCH** 5000/5000.
- Kết luận: `order_total` là giá trị **net** (sau giảm giá) và dữ liệu nhất quán. Nhận xét này đã nằm sẵn
  ở cuối file log, vì nó là comment trong SQL.

```powershell
git add sql/student/02_exercises_basic.sql docs/evidence/02-join-results.txt docs/evidence/02-join-q5.txt
```

```powershell
git commit -m "session-02: join queries Q11-Q15 with order reconciliation"
```

---

## Bước 5 – Phần 1.4: 5 Business questions

SQL: `sql/student/02_business_answers.sql`. Đáp án + nhận xét: `docs/answers_02.md`.

```powershell
& $gitbash scripts/run_sql.sh sql/student/02_business_answers.sql docs/evidence/02-business-results.txt
```

| Câu | Đáp án | Lưu ý cho nhận xét |
|---|---|---|
| 1. Revenue 7/2026 | **0 VND** | Dữ liệu chỉ đến 29/06/2026; cần `COALESCE` vì `SUM` trên 0 dòng trả về NULL |
| 2. Khách chi tiêu cao nhất | **CUS000736 – Gordon Rogers – 173.654.000** | Nếu tính mọi status: CUS000575 (209.701.000) |
| 3. Category nhiều đơn nhất | **Kitchen – 1.046 đơn** | Chỉ tính completed thì Skincare dẫn (824); phải dùng `COUNT(DISTINCT order_id)` |
| 4. AOV | **12.391.222,68 VND** | = 48.077.944.000 / 3.880 |
| 5. Khách > 3 đơn | **719** | "hơn 3" là `> 3`; chỉ tính completed thì 530 |

```powershell
git add sql/student/02_business_answers.sql docs/answers_02.md docs/evidence/02-business-results.txt
```

```powershell
git commit -m "session-02: answer 5 business questions"
```

---

## Bước 6 – Đối soát kết quả + 10 TODO của template lab

**6a. 10 TODO** (phần `-- [TODO]` cuối `02_exercises_basic.sql`):

```powershell
& $gitbash scripts/run_sql.sh -s TODO -n 10 sql/student/02_exercises_basic.sql docs/evidence/02-todo-results.txt
```

**6b. Đối soát trong DB**: các câu trả lời phải cộng lại khớp nhau (doanh thu theo tháng = theo channel =
theo khách = theo category):

```powershell
& $gitbash scripts/run_sql.sh sql/student/02d_reconciliation.sql docs/evidence/02-5-reconciliation.txt
```

Kỳ vọng: 12/12 dòng `OK`.

**6c. Đối soát với `data/seed/`**: Python tính lại mọi con số trực tiếp từ CSV (không qua DB) rồi so với
KPI xuất từ DB **và** với từng dòng của `docs/query_results.csv`:

```powershell
& $gitbash scripts/run_sql.sh sql/student/02e_kpi_export.sql docs/evidence/02-5-kpi-db.txt -At -q
```

```powershell
python scripts\kpi_from_csv.py --compare docs\evidence\02-5-kpi-db.txt --compare docs\query_results.csv --out docs\evidence\02-5-kpi-compare.txt
```

Kỳ vọng: dòng cuối là `Tổng: 64 con số, lệch: 0`. Nếu có số sai, dòng đó ghi `SAI` và script trả mã lỗi 1.

Các phát hiện về dữ liệu nguồn (mục C trong `02-5-reconciliation.txt`) nên ghi vào bài:
- 367 đơn đã `completed` nhưng chưa có payment.
- 102 đơn đã `cancelled` mà payment vẫn là `success` (lẽ ra phải `refunded`).
- Revenue ở đây tính theo trạng thái **đơn**; nếu tính theo tiền thực thu sẽ ra số khác.

```powershell
git add sql/student/02_exercises_basic.sql sql/student/02d_reconciliation.sql sql/student/02e_kpi_export.sql scripts/kpi_from_csv.py docs/evidence/02-todo-results.txt docs/evidence/02-5-*.txt
```

```powershell
git commit -m "session-02: reconcile results against seed csv"
```

---

## Bước 7 – Phần 2 (nâng cao)

### 2.1 Advanced analytics

```powershell
& $gitbash scripts/run_sql.sh -s 2.1 -n 10 sql/student/03_exercises_advanced.sql docs/evidence/02-bonus.txt
```

| Query | Kết quả kỳ vọng |
|---|---|
| Cumulative revenue `SUM() OVER (ORDER BY month)` | Tháng 6 cộng dồn = 48.077.944.000 (bằng tổng revenue) |
| Tỷ trọng `revenue / SUM() OVER () * 100` | Skincare 9,93%; 15 dòng cộng lại 100% |
| Churn: không có đơn trong 30 ngày trước `MAX(order_date)` | **432/994 khách (43,46%)** |

Churn lấy mốc là `MAX(order_date)` của dữ liệu chứ không phải `NOW()`, vì dữ liệu là lịch sử; nếu dùng
`NOW()` thì mọi khách đều thành churn.

### 2.2 EXPLAIN ANALYZE

```powershell
& $gitbash scripts/run_sql.sh -s 2.2 sql/student/03_exercises_advanced.sql docs/explain_output/02-explain-raw.txt
```

Script xoá `idx_order_items_order_id` → đo → tạo lại index → đo. Mỗi lần đo ra số hơi khác, nên chép
2 kế hoạch thực thi **của máy bạn** từ log vào `docs/explain_output/02-explain.md` bằng:

```powershell
python scripts\update_explain_md.py
```

Kỳ vọng: (A) `Seq Scan on order_items` + `Rows Removed by Filter: 12716`; (B) `Index Scan using
idx_order_items_order_id`; Execution Time giảm khoảng 4–8 lần.

```powershell
git add sql/student/03_exercises_advanced.sql scripts/update_explain_md.py docs/evidence/02-bonus.txt docs/explain_output
```

```powershell
git commit -m "session-02: advanced analytics and explain analyze"
```

---

## Bước 8 – Checklist nộp bài (theo bảng "Kết quả" của đề)

| Task | File | Có chưa |
|---|---|---|
| 1.1 Basic | `sql/student/02_exercises_basic.sql` (Q1–Q5) + `docs/evidence/02-basic-results.txt` | ☐ |
| 1.2 Aggregate | Q6–Q10 + `docs/query_results.csv` + `docs/evidence/02-agg-results.txt` | ☐ |
| 1.3 JOIN | Q11–Q15 + `docs/evidence/02-join-q5.txt` | ☐ |
| 1.4 Business | `docs/answers_02.md` + `docs/evidence/02-business-results.txt` | ☐ |
| Bonus | `sql/student/03_exercises_advanced.sql` + `docs/evidence/02-bonus.txt` + `docs/explain_output/02-explain.md` | ☐ |

Cuối cùng:

```powershell
git add README.md docs/lab02_guide.md
```

```powershell
git commit -m "session-02: update readme and lab guide"
```

```powershell
git log --oneline
```

## Chạy lại từ đầu

`bootstrap.sh` tự xoá schema `core` rồi tạo lại, nên chỉ cần chạy lại từ Bước 1b.
