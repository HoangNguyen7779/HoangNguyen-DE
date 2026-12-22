# Kiểm thử Idempotency – nạp API vào `core.*` hai lần liên tiếp

Ngày chạy: 22/12/2026. Postgres 16 (`ecommerce-postgres`) đã nạp sẵn seed Buổi 2 (5000 orders). Mock API trả batch ngày 01/07/2026.
Số liệu gốc: [`evidence/06-idempotency.txt`](evidence/06-idempotency.txt), [`evidence/06-upsert-log.txt`](evidence/06-upsert-log.txt).

## Kịch bản

Gọi `ingest_api()` hai lần liên tiếp. Payload API giữ nguyên giữa hai lần. Mỗi lần chạy:

1. `fetch_all_pages()` lấy đủ 5 resource (page_size=100).
2. Lưu RAW vào `data/raw/<run_id>/<resource>.json`.
3. `normalize()` từ file RAW.
4. `upsert_dataframe()` với `INSERT ... ON CONFLICT (pk) DO UPDATE`, mỗi bảng một transaction.

Ngay sau mỗi lần chạy đo `COUNT(*)` và `COUNT(DISTINCT pk)`.

```bash
docker compose up -d postgres mock-api
python scripts/make_evidence_06.py        # Run 1 + Run 2 (kèm explore/retry), ghi docs/evidence/06-*.txt
# hoặc chạy tay từng lần:
python scripts/run_api_pipeline.py        # Run 1
python scripts/run_api_pipeline.py        # Run 2
```

| | run_id |
|---|---|
| Run 1 (cold start với 600 orders mới) | `20261222T153929080612Z` (RAW được commit: `data/raw/20261222T153929080612Z/`) |
| Run 2 (chạy lại cùng dữ liệu) | `20261222T153931583896Z` |

## Kết quả

`orders` là bảng chính của đề:

| Chỉ số `core.orders` | Trước | Run 1 | Run 2 |
|---|---:|---:|---:|
| incoming | – | 600 | 600 |
| inserted | – | **600** | **0** |
| updated | – | 0 | **600** |
| `SELECT COUNT(*)` | 5000 | 5600 | **5600** |
| `SELECT COUNT(DISTINCT order_id)` | 5000 | 5600 | **5600** |

Cả 5 bảng:

| Bảng | Trước | R1 inserted | R1 updated | R1 COUNT | R2 inserted | R2 updated | R2 COUNT | COUNT = DISTINCT PK | Kết quả |
|---|---:|---:|---:|---:|---:|---:|---:|:-:|:-:|
| customers | 1000 | 50 | 50 | 1050 | 0 | 100 | 1050 | ✔ | PASS |
| products | 500 | 20 | 30 | 520 | 0 | 50 | 520 | ✔ | PASS |
| orders | 5000 | 600 | 0 | 5600 | 0 | 600 | 5600 | ✔ | PASS |
| order_items | 12717 | 1533 | 0 | 14250 | 0 | 1533 | 14250 | ✔ | PASS |
| payments | 4517 | 536 | 0 | 5053 | 0 | 536 | 5053 | ✔ | PASS |

Ngay ở Run 1, customers và products đã có một phần là `updated`. Lý do là 50 customer và 30 product trong batch API đã có sẵn từ seed, và upsert ghi đè chúng bằng bản mới hơn. Đây đúng là hành vi mong muốn của UPSERT.

## SQL đối soát

```sql
SELECT COUNT(*) FROM core.orders;                 -- 5600 sau Run 1 và sau Run 2
SELECT COUNT(DISTINCT order_id) FROM core.orders; -- 5600 sau Run 1 và sau Run 2

-- Không còn PK trùng (luôn 0 dòng vì order_id là PRIMARY KEY)
SELECT order_id, COUNT(*) FROM core.orders GROUP BY order_id HAVING COUNT(*) > 1;

-- Batch API nằm đủ trong core và được đánh dấu theo lần nạp gần nhất
SELECT COUNT(*), MIN(order_id), MAX(order_id), MAX(ingested_at)
FROM core.orders WHERE order_id BETWEEN 'ORD005001' AND 'ORD005600';  -- 600 | ORD005001 | ORD005600
```

Ngoài ra đã so từng dòng của 600 orders trong `core.orders` với file RAW của Run 1 (`order_total`, `status`, `updated_at`): không lệch dòng nào.

## Kiểm tra bổ sung

- **Rollback**: upsert 1 batch gồm 1 order hợp lệ và 1 order có `channel='fax'`. Postgres trả `IntegrityError: orders_channel_check`, `COUNT(*)` giữ 5600, và order hợp lệ cũng không được ghi. Như vậy cả batch rollback trong `engine.begin()` (cuối `06-upsert-log.txt`).
- **Incremental**: sau Run 2, chạy `run_api_pipeline.py --incremental --no-load`. Watermark `updated_at` lấy từ `metadata/pipeline_state.json`, nên 5 resource đều trả 0 dòng.

## Kết luận

**ĐẠT.** Chạy lại cùng dữ liệu không làm tăng số dòng: Run 2 có `inserted = 0`, toàn bộ bản ghi chuyển thành `updated`, và `COUNT(*)` không đổi giữa hai lần ở cả 5 bảng. `COUNT(*) = COUNT(DISTINCT pk)` nên không có bản ghi trùng.

Idempotency có được nhờ 2 điểm. Thứ nhất, khóa chính tự nhiên lấy từ nguồn kết hợp `ON CONFLICT (pk) DO UPDATE`. Thứ hai, mỗi bảng nạp trong một transaction, nên một run lỗi giữa chừng không để lại dữ liệu ghi dở.
