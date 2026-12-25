# Buổi 7 – Data Quality: batch `day_2026-07-02`

Run: `20261225T151359621187Z` · Log: [`evidence/07-dq-run.txt`](evidence/07-dq-run.txt) · Report: [`dq_report_20261225T151359621187Z.csv`](../reports/dq_report_20261225T151359621187Z.csv) · Reject: [`data/reject/20261225T151359621187Z/`](../data/reject/20261225T151359621187Z/)

## 1. Blind profiling

[`scripts/profile_dirty_batch.py`](../scripts/profile_dirty_batch.py) chỉ dùng thống kê chung, không dùng business rule. Kết quả đầy đủ: [`evidence/07-profiling.txt`](evidence/07-profiling.txt).

| Dấu hiệu | Dataset | Giá trị |
|---|---|---|
| Missing | customers | 1 dòng trống `full_name` |
| PK trùng, nội dung khác nhau | customers, products, orders | `CUS000003`, `PRD000004`, `ORD005004` (mỗi key 2 dòng) |
| Sai kiểu | orders | `order_date` = `bad-date` |
| Lệch mẫu | customers | `email` = `not-an-email` |
| Enum lạ | customers, orders, payments | `UNKNOWN`, `done`, `paid` |
| Min bất thường | products, order_items, payments | `unit_price` -1000, `quantity` 0, `discount_amount` -1, `amount` -500 |
| Ngày lệch hẳn | payments | `payment_date` 2025-01-01, trong khi cả batch là 2026-07-01 |
| ID nghi là giả | products, orders, order_items, payments | `CAT999`, `CUS999999`, `PRD999999`, `ORD999999` |

Profiling từng file chỉ cho thấy ID *đáng ngờ*. Phải đối chiếu với bảng cha mới kết luận được là mồ côi.

## 2. Kết quả

| Dataset | Input | Valid | Rejected | error_code |
|---|---:|---:|---:|---|
| customers | 40 | 35 | 5 | INVALID_EMAIL 1, DUPLICATE_PK 2, DUPLICATE_EMAIL 1, MISSING_FULL_NAME 1, INVALID_STATUS 1 |
| products | 30 | 26 | 4 | NEGATIVE_PRICE 1, ORPHAN_CATEGORY 1, DUPLICATE_PK 2 |
| orders | 100 | 95 | 5 | ORPHAN_CUSTOMER 1, INVALID_STATUS 1, DUPLICATE_PK 2, INVALID_ORDER_DATE 1 |
| order_items | 220 | 216 | 4 | INVALID_QUANTITY 1, ORPHAN_PRODUCT 1, NEGATIVE_DISCOUNT 1, ORPHAN_ORDER 1 |
| payments | 90 | 86 | 4 | ORPHAN_ORDER 1, INVALID_PAYMENT_STATUS 1, NEGATIVE_AMOUNT 1, PAYMENT_BEFORE_ORDER 1 |
| **Tổng** | **480** | **458** | **22** | 23 mã trên 22 dòng |

- `Input = Valid + Rejected` đúng ở cả 5 dataset. Sai thì `build_report()` vẫn ghi file rồi raise `ValueError`.
- RAW không đổi: md5 của 5 file trước và sau khi chạy giống nhau.
- 458 dòng valid được upsert thử vào CORE trong một transaction rồi rollback (`--check-load`): không vi phạm constraint nào. Batch **chưa** được nạp thật; việc đó thuộc pipeline Buổi 8.

## 3. Quyết định thiết kế

- **Duplicate PK:** quarantine tất cả các bản, kể cả khi giống hệt nhau, không chọn bản "mới nhất".
- **Cha được coi là tồn tại** nếu đã có trong CORE hoặc là dòng valid của batch. Vì vậy item của `ORD005001` không bị loại theo đơn: bản lỗi của đơn này bị reject, nhưng bản sạch từ batch 07-01 vẫn nằm trong CORE.
- **`payment_date >= order_date`** lấy ngày từ bản đơn hợp lệ trong batch, không có thì lấy từ CORE. Nhờ vậy `PAY004521` vẫn bị bắt dù đơn `ORD005005` trong batch có `bad-date`.
- **`DUPLICATE_EMAIL`:** `core.customers.email` là UNIQUE. `CUS000003` (Andrea Bernard) mang email `user0002@example.com` đang thuộc khách khác trong CORE.
- **Ngày tương lai** bị reject vì CORE có `CHECK (... <= NOW())`.
- **File reject giữ giá trị gốc** (`bad-date`, không phải ô trống do `normalize()` ép về NaT). Một dòng nhiều lỗi thì các mã nối bằng `|`.
- **Thiếu cột bắt buộc:** cả dataset vào quarantine với `MISSING_REQUIRED_COLUMN`, các dataset khác vẫn chạy tiếp.
